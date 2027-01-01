import Foundation
import Cocoa
import ApplicationServices
import IOKit.hid
import ServiceManagement
import RemoteCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()

    private let configStore = ConfigStore()
    private var config: SiriRemoteConfig!
    private var resolver: ProfileResolver!
    private var pressTracker: ButtonPressTracker!
    private var gestureRecognizer: GestureRecognizer!

    private let hidManager = HIDRemoteManager()
    private let dispatcher = EventDispatcher()
    private let appObserver = AppObserver()
    private var multitouchBridge: MultitouchBridge!

    private var connectedRemote: ConnectedRemoteInfo?
    private var hidStatusText: String = "初始化中..."
    private var lastEventText: String = "尚無按鍵紀錄"
    private var longPressTimer: Timer?
    private var diagFrameCounter = 0
    private var cursorMoveCount = 0
    private var loggedCursorMoves = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        config = configStore.loadOrCreate()
        resolver = ProfileResolver(config: config)
        pressTracker = ButtonPressTracker(longPressThreshold: config.longPressThreshold)
        DiagLog.write("launch AXIsProcessTrusted=\(AXIsProcessTrusted()) inputMonitoring=\(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted) bundle=\(Bundle.main.bundlePath)")
        DiagLog.write("config \(configStore.configURL.path): swipeDeadzone=\(config.gestureSettings.swipeDeadzone) swipeCooldown=\(config.gestureSettings.swipeCooldown) trackpadSensitivity=\(config.gestureSettings.trackpadSensitivity) defaultMode=\(config.defaultMode.rawValue) (ignored: unified trackpad)")
        DiagLog.write("unified mode: touch surface = trackpad, direction ring = arrow keys, no mode switching")
        healthTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            guard let self, let remote = self.connectedRemote, !self.multitouchBridge.isActive,
                  self.multitouchRetryTimer == nil else { return }
            // A stream stopped on purpose for idle must stay stopped until the next button press.
            guard self.touchIdlePolicy.allowsHealthReattach else { return }
            DiagLog.write("health: remote connected but touch surface inactive; re-attaching")
            self.attachMultitouch(targetDeviceID: remote.multitouchID, attempt: 0)
        }
        gestureRecognizer = GestureRecognizer(mode: .trackpad, settings: config.gestureSettings)

        setupMenuBar()
        setupPipelines()

        enableLaunchAtLoginOnce()
        DiagLog.write("launchAtLogin status=\(Self.describeLoginStatus(SMAppService.mainApp.status))")
        hidManager.start(seizeDevice: config.seizeDevice)
        idleCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.checkTouchIdle()
        }
        longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let events = self.pressTracker.pollLongPresses(at: now)
            for ev in events {
                self.handleButtonEvent(ev)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        longPressTimer?.invalidate()
        multitouchBridge?.stop()
        hidManager.stop()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let symbolName = "cursorarrow.motionlines"
        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "SiriRemoteMini") {
            img.isTemplate = true
            button.image = img
            button.title = ""
        } else {
            button.title = "🖱"
        }
        button.appearsDisabled = (connectedRemote == nil)
    }

    private var multitouchRetryTimer: Timer?
    private var healthTimer: Timer?
    /// Stops the touch stream after 3 minutes without touch or button activity (battery saving).
    private var touchIdlePolicy = TouchIdlePolicy(now: ProcessInfo.processInfo.systemUptime)
    private var idleCheckTimer: Timer?

    /// The remote's button interface shows up ~0.1 s before macOS finishes starting its
    /// AppleMultitouchDevice (19:35:30.9 vs 19:35:31.0 and 19:38:53.67 vs 19:38:53.76),
    /// so one attach attempt right after the button interface matches finds no remote
    /// touch surface. Retry until it appears.
    private func checkTouchIdle() {
        let now = ProcessInfo.processInfo.systemUptime
        guard connectedRemote != nil,
              touchIdlePolicy.shouldStop(at: now, streamActive: multitouchBridge.isActive) else { return }
        multitouchRetryTimer?.invalidate()
        multitouchRetryTimer = nil
        multitouchBridge.stop()
        gestureRecognizer.reset()
        DiagLog.write(String(format: "touch idle: no touch or button activity for %.0f s (limit %.0f s); multitouch stream stopped, buttons stay active", touchIdlePolicy.idleSeconds(at: now), touchIdlePolicy.idleTimeout))
    }

    private func attachMultitouch(targetDeviceID: UInt64, attempt: Int) {
        multitouchRetryTimer?.invalidate()
        multitouchRetryTimer = nil
        guard connectedRemote != nil else { return }
        guard touchIdlePolicy.allowsHealthReattach else { return }
        if multitouchBridge.start(targetDeviceID: targetDeviceID) {
            if attempt > 0 { DiagLog.write("MultitouchBridge: attached on retry #\(attempt)") }
            return
        }
        guard attempt < 60 else {
            DiagLog.write("MultitouchBridge: gave up attaching remote touch surface after \(attempt) retries")
            return
        }
        multitouchRetryTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            self?.attachMultitouch(targetDeviceID: targetDeviceID, attempt: attempt + 1)
        }
    }

    private func setupPipelines() {
        multitouchBridge = MultitouchBridge { [weak self] frame in
            guard let self else { return }
            if frame.fingerCount > 0 || self.touchIdlePolicy.isTouching {
                self.touchIdlePolicy.noteTouchFrame(fingerCount: frame.fingerCount, at: ProcessInfo.processInfo.systemUptime)
            }
            let outputs = self.gestureRecognizer.process(frame: frame)
            self.diagFrameCounter += 1
            if self.diagFrameCounter <= 400 {
                DiagLog.write("gesture trackpad state=\(frame.state) x=\(String(format: "%.3f", frame.x)) y=\(String(format: "%.3f", frame.y)) -> \(outputs)")
            }
            self.handleGestureOutputs(outputs)
        }

        hidManager.onStatusMessage = { [weak self] msg in
            self?.hidStatusText = msg
        }

        hidManager.onConnectionChanged = { [weak self] info in
            guard let self else { return }
            self.connectedRemote = info
            self.updateStatusIcon()
            if let info {
                self.touchIdlePolicy.reset(at: ProcessInfo.processInfo.systemUptime)
                self.attachMultitouch(targetDeviceID: info.multitouchID, attempt: 0)
            } else {
                self.touchIdlePolicy.reset(at: ProcessInfo.processInfo.systemUptime)
                self.multitouchRetryTimer?.invalidate()
                self.multitouchRetryTimer = nil
                self.multitouchBridge.stop()
                self.pressTracker.reset()
                self.gestureRecognizer.reset()
                self.dispatcher.setLeftMouseHeld(false)
            }
        }

        hidManager.onButtonInput = { [weak self] button, isPressed, timestamp in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if isPressed {
                if self.touchIdlePolicy.buttonPressed(at: now) {
                    DiagLog.write("touch idle: button \(button.rawValue) pressed; restarting multitouch stream")
                    if let remote = self.connectedRemote {
                        self.attachMultitouch(targetDeviceID: remote.multitouchID, attempt: 0)
                    }
                }
            } else {
                self.touchIdlePolicy.noteButtonActivity(at: now)
            }
            let events = self.pressTracker.handle(button: button, isPressed: isPressed, at: timestamp)
            for ev in events {
                self.handleButtonEvent(ev)
            }
        }

        hidManager.onRelativeAxis = { [weak self] dx, dy, timestamp in
            guard let self else { return }
            // Only use HID relative axis fallback when MultitouchSupport is not actively streaming
            guard !self.multitouchBridge.isActive else { return }
            let outputs = self.gestureRecognizer.processRelativeHIDAxis(dx: dx, dy: dy, timestamp: timestamp)
            self.handleGestureOutputs(outputs)
        }

        // Unified behavior: per-app preferredMode is decoded from config.json but no longer switches anything.
    }

    private func handleGestureOutputs(_ outputs: [GestureOutput]) {
        for out in outputs {
            switch out {
            case .cursorMove(let dx, let dy):
                cursorMoveCount += 1
                if loggedCursorMoves < 20 {
                    loggedCursorMoves += 1
                    DiagLog.write(String(format: "SiriRemoteMini cursorMove dx=%.2f dy=%.2f", dx, dy))
                }
                let before = CGEvent(source: nil)?.location ?? .zero
                dispatcher.moveCursor(dx: dx, dy: dy)
                if loggedCursorMoves <= 40 {
                    let after = CGEvent(source: nil)?.location ?? .zero
                    DiagLog.write(String(format: "cursor before=(%.1f,%.1f) after=(%.1f,%.1f)", before.x, before.y, after.x, after.y))
                }
            case .scroll(let dx, let dy):
                dispatcher.postScroll(dx: dx, dy: dy)
            case .swipe:
                break // Remote-mode swipes are no longer produced.
            }
        }
    }

    private func handleButtonEvent(_ event: ButtonEvent) {
        // Touch-surface click always acts as the left mouse button and supports click-and-drag via raw down/up.
        if event.button == .select {
            if event.kind == .down {
                dispatcher.setLeftMouseHeld(true)
                lastEventText = "觸控板點按 ↓"
                return
            } else if event.kind == .up {
                dispatcher.setLeftMouseHeld(false)
                lastEventText = "觸控板點按 ↑"
                return
            } else if event.kind == .longPress {
                dispatcher.setLeftMouseHeld(false)
                let action = resolver.resolveAction(
                    for: .select,
                    isLongPress: true,
                    bundleIdentifier: appObserver.currentApp.bundleIdentifier,
                    mode: .trackpad
                )
                execute(action, label: "長按 \(event.button.displayName)")
                return
            }
            return
        }

        // 2nd/3rd/4th-gen aluminum remotes: ignore a Power tap so an accidental press never sleeps the
        // display; a deliberate long press still runs the configured Power action.
        if event.button == .power, let remote = connectedRemote, remote.model.requiresLongPressForPower {
            if event.kind == .shortPress {
                DiagLog.write("power tap ignored on \(remote.model.description) (long-press Power to sleep display)")
                lastEventText = "電源鍵短按已忽略（長按才關閉螢幕）"
                return
            }
        }

        switch event.kind {
        case .shortPress:
            let action = resolver.resolveAction(
                for: event.button,
                isLongPress: false,
                bundleIdentifier: appObserver.currentApp.bundleIdentifier,
                mode: gestureRecognizer.mode
            )
            execute(action, label: event.button.displayName)

        case .longPress:
            var action = resolver.resolveAction(
                for: event.button,
                isLongPress: true,
                bundleIdentifier: appObserver.currentApp.bundleIdentifier,
                mode: gestureRecognizer.mode
            )
            // 2nd/3rd/4th gen: Power has no long-press binding, so a long press runs the normal
            // (short-press) Power action, e.g. sleepDisplay, while a tap is ignored above.
            if action == .none, event.button == .power, let remote = connectedRemote, remote.model.requiresLongPressForPower {
                action = resolver.resolveAction(
                    for: .power,
                    isLongPress: false,
                    bundleIdentifier: appObserver.currentApp.bundleIdentifier,
                    mode: gestureRecognizer.mode
                )
            }
            // Siri button: users naturally either tap or press-and-hold; fall back to the
            // short-press binding (triggerSiriOrDictation) when no long-press action is set.
            if action == .none, event.button == .siri {
                action = resolver.resolveAction(
                    for: .siri,
                    isLongPress: false,
                    bundleIdentifier: appObserver.currentApp.bundleIdentifier,
                    mode: gestureRecognizer.mode
                )
            }
            execute(action, label: "長按 \(event.button.displayName)")

        case .down, .up:
            break
        }
    }

    private func execute(_ action: RemoteAction, label: String) {
        lastEventText = label
        if action == .toggleMode {
            return // Mode switching was removed; ignore legacy toggleMode bindings.
        }
        dispatcher.perform(action)
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        // 1. Remote status
        if let remote = connectedRemote {
            let seizeLabel = remote.isSeized ? "獨佔接管" : "共享模式"
            let item = NSMenuItem(title: "🟢 已連線：\(remote.model.description) [\(seizeLabel)]", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            let item = NSMenuItem(title: "⚪ 未連線（等待 Siri Remote：1 代 A1513 / A1962、2 代 A2540、3 代 A2854、4 代 0x0316）", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        let hidItem = NSMenuItem(title: "HID 狀態：\(hidStatusText)", action: nil, keyEquivalent: "")
        hidItem.isEnabled = false
        menu.addItem(hidItem)

        multitouchBridge.refreshDeviceList()
        let mtState = multitouchBridge.isActive ? "MultitouchSupport 串流中" : (touchIdlePolicy.isStoppedForIdle ? "閒置已停止（按任一鍵恢復）" : "未接上遙控器觸控面（HID 軸向備援）")
        let mtItem = NSMenuItem(title: "觸控面：\(mtState)", action: nil, keyEquivalent: "")
        mtItem.isEnabled = false
        menu.addItem(mtItem)

        let framesItem = NSMenuItem(title: "觸控訊框：\(multitouchBridge.frameCount)（有手指 \(multitouchBridge.touchFrameCount)）最近 \(multitouchBridge.lastFrameText)", action: nil, keyEquivalent: "")
        framesItem.isEnabled = false
        menu.addItem(framesItem)

        let devItem = NSMenuItem(title: "多點觸控裝置：\(multitouchBridge.deviceListText)", action: nil, keyEquivalent: "")
        devItem.isEnabled = false
        menu.addItem(devItem)

        let hidCountItem = NSMenuItem(title: "HID 事件：按鍵 \(hidManager.buttonValueCount)／軸向 \(hidManager.axisValueCount)　游標移動 \(cursorMoveCount)", action: nil, keyEquivalent: "")
        hidCountItem.isEnabled = false
        menu.addItem(hidCountItem)

        menu.addItem(.separator())

        // 2. Unified behavior summary
        let unifiedItem = NSMenuItem(title: "觸控面：觸控板（移動游標／右緣捲動／按下＝左鍵）＋方向環：方向鍵", action: nil, keyEquivalent: "")
        unifiedItem.isEnabled = false
        menu.addItem(unifiedItem)

        let lastItem = NSMenuItem(title: "最近操作：\(lastEventText)", action: nil, keyEquivalent: "")
        lastItem.isEnabled = false
        menu.addItem(lastItem)

        menu.addItem(.separator())

        // 3. Permissions
        let axGranted = AXIsProcessTrusted()
        let axItem = NSMenuItem(
            title: axGranted ? "✅ 輔助使用權限：已授權" : "⚠️ 輔助使用權限：未授權（點此開啟設定）",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        axItem.target = self
        menu.addItem(axItem)

        let imStatus = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
        let imGranted = (imStatus == kIOHIDAccessTypeGranted)
        let imItem = NSMenuItem(
            title: imGranted ? "✅ 輸入監控權限：已授權" : "⚠️ 輸入監控權限：未授權（點此開啟設定）",
            action: #selector(openInputMonitoringSettings),
            keyEquivalent: ""
        )
        imItem.target = self
        menu.addItem(imItem)

        menu.addItem(.separator())

        // 4. Config & Quit
        let openCfg = NSMenuItem(title: "開啟設定檔 (config.json)", action: #selector(openConfigFile), keyEquivalent: ",")
        openCfg.target = self
        menu.addItem(openCfg)

        let reloadCfg = NSMenuItem(title: "重新載入設定檔", action: #selector(reloadConfig), keyEquivalent: "r")
        reloadCfg.target = self
        menu.addItem(reloadCfg)

        let loginStatus = SMAppService.mainApp.status
        let loginItem = NSMenuItem(title: "登入時自動啟動", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = (loginStatus == .enabled) ? .on : .off
        if loginStatus == .requiresApproval {
            loginItem.title = "登入時自動啟動（需在系統設定 → 登入項目 允許）"
        }
        menu.addItem(loginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "結束 SiriRemoteMini", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func openAccessibilitySettings() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openInputMonitoringSettings() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openConfigFile() {
        _ = configStore.loadOrCreate()
        NSWorkspace.shared.open(configStore.configURL)
    }

    @objc private func reloadConfig() {
        config = configStore.loadOrCreate()
        resolver = ProfileResolver(config: config)
        pressTracker.longPressThreshold = config.longPressThreshold
        gestureRecognizer.settings = config.gestureSettings
        hidManager.start(seizeDevice: config.seizeDevice)
        updateStatusIcon()
    }

    /// Registers the app as a login item once (first launch of the gen3 build from /Applications).
    /// After that the menu toggle "登入時自動啟動" is the only thing that changes it.
    private func enableLaunchAtLoginOnce() {
        let key = "didAutoEnableLaunchAtLogin"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: key) else { return }
        guard Bundle.main.bundlePath.hasPrefix("/Applications/") else {
            DiagLog.write("launchAtLogin auto-enable skipped: not running from /Applications (\(Bundle.main.bundlePath))")
            return
        }
        let service = SMAppService.mainApp
        if service.status == .enabled {
            defaults.set(true, forKey: key)
            return
        }
        do {
            try service.register()
            defaults.set(true, forKey: key)
            DiagLog.write("launchAtLogin auto-enabled once -> status=\(Self.describeLoginStatus(service.status))")
        } catch {
            DiagLog.write("launchAtLogin auto-enable failed: \(error.localizedDescription) status=\(Self.describeLoginStatus(service.status))")
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
            DiagLog.write("launchAtLogin toggled -> status=\(Self.describeLoginStatus(service.status))")
        } catch {
            DiagLog.write("launchAtLogin toggle failed: \(error.localizedDescription) status=\(Self.describeLoginStatus(service.status))")
            hidStatusText = "登入時自動啟動設定失敗：\(error.localizedDescription)"
        }
    }

    static func describeLoginStatus(_ status: SMAppService.Status) -> String {
        switch status {
        case .enabled: return "enabled"
        case .notRegistered: return "notRegistered"
        case .requiresApproval: return "requiresApproval"
        case .notFound: return "notFound"
        @unknown default: return "unknown(\(status.rawValue))"
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
