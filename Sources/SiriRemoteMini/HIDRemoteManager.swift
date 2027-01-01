import Foundation
import Cocoa
import IOKit
import IOKit.hid
import RemoteCore

struct ConnectedRemoteInfo: Equatable {
    let model: SiriRemoteModel
    let productName: String
    let multitouchID: UInt64
    let isSeized: Bool
}

final class HIDRemoteManager {
    private var manager: IOHIDManager?
    private var seizeRequested: Bool = true
    private var isSeized: Bool = false
    private var connectedDevices: [UnsafeRawPointer: ConnectedRemoteInfo] = [:]

    var onConnectionChanged: ((ConnectedRemoteInfo?) -> Void)?
    var onButtonInput: ((RemoteButton, Bool, TimeInterval) -> Void)?
    var onRelativeAxis: ((Double, Double, TimeInterval) -> Void)?
    var onStatusMessage: ((String) -> Void)?

    /// Diagnostics (shown in the menu so touch problems can be reported precisely).
    private(set) var buttonValueCount = 0
    private(set) var axisValueCount = 0
    private(set) var digitizerLocationID: UInt64 = 0
    private(set) var interfaceSummary: [String] = []

    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init() {
        let nc = NSWorkspace.shared.notificationCenter
        sleepObserver = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        }
        wakeObserver = nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self.start(seizeDevice: self.seizeRequested)
            }
        }
    }

    deinit {
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        stop()
    }

    func start(seizeDevice: Bool) {
        stop()
        self.seizeRequested = seizeDevice

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = mgr

        var matching: [[String: Any]] = []
        for vid in SiriRemoteModel.supportedVendorIDs {
            for pid in SiriRemoteModel.supportedProductIDs {
                matching.append([
                    kIOHIDVendorIDKey: vid,
                    kIOHIDProductIDKey: pid
                ])
            }
        }
        // Only match the remote's Consumer Control (button) interface, and seize only that one.
        // Opening the manager with kIOHIDOptionsTypeSeizeDevice seized every interface, including
        // the digitizer (0x0D/0x01) that feeds AppleMultitouchDevice, which starved MultitouchSupport
        // of touch frames. Same approach as adriel/siri-remote-control: manager stays unopened,
        // each matched button interface is opened individually (exclusively when requested).
        for i in matching.indices {
            matching[i][kIOHIDPrimaryUsagePageKey] = 0x0C
            matching[i][kIOHIDPrimaryUsageKey] = 0x01
        }
        IOHIDManagerSetDeviceMatchingMultiple(mgr, matching as CFArray)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<HIDRemoteManager>.fromOpaque(ctx).takeUnretainedValue().handleDeviceMatched(device)
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<HIDRemoteManager>.fromOpaque(ctx).takeUnretainedValue().handleDeviceRemoved(device)
        }, ctx)

        IOHIDManagerRegisterInputValueCallback(mgr, { ctx, _, _, value in
            guard let ctx else { return }
            Unmanaged<HIDRemoteManager>.fromOpaque(ctx).takeUnretainedValue().handleInputValue(value)
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

        // Do not open the manager itself: that would open (and, with seize, lock) every
        // matched interface. Devices are opened one by one in handleDeviceMatched.
        onStatusMessage?(seizeDevice ? "只獨佔按鍵介面（保留觸控面給 MultitouchSupport）" : "共享模式")
        return

        var openResult: IOReturn
        if seizeDevice {
            openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
            if openResult == kIOReturnSuccess {
                isSeized = true
                onStatusMessage?("IOHIDManager 已獨佔接管 (Seize)")
            } else {
                isSeized = false
                openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
                if openResult == kIOReturnSuccess {
                    onStatusMessage?("IOHIDManager 共享模式（獨佔需要輸入監控權限）")
                } else if openResult == kIOReturnNotPermitted {
                    onStatusMessage?("需要「輸入監控」權限才能讀取遙控器 HID")
                } else {
                    onStatusMessage?(String(format: "IOHIDManager 開啟失敗 (0x%08X)", UInt32(bitPattern: openResult)))
                }
            }
        } else {
            isSeized = false
            openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            onStatusMessage?(openResult == kIOReturnSuccess ? "IOHIDManager 共享模式" : "需要「輸入監控」權限")
        }
    }

    func stop() {
        for (_, d) in openedDevices {
            IOHIDDeviceRegisterInputValueCallback(d, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(d, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(d, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        openedDevices.removeAll()
        guard let mgr = manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil
        connectedDevices.removeAll()
        digitizerLocationID = 0
        interfaceSummary.removeAll()
        onConnectionChanged?(nil)
    }

    private var openedDevices: [UnsafeRawPointer: IOHIDDevice] = [:]

    private func openIndividually(_ device: IOHIDDevice) {
        var exclusive = seizeRequested
        var result = IOHIDDeviceOpen(device, IOOptionBits(exclusive ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone))
        if result != kIOReturnSuccess && exclusive {
            DiagLog.write(String(format: "exclusive open of button interface failed 0x%08X, retrying shared", UInt32(bitPattern: result)))
            exclusive = false
            result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        isSeized = exclusive && result == kIOReturnSuccess
        DiagLog.write(String(format: "button interface open -> 0x%08X exclusive=%@", UInt32(bitPattern: result), isSeized ? "yes" : "no"))
        if result == kIOReturnSuccess {
            onStatusMessage?(isSeized ? "按鍵介面已獨佔接管 (Seize)" : "按鍵介面共享模式")
        } else if result == kIOReturnNotPermitted {
            onStatusMessage?("需要「輸入監控」權限才能讀取遙控器 HID")
        } else {
            onStatusMessage?(String(format: "按鍵介面開啟失敗 (0x%08X)", UInt32(bitPattern: result)))
        }
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        openIndividually(device)
        let vid = intProp(device, kIOHIDVendorIDKey) ?? 0
        let pid = intProp(device, kIOHIDProductIDKey) ?? 0
        guard SiriRemoteModel.isSupported(vendorID: vid, productID: pid) else { return }

        let product = stringProp(device, kIOHIDProductKey) ?? ""
        let usagePage = intProp(device, kIOHIDPrimaryUsagePageKey) ?? 0
        let usage = intProp(device, kIOHIDPrimaryUsageKey) ?? 0
        interfaceSummary.append(String(format: "%02X/%02X", usagePage, usage))
        // macOS 27 does not publish "Multitouch ID" on the remote's IOHIDUserDevice
        // interfaces; the digitizer interface (page 0x0D) LocationID equals the
        // MultitouchSupport deviceID of the remote's AppleMultitouchDevice.
        var mtID = uint64Prop(device, "Multitouch ID") ?? 0
        if usagePage == 0x0D, let loc = uint64Prop(device, kIOHIDLocationIDKey) {
            digitizerLocationID = loc
            if mtID == 0 { mtID = loc }
        }
        let info = ConnectedRemoteInfo(
            model: SiriRemoteModel(productID: pid),
            productName: product,
            multitouchID: mtID,
            isSeized: isSeized
        )

        let key = UnsafeRawPointer(Unmanaged.passUnretained(device).toOpaque())
        connectedDevices[key] = info
        openedDevices[key] = device
        // The manager itself is never opened, so its input-value callback is not
        // reliably wired to a device that was already connected when the app launched
        // (buttons worked at 20:02 when the remote connected after launch, but no
        // button events arrived after the 22:39 / 22:45 relaunches with the remote
        // already connected). Register the callback and schedule the device directly.
        IOHIDDeviceRegisterInputValueCallback(device, { ctx, _, _, value in
            guard let ctx else { return }
            Unmanaged<HIDRemoteManager>.fromOpaque(ctx).takeUnretainedValue().handleInputValue(value)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        DiagLog.write(String(format: "button interface input callback registered on device %02X/%02X", usagePage, usage))
        DiagLog.write(String(format: "remote matched: %@ product=\"%@\" vid=0x%04X pid=0x%04X (%d) interface %02X/%02X multitouchID=%llu",
                             SiriRemoteModel(productID: pid).description, product, vid, pid, pid, usagePage, usage, mtID))
        // registerRawReportLogger(device, label: String(format: "%02X/%02X", usagePage, usage))
        notifyPrimaryConnection()
    }

    // Raw input report diagnostics: logs the first reports seen on each remote interface.
    private var rawBuffers: [UnsafeMutablePointer<UInt8>] = []
    private var rawCounts: [String: Int] = [:]
    private var rawLabels: [UnsafeMutablePointer<UInt8>: String] = [:]

    private func registerRawReportLogger(_ device: IOHIDDevice, label: String) {
        let maxIn = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? NSNumber)?.intValue ?? -1
        DiagLog.write("iface \(label) maxInput=\(maxIn)")
        let size = 512
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        buf.initialize(repeating: 0, count: size)
        rawBuffers.append(buf)
        rawLabels[buf] = label
        IOHIDDeviceRegisterInputReportCallback(device, buf, size, { ctx, _, sender, _, reportID, report, length in
            guard let ctx, let sender else { return }
            let me = Unmanaged<HIDRemoteManager>.fromOpaque(ctx).takeUnretainedValue()
            let key = sender.assumingMemoryBound(to: UInt8.self)
            let dev = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
            let label2 = (IOHIDDeviceGetProperty(dev, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber).map { String(format: "%02X", $0.intValue) } ?? "?"
            let label = label2
            let n = (me.rawCounts[label] ?? 0) + 1
            me.rawCounts[label] = n
            guard n <= 40 || n % 200 == 0 else { return }
            var hex = ""
            for i in 0..<min(Int(length), 32) { hex += String(format: "%02x ", report[i]) }
            DiagLog.write(String(format: "raw %@ #%@ id=%lu len=%ld %@", label, "\(n)", UInt(reportID), Int(length), hex))
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        let key = UnsafeRawPointer(Unmanaged.passUnretained(device).toOpaque())
        connectedDevices.removeValue(forKey: key)
        if let d = openedDevices.removeValue(forKey: key) {
            IOHIDDeviceRegisterInputValueCallback(d, nil, nil)
            IOHIDDeviceUnscheduleFromRunLoop(d, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(d, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        notifyPrimaryConnection()
    }

    private func notifyPrimaryConnection() {
        // Prefer an entry that carries a non-zero Multitouch ID if multiple HID interfaces matched
        var best = connectedDevices.values.first(where: { $0.multitouchID != 0 }) ?? connectedDevices.values.first
        if let b = best, b.multitouchID == 0, digitizerLocationID != 0 {
            best = ConnectedRemoteInfo(model: b.model, productName: b.productName, multitouchID: digitizerLocationID, isSeized: b.isSeized)
        }
        onConnectionChanged?(best)
    }

    private func handleInputValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let usagePage = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let intVal = IOHIDValueGetIntegerValue(value)
        let now = ProcessInfo.processInfo.systemUptime
        // Every raw element value from the remote's button interface, mapped or not.
        DiagLog.write(String(format: "raw HID %02X/%02X value=%ld", usagePage, usage, Int(intVal)))

        // Fallback relative X/Y axis from Generic Desktop
        if usagePage == 0x01 && (usage == 0x30 || usage == 0x31) {
            if intVal != 0 {
                let dx = usage == 0x30 ? Double(intVal) : 0.0
                let dy = usage == 0x31 ? Double(intVal) : 0.0
                axisValueCount += 1
                onRelativeAxis?(dx, dy, now)
            }
            return
        }

        if let decoded = SiriRemoteHIDDecoder.decode(usagePage: usagePage, usage: usage, value: intVal) {
            buttonValueCount += 1
            DiagLog.write(String(format: "button %02X/%02X value=%d -> %@ %@", usagePage, usage, intVal, decoded.button.rawValue, decoded.isPressed ? "down" : "up"))
            onButtonInput?(decoded.button, decoded.isPressed, now)
        } else if !(usagePage == 0x01 && (usage == 0x30 || usage == 0x31)) {
            DiagLog.write(String(format: "unmapped HID value %02X/%02X value=%d", usagePage, usage, intVal))
        }
    }

    private func intProp(_ device: IOHIDDevice, _ key: String) -> Int? {
        guard let raw = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return (raw as? NSNumber)?.intValue
    }

    private func uint64Prop(_ device: IOHIDDevice, _ key: String) -> UInt64? {
        guard let raw = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return (raw as? NSNumber)?.uint64Value
    }

    private func stringProp(_ device: IOHIDDevice, _ key: String) -> String? {
        guard let raw = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return raw as? String
    }
}
