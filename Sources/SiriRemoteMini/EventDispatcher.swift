import Foundation
import Cocoa
import CoreGraphics
import RemoteCore

final class EventDispatcher {
    private var isLeftMouseDown: Bool = false

    func perform(_ action: RemoteAction) {
        switch action {
        case .keyCombo(let keyCode, let modifiers, _):
            postKeyCombo(keyCode: keyCode, modifiers: modifiers)
        case .mediaKey(let kind):
            postMediaKey(kind)
        case .mouseClick(let button):
            postMouseClick(button)
        case .scroll(let dx, let dy):
            postScroll(dx: dx, dy: dy)
        case .triggerSiriOrDictation:
            triggerSiri()
        case .sleepDisplay:
            sleepDisplay()
        case .missionControl:
            openMissionControl()
        case .appSwitcher:
            postKeyCombo(keyCode: 48, modifiers: [.command])
        case .toggleMode, .none:
            break
        }
    }

    func moveCursor(dx: Double, dy: Double) {
        guard let currentLoc = CGEvent(source: nil)?.location else { return }
        let target = clampToScreens(CGPoint(x: currentLoc.x + dx, y: currentLoc.y + dy))
        let eventType: CGEventType = isLeftMouseDown ? .leftMouseDragged : .mouseMoved
        let button: CGMouseButton = .left
        // Move the cursor itself first. Posting .mouseMoved alone is dropped when the
        // app is not Accessibility-trusted; CGWarpMouseCursorPosition still moves it
        // (verified on Mac mini: warp +1px changed CGEvent location with AXIsProcessTrusted=false).
        CGWarpMouseCursorPosition(target)
        CGAssociateMouseAndMouseCursorPosition(1)
        if let ev = CGEvent(mouseEventSource: nil, mouseType: eventType, mouseCursorPosition: target, mouseButton: button) {
            ev.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded()))
            ev.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
            ev.post(tap: .cghidEventTap)
        }
    }

    func setLeftMouseHeld(_ held: Bool) {
        guard held != isLeftMouseDown else { return }
        isLeftMouseDown = held
        guard let loc = CGEvent(source: nil)?.location else { return }
        let type: CGEventType = held ? .leftMouseDown : .leftMouseUp
        if let ev = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: loc, mouseButton: .left) {
            ev.post(tap: .cghidEventTap)
        }
    }

    func postScroll(dx: Double, dy: Double) {
        let wheel1 = Int32(dy.rounded())
        let wheel2 = Int32(dx.rounded())
        guard wheel1 != 0 || wheel2 != 0 else { return }
        if let ev = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: wheel1, wheel2: wheel2, wheel3: 0) {
            ev.post(tap: .cghidEventTap)
        }
    }

    private func postMouseClick(_ button: MouseButtonKind) {
        guard let loc = CGEvent(source: nil)?.location else { return }
        switch button {
        case .left:
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: loc, mouseButton: .left)?.post(tap: .cghidEventTap)
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: loc, mouseButton: .left)?.post(tap: .cghidEventTap)
        case .right:
            CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: loc, mouseButton: .right)?.post(tap: .cghidEventTap)
            CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp, mouseCursorPosition: loc, mouseButton: .right)?.post(tap: .cghidEventTap)
        case .doubleLeft:
            for clickState in [Int64(1), Int64(2)] {
                if let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: loc, mouseButton: .left) {
                    down.setIntegerValueField(.mouseEventClickState, value: clickState)
                    down.post(tap: .cghidEventTap)
                }
                if let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: loc, mouseButton: .left) {
                    up.setIntegerValueField(.mouseEventClickState, value: clickState)
                    up.post(tap: .cghidEventTap)
                }
            }
        }
    }

    private func postKeyCombo(keyCode: UInt16, modifiers: [KeyModifier]) {
        var flags: CGEventFlags = []
        for mod in modifiers {
            switch mod {
            case .command: flags.insert(.maskCommand)
            case .shift: flags.insert(.maskShift)
            case .option: flags.insert(.maskAlternate)
            case .control: flags.insert(.maskControl)
            }
        }
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(keyCode), keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func postMediaKey(_ kind: MediaKeyKind) {
        let keyCode: Int
        switch kind {
        case .volumeUp: keyCode = 0    // NX_KEYTYPE_SOUND_UP
        case .volumeDown: keyCode = 1  // NX_KEYTYPE_SOUND_DOWN
        case .mute: keyCode = 7        // NX_KEYTYPE_MUTE
        case .playPause: keyCode = 16  // NX_KEYTYPE_PLAY
        case .next: keyCode = 17       // NX_KEYTYPE_NEXT
        case .previous: keyCode = 18   // NX_KEYTYPE_PREVIOUS
        }

        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = (keyCode << 16) | (down ? 0xa00 : 0xb00)
            if let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) {
                ev.cgEvent?.post(tap: .cghidEventTap)
            }
        }

        send(down: true)
        send(down: false)
    }

    private func triggerSiri() {
        let siriURL = URL(fileURLWithPath: "/System/Applications/Siri.app")
        if FileManager.default.fileExists(atPath: siriURL.path) {
            NSWorkspace.shared.openApplication(at: siriURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func openMissionControl() {
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            postKeyCombo(keyCode: 126, modifiers: [.control])
        }
    }

    private func sleepDisplay() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["displaysleepnow"]
        try? proc.run()
    }

    private func clampToScreens(_ pt: CGPoint) -> CGPoint {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return pt }
        var unionRect = CGRect.null
        for s in screens {
            unionRect = unionRect.union(s.frame)
        }
        let x = min(max(pt.x, unionRect.minX), unionRect.maxX - 1)
        let y = min(max(pt.y, unionRect.minY), unionRect.maxY - 1)
        return CGPoint(x: x, y: y)
    }
}
