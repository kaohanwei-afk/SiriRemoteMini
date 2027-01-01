import Foundation

/// Supported Apple TV Siri Remote models: 1st-generation black glass (A1513 / A1962)
/// plus the aluminum clickpad-ring remotes, 2nd gen A2540 (Lightning), 3rd gen A2854 (USB-C)
/// and 4th gen (USB-C, Find My / Precision Finding; model reported as A3592).
public enum SiriRemoteModel: Equatable, Hashable, CustomStringConvertible {
    case a1513
    case a1962
    case a2540
    case a2854
    case gen4
    case unknown(Int)

    public static let appleBluetoothVendorID: Int = 0x004C
    public static let appleUSBVendorID: Int = 0x05AC
    public static let supportedVendorIDs: [Int] = [appleBluetoothVendorID, appleUSBVendorID]

    public static let a1513ProductID: Int = 0x0266
    public static let a1962ProductID: Int = 0x026D
    /// 2nd-gen aluminum Siri Remote (Lightning). Same AppleBluetoothRemote driver family as 0x0315;
    /// not yet verified on real hardware.
    public static let a2540ProductID: Int = 0x0314
    /// 3rd-gen aluminum Siri Remote (USB-C). Measured on Mac mini 2026-12-25: PID 789, buttons on
    /// Consumer Control 0x0C/0x01, touch on Digitizer 0x0D/0x01, AppleMultitouchDevice family 145.
    public static let a2854ProductID: Int = 0x0315
    /// 4th-gen Siri Remote (USB-C). Measured on Mac mini 2026-12-29: PID 790 (0x0316), firmware 0001.0057. Buttons on Consumer Control 0x0C/0x01 (report ID 0xFB, same 13
    /// usages in the same order as 3rd-gen A2854), touch on Digitizer 0x0D/0x01, AppleMultitouchDevice
    /// family 145, surface 2775x2775 (same as A2854).
    public static let gen4ProductID: Int = 0x0316
    public static let supportedProductIDs: [Int] = [a1513ProductID, a1962ProductID, a2540ProductID, a2854ProductID, gen4ProductID]

    public init(productID: Int) {
        switch productID {
        case Self.a1513ProductID:
            self = .a1513
        case Self.a1962ProductID:
            self = .a1962
        case Self.a2540ProductID:
            self = .a2540
        case Self.a2854ProductID:
            self = .a2854
        case Self.gen4ProductID:
            self = .gen4
        default:
            self = .unknown(productID)
        }
    }

    public static func isSupported(vendorID: Int, productID: Int) -> Bool {
        supportedVendorIDs.contains(vendorID) && supportedProductIDs.contains(productID)
    }

    public var productID: Int {
        switch self {
        case .a1513: return Self.a1513ProductID
        case .a1962: return Self.a1962ProductID
        case .a2540: return Self.a2540ProductID
        case .a2854: return Self.a2854ProductID
        case .gen4: return Self.gen4ProductID
        case .unknown(let pid): return pid
        }
    }

    public var description: String {
        switch self {
        case .a1513: return "Siri Remote A1513 (1st Gen, 0x0266)"
        case .a1962: return "Siri Remote A1962 (1st Gen, 0x026D)"
        case .a2540: return "Siri Remote A2540 (2nd Gen, 0x0314)"
        case .a2854: return "Siri Remote A2854 (3rd Gen, 0x0315)"
        case .gen4: return "Siri Remote 4th Gen (0x0316)"
        case .unknown(let pid): return String(format: "Siri Remote (0x%04X)", pid)
        }
    }

    /// Aluminum remotes (2nd/3rd/4th gen) have a dedicated Power button that is easy to hit by accident.
    /// On those models a Power tap never sleeps anything; only a long press sleeps the display.
    /// 1st-gen behavior is unchanged.
    public var requiresLongPressForPower: Bool {
        switch self {
        case .a2540, .a2854, .gen4: return true
        case .a1513, .a1962, .unknown: return false
        }
    }
}

/// Logical buttons on the 1st-generation Siri Remote (plus directional virtual buttons).
public enum RemoteButton: String, CaseIterable, Codable, Hashable {
    case select
    case menu
    case tvHome
    case siri
    case playPause
    case volumeUp
    case volumeDown
    case mute
    case power
    case up
    case down
    case left
    case right

    public var displayName: String {
        switch self {
        case .select: return "觸控板點按 (Select)"
        case .menu: return "MENU / 返回"
        case .tvHome: return "TV / Home"
        case .siri: return "Siri / 麥克風"
        case .playPause: return "播放 / 暫停"
        case .volumeUp: return "音量 +"
        case .volumeDown: return "音量 −"
        case .mute: return "靜音"
        case .power: return "電源"
        case .up: return "方向上"
        case .down: return "方向下"
        case .left: return "方向左"
        case .right: return "方向右"
        }
    }
}

public enum ButtonEventKind: String, Equatable, Hashable {
    case down
    case up
    case shortPress
    case longPress
}

