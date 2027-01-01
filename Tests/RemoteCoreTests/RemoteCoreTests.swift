import Foundation
import Testing
@testable import RemoteCore

@Suite("RemoteCore Tests")
struct RemoteCoreTests {

    @Test("Supported 1st-gen Siri Remote models and Magic Trackpad exclusion")
    func supportedModels() {
        #expect(SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x0266))
        #expect(SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x026D))
        #expect(SiriRemoteModel.isSupported(vendorID: 0x05AC, productID: 0x0266))
        #expect(!SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x0324)) // Magic Trackpad
        #expect(SiriRemoteModel(productID: 0x0266) == .a1513)
        #expect(SiriRemoteModel(productID: 0x026D) == .a1962)
    }

    @Test("HID button decoding for 1st-gen Siri Remote")
    func hidButtonDecoding() {
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x01, usage: 0x86, value: 1)?.button == .menu)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x40, value: 1)?.button == .menu)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xCD, value: 1)?.button == .playPause)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xE9, value: 1)?.button == .volumeUp)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xEA, value: 1)?.button == .volumeDown)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xCF, value: 1)?.button == .siri)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x221, value: 1)?.button == .siri)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x223, value: 1)?.button == .tvHome)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x09, usage: 0x01, value: 1)?.button == .select)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x09, usage: 0x01, value: 0)?.isPressed == false)
    }

    @Test("Short press and long press detection without double-firing")
    func shortAndLongPressDetection() {
        let tracker = ButtonPressTracker(longPressThreshold: 0.45)

        let down1 = tracker.handle(button: .menu, isPressed: true, at: 1.0)
        #expect(down1.map(\.kind) == [.down])
        let up1 = tracker.handle(button: .menu, isPressed: false, at: 1.2)
        #expect(up1.map(\.kind) == [.up, .shortPress])

        _ = tracker.handle(button: .menu, isPressed: true, at: 2.0)
        #expect(tracker.pollLongPresses(at: 2.3).isEmpty)
        let polled = tracker.pollLongPresses(at: 2.5)
        #expect(polled.map(\.kind) == [.longPress])
        let up2 = tracker.handle(button: .menu, isPressed: false, at: 2.6)
        #expect(up2.map(\.kind) == [.up])
    }

    @Test("Unified: touch surface always moves the cursor, even when constructed with legacy .remote mode")
    func unifiedTouchAlwaysMovesCursor() {
        for legacy in [ControlMode.remote, ControlMode.trackpad] {
            let r = GestureRecognizer(mode: legacy, settings: GestureSettings(swipeDeadzone: 0.11, swipeCooldown: 0.18))
            _ = r.process(frame: TouchFrame(x: 0.40, y: 0.31, state: .began, timestamp: 10.0))
            var moves = 0
            var swipes = 0
            var totalDX = 0.0
            // Continuous rightward travel of ~0.5, which used to fire Remote-mode swipes.
            for i in 1...60 {
                let x = 0.40 + 0.5 * Double(i) / 60.0
                for o in r.process(frame: TouchFrame(x: x, y: 0.31, state: .moved, timestamp: 10.0 + 0.016 * Double(i))) {
                    if case .cursorMove(let dx, _) = o { moves += 1; totalDX += dx }
                    if case .swipe = o { swipes += 1 }
                }
            }
            #expect(moves > 50)
            #expect(totalDX > 0)
            #expect(swipes == 0)
        }
    }

    @Test("Trackpad cursor precision and right-edge scroll")
    func trackpadCursorAndRightEdgeScroll() {
        let recognizer = GestureRecognizer(mode: .trackpad)

        _ = recognizer.process(frame: TouchFrame(x: 0.4, y: 0.5, state: .began, timestamp: 1.0))
        let moved = recognizer.process(frame: TouchFrame(x: 0.45, y: 0.5, state: .moved, timestamp: 1.02))
        if case .cursorMove(let dx, let dy) = moved.first {
            #expect(dx > 0)
            #expect(abs(dy) < 0.001)
        } else {
            Issue.record("Expected cursorMove")
        }
        _ = recognizer.process(frame: TouchFrame(x: 0.45, y: 0.5, state: .ended, timestamp: 1.05))

        _ = recognizer.process(frame: TouchFrame(x: 0.88, y: 0.5, state: .began, timestamp: 2.0))
        let scrolled = recognizer.process(frame: TouchFrame(x: 0.88, y: 0.6, state: .moved, timestamp: 2.02))
        if case .scroll(_, let dy) = scrolled.first {
            #expect(dy < 0)
        } else {
            Issue.record("Expected scroll output in right-edge zone")
        }
    }

    @Test("Unified button mapping: Select = left click, Back = Esc, D-pad = arrows, legacy toggleMode ignored")
    func unifiedButtonMapping() throws {
        let config = SiriRemoteConfig.defaultConfig()
        let encoded = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(SiriRemoteConfig.self, from: encoded)
        #expect(config == decoded)

        let resolver = ProfileResolver(config: decoded)
        let apps: [String?] = [nil, "com.firecore.infuse", "com.apple.Safari", "com.apple.TV",
                               "com.apple.Safari.WebApp.00000000-0000-0000-0000-000000000001"]
        for app in apps {
            #expect(resolver.resolveAction(for: .select, isLongPress: false, bundleIdentifier: app) == .mouseClick(.left))
            #expect(resolver.resolveAction(for: .menu, isLongPress: false, bundleIdentifier: app) == .keyCombo(keyCode: 53, modifiers: [], label: "Escape"))
            // Long-press Back used to toggle modes; now it does nothing.
            #expect(resolver.resolveAction(for: .menu, isLongPress: true, bundleIdentifier: app) == .none)
            let arrows: [(RemoteButton, UInt16)] = [(.up, 126), (.down, 125), (.left, 123), (.right, 124)]
            for (button, code) in arrows {
                let action = resolver.resolveAction(for: button, isLongPress: false, bundleIdentifier: app)
                guard case .keyCombo(let keyCode, let modifiers, _) = action else {
                    Issue.record("\(button) resolved to \(action)")
                    continue
                }
                #expect(keyCode == code)
                #expect(modifiers.isEmpty)
            }
        }
        // Other buttons keep their configured bindings.
        #expect(resolver.resolveAction(for: .playPause, isLongPress: false, bundleIdentifier: "com.firecore.infuse") == .keyCombo(keyCode: 49, modifiers: [], label: "Space"))
        #expect(resolver.resolveAction(for: .volumeUp, isLongPress: false, bundleIdentifier: "com.firecore.infuse") == .mediaKey(.volumeUp))
        #expect(resolver.resolveAction(for: .tvHome, isLongPress: false, bundleIdentifier: nil) == .missionControl)
        #expect(resolver.resolveAction(for: .power, isLongPress: false, bundleIdentifier: nil) == .sleepDisplay)
        #expect(resolver.resolveAction(for: .select, isLongPress: true, bundleIdentifier: nil) == .mouseClick(.right))
    }

    @Test("Trackpad mode: live-style frames that start in state .moved (no .began) still move the cursor")
    func trackpadMovedWithoutBegan() {
        let r = GestureRecognizer(mode: .trackpad)
        // First frame of a touch can arrive as state 4 (.moved) on the 1st-gen remote.
        #expect(r.process(frame: TouchFrame(x: 0.40, y: 0.50, state: .moved, timestamp: 1.00)).isEmpty)
        var moves = 0
        var totalDX = 0.0
        for i in 1...10 {
            let out = r.process(frame: TouchFrame(x: 0.40 + 0.01 * Double(i), y: 0.50, state: .moved, timestamp: 1.0 + 0.015 * Double(i)))
            for o in out { if case .cursorMove(let dx, _) = o { moves += 1; totalDX += dx } }
        }
        #expect(moves == 10)
        #expect(totalDX > 0)
    }

    @Test("Unified: frames that start as .moved still move the cursor even with legacy .remote mode")
    func unifiedMovedWithoutBegan() {
        let r = GestureRecognizer(mode: .remote, settings: GestureSettings(swipeDeadzone: 0.2, swipeCooldown: 0.2))
        _ = r.process(frame: TouchFrame(x: 0.3, y: 0.5, state: .moved, timestamp: 1.0))
        let out = r.process(frame: TouchFrame(x: 0.6, y: 0.5, state: .moved, timestamp: 1.1))
        guard case .cursorMove(let dx, _)? = out.first else {
            Issue.record("Expected cursorMove, got \(out)")
            return
        }
        #expect(dx > 0)
    }
    @Test("A1962 touch-surface click (Consumer 0x0C/0x80) decodes as select, press and release")
    func touchSurfaceClickDecodesAsSelect() {
        let down = SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x80, value: 1)
        #expect(down?.button == .select)
        #expect(down?.isPressed == true)
        let up = SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x80, value: 0)
        #expect(up?.button == .select)
        #expect(up?.isPressed == false)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x60, value: 1)?.button == .tvHome)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x04, value: 1)?.button == .siri)
    }

    @Test("Click press/release edges drive trackpad-mode mouse down/up")
    func clickEdgesForDrag() {
        let tracker = ButtonPressTracker(longPressThreshold: 0.45)
        let d = SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x80, value: 1)!
        let u = SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x80, value: 0)!
        #expect(tracker.handle(button: d.button, isPressed: d.isPressed, at: 5.0).map(\.kind) == [.down])
        #expect(tracker.handle(button: u.button, isPressed: u.isPressed, at: 5.1).map(\.kind) == [.up, .shortPress])
    }

    @Test("Supported 2nd/3rd-gen aluminum Siri Remote models (0x0314 / 0x0315)")
    func supportedAluminumModels() {
        #expect(SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x0315))
        #expect(SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x0314))
        #expect(SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 789))
        #expect(SiriRemoteModel(productID: 0x0315) == .a2854)
        #expect(SiriRemoteModel(productID: 0x0314) == .a2540)
        #expect(SiriRemoteModel.a2854.productID == 0x0315)
        // Unrelated Apple Bluetooth devices stay excluded
        #expect(!SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x0321)) // Magic Keyboard
        #expect(!SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x0324)) // Magic Trackpad
        #expect(!SiriRemoteModel.isSupported(vendorID: 0x1234, productID: 0x0315))
    }

    @Test("Power tap is ignored only on aluminum 2nd/3rd-gen remotes")
    func powerLongPressPolicy() {
        #expect(SiriRemoteModel.a2854.requiresLongPressForPower)
        #expect(SiriRemoteModel.a2540.requiresLongPressForPower)
        #expect(!SiriRemoteModel.a1513.requiresLongPressForPower)
        #expect(!SiriRemoteModel.a1962.requiresLongPressForPower)
    }

    @Test("3rd-gen A2854 button usages from its Consumer Control report descriptor")
    func gen3ButtonDecoding() {
        // Report descriptor usages: 0C/60, 0C/E9, 0C/EA, 0C/80, 0C/30, 0C/04, 01/86,
        // 0C/E2, 0C/CD, 0C/42, 0C/45, 0C/43, 0C/44
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x60, value: 1)?.button == .tvHome)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xE9, value: 1)?.button == .volumeUp)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xEA, value: 1)?.button == .volumeDown)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x80, value: 1)?.button == .select)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x30, value: 1)?.button == .power)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x04, value: 1)?.button == .siri)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x01, usage: 0x86, value: 1)?.button == .menu)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xE2, value: 1)?.button == .mute)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0xCD, value: 1)?.button == .playPause)
        // Clickpad ring: HID Consumer Menu Up/Down/Left/Right
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x42, value: 1)?.button == .up)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x43, value: 1)?.button == .down)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x44, value: 1)?.button == .left)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x45, value: 1)?.button == .right)
        #expect(SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: 0x45, value: 0)?.isPressed == false)
    }

    @Test("Supported 4th-gen Siri Remote (0x0316) reuses the aluminum-remote behavior")
    func supportedGen4Model() {
        #expect(SiriRemoteModel.isSupported(vendorID: 0x004C, productID: 0x0316))
        #expect(SiriRemoteModel.isSupported(vendorID: 0x05AC, productID: 790))
        #expect(SiriRemoteModel(productID: 0x0316) == .gen4)
        #expect(SiriRemoteModel.gen4.productID == 0x0316)
        #expect(SiriRemoteModel.gen4.requiresLongPressForPower)
        #expect(!SiriRemoteModel.isSupported(vendorID: 0x1234, productID: 0x0316))
        // Earlier generations stay supported
        for pid in [0x0266, 0x026D, 0x0314, 0x0315] {
            #expect(SiriRemoteModel.isSupported(vendorID: 0x004C, productID: pid))
        }
    }

    @Test("4th-gen 0x0316 button usages from its Consumer Control report descriptor")
    func gen4ButtonDecoding() {
        // Measured 2026-12-29, report ID 0xFB: 0C/60, 0C/E9, 0C/EA, 0C/80, 0C/30, 0C/04, 01/86,
        // 0C/E2, 0C/CD, 0C/42, 0C/45, 0C/43, 0C/44 (identical usage list to 3rd-gen A2854)
        let expected: [(UInt32, UInt32, RemoteButton)] = [
            (0x0C, 0x60, .tvHome), (0x0C, 0xE9, .volumeUp), (0x0C, 0xEA, .volumeDown),
            (0x0C, 0x80, .select), (0x0C, 0x30, .power), (0x0C, 0x04, .siri),
            (0x01, 0x86, .menu), (0x0C, 0xE2, .mute), (0x0C, 0xCD, .playPause),
            (0x0C, 0x42, .up), (0x0C, 0x45, .right), (0x0C, 0x43, .down), (0x0C, 0x44, .left)
        ]
        for (page, usage, button) in expected {
            #expect(SiriRemoteHIDDecoder.decode(usagePage: page, usage: usage, value: 1)?.button == button)
            #expect(SiriRemoteHIDDecoder.decode(usagePage: page, usage: usage, value: 1)?.isPressed == true)
            #expect(SiriRemoteHIDDecoder.decode(usagePage: page, usage: usage, value: 0)?.isPressed == false)
        }
    }

    @Test("Direction buttons resolve to arrow keys from the global profile")
    func directionBindingsResolveToArrows() {
        let resolver = ProfileResolver(config: SiriRemoteConfig.defaultConfig())
        let expected: [(RemoteButton, UInt16)] = [(.up, 126), (.down, 125), (.left, 123), (.right, 124)]
        for (button, code) in expected {
            for mode in [ControlMode.remote, ControlMode.trackpad] {
                let action = resolver.resolveAction(for: button, isLongPress: false, bundleIdentifier: nil, mode: mode)
                guard case .keyCombo(let keyCode, let modifiers, _) = action else {
                    Issue.record("\(button) in \(mode) resolved to \(action), expected an arrow key")
                    continue
                }
                #expect(keyCode == code)
                #expect(modifiers.isEmpty)
            }
        }
    }

    @Test("Backwards-compatible loading of existing config.json keys")
    func legacyConfigLoadsAndKeepsTrackpadFeel() throws {
        let json = """
        {
          "version": 1,
          "defaultMode": "remote",
          "longPressThreshold": 0.45,
          "seizeDevice": true,
          "gestureSettings": {
            "accelerationMultiplier": 1.65, "invertY": true, "precisionMultiplier": 0.45,
            "precisionThreshold": 0.008, "rightEdgeScrollThreshold": 0.8, "scrollSensitivity": 260,
            "swipeCooldown": 0.18, "swipeDeadzone": 0.11, "trackpadSensitivity": 620
          },
          "globalProfile": {
            "id": "global", "name": "系統預設 (Global)", "bundleIdentifiers": [],
            "bindings": {
              "select": {"keyCode": 36, "label": "Return", "type": "keyCombo"},
              "menu": {"keyCode": 53, "label": "Escape", "type": "keyCombo"},
              "power": {"type": "sleepDisplay"},
              "tvHome": {"type": "missionControl"}
            },
            "longPressBindings": { "menu": {"type": "toggleMode"} }
          },
          "appProfiles": [
            {
              "id": "netflix-webapp", "name": "Netflix TV (Safari Web App)",
              "bundleIdentifiers": ["com.apple.Safari.WebApp.00000000-0000-0000-0000-000000000001"],
              "preferredMode": "remote",
              "bindings": { "select": {"keyCode": 36, "label": "Return", "type": "keyCombo"} },
              "longPressBindings": { "menu": {"type": "toggleMode"} }
            }
          ]
        }
        """
        let config = try JSONDecoder().decode(SiriRemoteConfig.self, from: Data(json.utf8))
        #expect(config.defaultMode == .remote) // decoded, but ignored by the unified behavior
        #expect(config.appProfiles.first?.preferredMode == .remote)
        let g = config.gestureSettings
        #expect(g.trackpadSensitivity == 620)
        #expect(g.accelerationMultiplier == 1.65)
        #expect(g.invertY == true)
        #expect(g.precisionMultiplier == 0.45)
        #expect(g.precisionThreshold == 0.008)
        #expect(g.rightEdgeScrollThreshold == 0.8)
        #expect(g.scrollSensitivity == 260)
        #expect(g.swipeDeadzone == 0.11)
        #expect(g.swipeCooldown == 0.18)

        let resolver = ProfileResolver(config: config)
        let netflix = "com.apple.Safari.WebApp.00000000-0000-0000-0000-000000000001"
        #expect(resolver.resolveAction(for: .select, isLongPress: false, bundleIdentifier: netflix) == .mouseClick(.left))
        #expect(resolver.resolveAction(for: .menu, isLongPress: true, bundleIdentifier: netflix) == .none)
        #expect(resolver.resolveAction(for: .menu, isLongPress: true, bundleIdentifier: nil) == .none)

        // Loading through ConfigStore must not rewrite the file.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("srm-unified-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("config.json")
        try Data(json.utf8).write(to: url)
        let loaded = ConfigStore(configURL: url).loadOrCreate()
        #expect(loaded.gestureSettings.trackpadSensitivity == 620)
        #expect(try Data(contentsOf: url) == Data(json.utf8))
    }

    @Test("3rd-gen D-pad usages map to arrow keys under the unified mapping")
    func gen3DpadUnifiedArrows() {
        let resolver = ProfileResolver(config: SiriRemoteConfig.defaultConfig())
        let cases: [(UInt32, UInt16)] = [(0x42, 126), (0x43, 125), (0x44, 123), (0x45, 124)]
        for (usage, code) in cases {
            let decoded = SiriRemoteHIDDecoder.decode(usagePage: 0x0C, usage: usage, value: 1)
            #expect(decoded != nil)
            guard let button = decoded?.button else { continue }
            let action = resolver.resolveAction(for: button, isLongPress: false, bundleIdentifier: "com.apple.TV")
            guard case .keyCombo(let keyCode, let modifiers, _) = action else {
                Issue.record("D-pad 0C/\(String(usage, radix: 16)) resolved to \(action)")
                continue
            }
            #expect(keyCode == code)
            #expect(modifiers.isEmpty)
        }
    }
}

