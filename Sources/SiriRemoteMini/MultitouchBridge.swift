import Foundation
import CMultitouchShim
import RemoteCore

enum DiagLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/SiriRemoteMini-diag.log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f
    }()
    static func write(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}

final class MultitouchBridge {
    private let onFrame: (TouchFrame) -> Void
    private(set) var isActive: Bool = false
    private(set) var frameCount: Int = 0
    private(set) var touchFrameCount: Int = 0
    private(set) var lastFrameText: String = "—"
    private(set) var deviceListText: String = "—"
    private var loggedFrames = 0

    func refreshDeviceList() {
        var list = [MTDeviceSummary](repeating: MTDeviceSummary(), count: 16)
        let n = mt_shim_load() ? mt_shim_list_devices(&list, 16) : 0
        if n <= 0 { deviceListText = "無多點觸控裝置"; return }
        deviceListText = (0..<Int(n)).map { i in
            String(format: "%llu/f%d%@", list[i].deviceID, list[i].familyID, list[i].isBuiltIn ? "/內建" : "")
        }.joined(separator: ", ")
    }

    init(onFrame: @escaping (TouchFrame) -> Void) {
        self.onFrame = onFrame
    }

    deinit {
        stop()
    }

    func start(targetDeviceID: UInt64) -> Bool {
        stop()
        refreshDeviceList()
        frameCount = 0
        touchFrameCount = 0
        loggedFrames = 0
        guard mt_shim_load() else {
            NSLog("MultitouchBridge: MultitouchSupport.framework unavailable; using HID axis fallback")
            return false
        }

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let started = mt_shim_start(targetDeviceID, { x, y, rawState, timestamp, fingerCount, ctx in
            guard let ctx else { return }
            let me = Unmanaged<MultitouchBridge>.fromOpaque(ctx).takeUnretainedValue()
            let state = TouchState.fromMultitouchState(rawState, fingerCount: fingerCount)
            let frame = TouchFrame(
                x: x,
                y: y,
                normalized: true,
                state: state,
                timestamp: timestamp,
                fingerCount: Int(fingerCount)
            )
            DispatchQueue.main.async {
                me.frameCount += 1
                if fingerCount > 0 {
                    me.touchFrameCount += 1
                    me.lastFrameText = String(format: "x=%.3f y=%.3f state=%d n=%d", x, y, rawState, fingerCount)
                }
                if me.loggedFrames < 30 {
                    me.loggedFrames += 1
                    DiagLog.write(String(format: "MultitouchBridge frame #%d x=%.4f y=%.4f state=%d fingers=%d", me.frameCount, x, y, rawState, fingerCount))
                }
                me.onFrame(frame)
            }
        }, ctx)

        isActive = started
        DiagLog.write("MultitouchBridge: start(targetDeviceID=\(targetDeviceID)) -> \(started ? "active" : "inactive") devices=[\(deviceListText)]")
        return started
    }

    func stop() {
        if isActive {
            mt_shim_stop()
            isActive = false
        }
    }
}