public struct ButtonEvent: Equatable, Hashable {
    public let button: RemoteButton
    public let kind: ButtonEventKind
    public let timestamp: TimeInterval

    public init(button: RemoteButton, kind: ButtonEventKind, timestamp: TimeInterval) {
        self.button = button
        self.kind = kind
        self.timestamp = timestamp
    }
}

/// Decodes raw HID UsagePage / Usage / Value tuples from 1st-gen Siri Remote into logical buttons.
public enum SiriRemoteHIDDecoder {
    public struct DecodedButton: Equatable {
        public let button: RemoteButton
        public let isPressed: Bool

        public init(button: RemoteButton, isPressed: Bool) {
            self.button = button
            self.isPressed = isPressed
        }
    }

    public static func decode(usagePage: UInt32, usage: UInt32, value: Int) -> DecodedButton? {
        let pressed = value > 0

        switch usagePage {
        case 0x0C: // Consumer Page
            switch usage {
            case 0x0040: return DecodedButton(button: .menu, isPressed: pressed)
            case 0x0041: return DecodedButton(button: .select, isPressed: pressed)
            case 0x0042: return DecodedButton(button: .up, isPressed: pressed)
            case 0x0043: return DecodedButton(button: .down, isPressed: pressed)
            case 0x0044: return DecodedButton(button: .left, isPressed: pressed)
            case 0x0045: return DecodedButton(button: .right, isPressed: pressed)
            case 0x00B0, 0x00B1, 0x00CD:
                return DecodedButton(button: .playPause, isPressed: pressed)
            case 0x00E9: return DecodedButton(button: .volumeUp, isPressed: pressed)
            case 0x00EA: return DecodedButton(button: .volumeDown, isPressed: pressed)
            case 0x00E2: return DecodedButton(button: .mute, isPressed: pressed)
            case 0x00CF, 0x0221:
                // 1st-gen Siri mic button arrives as Voice Command (0x00CF) or AC Search (0x0221)
                return DecodedButton(button: .siri, isPressed: pressed)
            case 0x0223, 0x0224:
                return DecodedButton(button: .tvHome, isPressed: pressed)
            case 0x0030:
                return DecodedButton(button: .power, isPressed: pressed)
            case 0x0080:
                // Touch-surface click. Live A1962 (0x026D) Consumer Control report 0xFA on
                // macOS 27 exposes the 8 buttons as 0C/60, 0C/E9, 0C/EA, 0C/CD, 0C/04,
                // 01/86, 0C/30, 0C/80; 0C/80 = Consumer "Selection" is the click.
                return DecodedButton(button: .select, isPressed: pressed)
            case 0x0060:
                return DecodedButton(button: .tvHome, isPressed: pressed)
            case 0x0004:
                return DecodedButton(button: .siri, isPressed: pressed)
            default:
                return nil
            }

        case 0x01: // Generic Desktop Page
            // 1st-gen Siri Remote reports MENU as System App Menu (0x86)
            if usage == 0x0086 {
                return DecodedButton(button: .menu, isPressed: pressed)
            }
            return nil

        case 0x09: // Button Page
            if usage == 0x0001 {
                return DecodedButton(button: .select, isPressed: pressed)
            }
            return nil

        default:
            return nil
        }
    }
}

/// Tracks button press durations to distinguish short press, long press, and raw down/up edges.
public final class ButtonPressTracker {
    private struct ActivePress {
        let startTime: TimeInterval
        var longPressFired: Bool
    }

    public var longPressThreshold: TimeInterval
    private var active: [RemoteButton: ActivePress] = [:]

    public init(longPressThreshold: TimeInterval = 0.45) {
        self.longPressThreshold = longPressThreshold
    }

    public func handle(button: RemoteButton, isPressed: Bool, at timestamp: TimeInterval) -> [ButtonEvent] {
        var events: [ButtonEvent] = []

        if isPressed {
            if active[button] == nil {
                active[button] = ActivePress(startTime: timestamp, longPressFired: false)
                events.append(ButtonEvent(button: button, kind: .down, timestamp: timestamp))
            }
        } else {
            guard let press = active.removeValue(forKey: button) else {
                return events
            }
            events.append(ButtonEvent(button: button, kind: .up, timestamp: timestamp))
            if !press.longPressFired {
                if (timestamp - press.startTime) >= longPressThreshold {
                    events.append(ButtonEvent(button: button, kind: .longPress, timestamp: timestamp))
                } else {
                    events.append(ButtonEvent(button: button, kind: .shortPress, timestamp: timestamp))
                }
            }
        }

        return events
    }

    /// Call periodically (e.g., on a timer) to fire long-press events while the button is still held.
    public func pollLongPresses(at timestamp: TimeInterval) -> [ButtonEvent] {
        var events: [ButtonEvent] = []
        for (button, var press) in active {
            if !press.longPressFired && (timestamp - press.startTime) >= longPressThreshold {
                press.longPressFired = true
                active[button] = press
                events.append(ButtonEvent(button: button, kind: .longPress, timestamp: timestamp))
            }
        }
        return events
    }

    public func reset() {
        active.removeAll()
    }
}