@Suite("Touch idle policy (stop touch stream after 3 minutes idle)")
struct TouchIdlePolicyTests {
    @Test("Default idle timeout is 3 minutes")
    func defaultTimeout() {
        #expect(TouchIdlePolicy.defaultIdleTimeout == 180)
    }

    @Test("Does not stop before the timeout, stops once at the timeout")
    func stopsAtTimeout() {
        var p = TouchIdlePolicy(now: 1000)
        let r1 = p.shouldStop(at: 1000 + 179, streamActive: true)
        #expect(!r1)
        #expect(!p.isStoppedForIdle)
        let r2 = p.shouldStop(at: 1000 + 180, streamActive: true)
        #expect(r2)
        #expect(p.isStoppedForIdle)
        // Only reported once
        let r3 = p.shouldStop(at: 1000 + 400, streamActive: true)
        #expect(!r3)
    }

    @Test("Touch and button activity postpone the idle stop")
    func activityPostponesStop() {
        var p = TouchIdlePolicy(now: 0)
        p.noteTouchFrame(fingerCount: 1, at: 100)
        p.noteTouchFrame(fingerCount: 1, at: 101)
        p.noteTouchFrame(fingerCount: 0, at: 102) // finger lifted
        let r4 = p.shouldStop(at: 102 + 179, streamActive: true)
        #expect(!r4)
        p.noteButtonActivity(at: 200)
        let r5 = p.shouldStop(at: 200 + 179, streamActive: true)
        #expect(!r5)
        let r6 = p.shouldStop(at: 200 + 180, streamActive: true)
        #expect(r6)
    }

    @Test("Never stops while a finger is on the surface")
    func fingerDownPreventsStop() {
        var p = TouchIdlePolicy(now: 0)
        p.noteTouchFrame(fingerCount: 1, at: 10)
        // Finger resting without new frames for a long time is still a touch in progress
        let r7 = p.shouldStop(at: 10 + 600, streamActive: true)
        #expect(!r7)
        p.noteTouchFrame(fingerCount: 0, at: 700)
        let r8 = p.shouldStop(at: 700 + 179, streamActive: true)
        #expect(!r8)
        let r9 = p.shouldStop(at: 700 + 180, streamActive: true)
        #expect(r9)
    }

    @Test("Does nothing when the stream is not active")
    func inactiveStreamNotStopped() {
        var p = TouchIdlePolicy(now: 0)
        let r10 = p.shouldStop(at: 1000, streamActive: false)
        #expect(!r10)
        #expect(!p.isStoppedForIdle)
    }

    @Test("While idle-stopped, health check may not re-attach; a button press resumes")
    func buttonPressResumes() {
        var p = TouchIdlePolicy(now: 0)
        #expect(p.allowsHealthReattach)
        let r11 = p.shouldStop(at: 180, streamActive: true)
        #expect(r11)
        #expect(!p.allowsHealthReattach)
        // Button release alone does not resume
        p.noteButtonActivity(at: 300)
        #expect(p.isStoppedForIdle)
        #expect(!p.allowsHealthReattach)
        let r12 = p.buttonPressed(at: 301)
        #expect(r12)
        #expect(!p.isStoppedForIdle)
        #expect(p.allowsHealthReattach)
        // A later press while running does not request another restart
        let r13 = p.buttonPressed(at: 302)
        #expect(!r13)
        // Idle counting restarts from the resume press
        let r14 = p.shouldStop(at: 302 + 179, streamActive: true)
        #expect(!r14)
        let r15 = p.shouldStop(at: 302 + 180, streamActive: true)
        #expect(r15)
    }

    @Test("Reconnect resets the idle state")
    func reconnectResets() {
        var p = TouchIdlePolicy(now: 0)
        let r16 = p.shouldStop(at: 180, streamActive: true)
        #expect(r16)
        p.reset(at: 500)
        #expect(!p.isStoppedForIdle)
        #expect(p.allowsHealthReattach)
        let r17 = p.shouldStop(at: 500 + 179, streamActive: true)
        #expect(!r17)
    }
}
