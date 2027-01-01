import Foundation

public enum KeyModifier: String, Codable, CaseIterable, Equatable {
    case command
    case shift
    case option
    case control
}

public enum MediaKeyKind: String, Codable, CaseIterable, Equatable {
    case playPause
    case next
    case previous
    case volumeUp
    case volumeDown
    case mute
}

public enum MouseButtonKind: String, Codable, CaseIterable, Equatable {
    case left
    case right
    case doubleLeft
}

public enum RemoteAction: Codable, Equatable {
    case keyCombo(keyCode: UInt16, modifiers: [KeyModifier], label: String?)
    case mediaKey(MediaKeyKind)
    case mouseClick(MouseButtonKind)
    case scroll(dx: Double, dy: Double)
    case toggleMode
    case triggerSiriOrDictation
    case sleepDisplay
    case missionControl
    case appSwitcher
    case none

    private enum CodingKeys: String, CodingKey {
        case type, keyCode, modifiers, label, mediaKey, mouseButton, dx, dy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "keyCombo":
            let keyCode = try c.decode(UInt16.self, forKey: .keyCode)
            let modifiers = try c.decodeIfPresent([KeyModifier].self, forKey: .modifiers) ?? []
            let label = try c.decodeIfPresent(String.self, forKey: .label)
            self = .keyCombo(keyCode: keyCode, modifiers: modifiers, label: label)
        case "mediaKey":
            let mk = try c.decode(MediaKeyKind.self, forKey: .mediaKey)
            self = .mediaKey(mk)
        case "mouseClick":
            let mb = try c.decode(MouseButtonKind.self, forKey: .mouseButton)
            self = .mouseClick(mb)
        case "scroll":
            let dx = try c.decodeIfPresent(Double.self, forKey: .dx) ?? 0
            let dy = try c.decodeIfPresent(Double.self, forKey: .dy) ?? 0
            self = .scroll(dx: dx, dy: dy)
        case "toggleMode":
            self = .toggleMode
        case "triggerSiriOrDictation":
            self = .triggerSiriOrDictation
        case "sleepDisplay":
            self = .sleepDisplay
        case "missionControl":
            self = .missionControl
        case "appSwitcher":
            self = .appSwitcher
        default:
            self = .none
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .keyCombo(let keyCode, let modifiers, let label):
            try c.encode("keyCombo", forKey: .type)
            try c.encode(keyCode, forKey: .keyCode)
            if !modifiers.isEmpty { try c.encode(modifiers, forKey: .modifiers) }
            if let label { try c.encode(label, forKey: .label) }
        case .mediaKey(let mk):
            try c.encode("mediaKey", forKey: .type)
            try c.encode(mk, forKey: .mediaKey)
        case .mouseClick(let mb):
            try c.encode("mouseClick", forKey: .type)
            try c.encode(mb, forKey: .mouseButton)
        case .scroll(let dx, let dy):
            try c.encode("scroll", forKey: .type)
            try c.encode(dx, forKey: .dx)
            try c.encode(dy, forKey: .dy)
        case .toggleMode:
            try c.encode("toggleMode", forKey: .type)
        case .triggerSiriOrDictation:
            try c.encode("triggerSiriOrDictation", forKey: .type)
        case .sleepDisplay:
            try c.encode("sleepDisplay", forKey: .type)
        case .missionControl:
            try c.encode("missionControl", forKey: .type)
        case .appSwitcher:
            try c.encode("appSwitcher", forKey: .type)
        case .none:
            try c.encode("none", forKey: .type)
        }
    }
}

public struct AppProfile: Codable, Equatable {
    public var id: String
    public var name: String
    public var bundleIdentifiers: [String]
    public var preferredMode: ControlMode?
    public var bindings: [String: RemoteAction]
    public var longPressBindings: [String: RemoteAction]

    public init(
        id: String,
        name: String,
        bundleIdentifiers: [String],
        preferredMode: ControlMode? = nil,
        bindings: [String: RemoteAction] = [:],
        longPressBindings: [String: RemoteAction] = [:]
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifiers = bundleIdentifiers
        self.preferredMode = preferredMode
        self.bindings = bindings
        self.longPressBindings = longPressBindings
    }
}

public struct SiriRemoteConfig: Codable, Equatable {
    public var version: Int
    public var defaultMode: ControlMode
    public var longPressThreshold: TimeInterval
    public var seizeDevice: Bool
    public var gestureSettings: GestureSettings
    public var globalProfile: AppProfile
    public var appProfiles: [AppProfile]

    public init(
        version: Int = 1,
        defaultMode: ControlMode = .remote,
        longPressThreshold: TimeInterval = 0.45,
        seizeDevice: Bool = true,
        gestureSettings: GestureSettings = GestureSettings(),
        globalProfile: AppProfile,
        appProfiles: [AppProfile]
    ) {
        self.version = version
        self.defaultMode = defaultMode
        self.longPressThreshold = longPressThreshold
        self.seizeDevice = seizeDevice
        self.gestureSettings = gestureSettings
        self.globalProfile = globalProfile
        self.appProfiles = appProfiles
    }

    public static func defaultConfig() -> SiriRemoteConfig {
        let global = AppProfile(
            id: "global",
            name: "系統預設 (Global)",
            bundleIdentifiers: [],
            preferredMode: nil,
            bindings: [
                RemoteButton.up.rawValue: .keyCombo(keyCode: 126, modifiers: [], label: "Up Arrow"),
                RemoteButton.down.rawValue: .keyCombo(keyCode: 125, modifiers: [], label: "Down Arrow"),
                RemoteButton.left.rawValue: .keyCombo(keyCode: 123, modifiers: [], label: "Left Arrow"),
                RemoteButton.right.rawValue: .keyCombo(keyCode: 124, modifiers: [], label: "Right Arrow"),
                RemoteButton.select.rawValue: .keyCombo(keyCode: 36, modifiers: [], label: "Return"),
                RemoteButton.menu.rawValue: .keyCombo(keyCode: 53, modifiers: [], label: "Escape"),
                RemoteButton.tvHome.rawValue: .missionControl,
                RemoteButton.playPause.rawValue: .mediaKey(.playPause),
                RemoteButton.volumeUp.rawValue: .mediaKey(.volumeUp),
                RemoteButton.volumeDown.rawValue: .mediaKey(.volumeDown),
                RemoteButton.mute.rawValue: .mediaKey(.mute),
                RemoteButton.siri.rawValue: .triggerSiriOrDictation,
                RemoteButton.power.rawValue: .sleepDisplay
            ],
            longPressBindings: [
                RemoteButton.menu.rawValue: .toggleMode,
                RemoteButton.tvHome.rawValue: .appSwitcher,
                RemoteButton.playPause.rawValue: .sleepDisplay,
                RemoteButton.volumeDown.rawValue: .mediaKey(.mute),
                RemoteButton.select.rawValue: .mouseClick(.right)
            ]
        )

        let infuse = AppProfile(
            id: "infuse",
            name: "Infuse 影音播放",
            bundleIdentifiers: ["com.firecore.infuse", "com.firecore.infuse.pro"],
            preferredMode: .remote,
            bindings: [
                RemoteButton.playPause.rawValue: .keyCombo(keyCode: 49, modifiers: [], label: "Space"),
                RemoteButton.select.rawValue: .keyCombo(keyCode: 36, modifiers: [], label: "Return"),
                RemoteButton.menu.rawValue: .keyCombo(keyCode: 53, modifiers: [], label: "Escape"),
                RemoteButton.left.rawValue: .keyCombo(keyCode: 123, modifiers: [], label: "Seek Back"),
                RemoteButton.right.rawValue: .keyCombo(keyCode: 124, modifiers: [], label: "Seek Forward"),
                RemoteButton.up.rawValue: .keyCombo(keyCode: 126, modifiers: [], label: "Up"),
                RemoteButton.down.rawValue: .keyCombo(keyCode: 125, modifiers: [], label: "Down")
            ],
            longPressBindings: [
                RemoteButton.menu.rawValue: .toggleMode,
                RemoteButton.select.rawValue: .keyCombo(keyCode: 3, modifiers: [.command, .control], label: "Fullscreen")
            ]
        )

        let browsers = AppProfile(
            id: "browsers",
            name: "瀏覽器 (Safari / Chrome)",
            bundleIdentifiers: [
                "com.apple.Safari",
                "com.google.Chrome",
                "company.thebrowser.Browser"
            ],
            preferredMode: .trackpad,
            bindings: [
                RemoteButton.menu.rawValue: .keyCombo(keyCode: 33, modifiers: [.command], label: "Back (Cmd+[)"),
                RemoteButton.select.rawValue: .mouseClick(.left),
                RemoteButton.tvHome.rawValue: .missionControl,
                RemoteButton.playPause.rawValue: .mediaKey(.playPause)
            ],
            longPressBindings: [
                RemoteButton.menu.rawValue: .toggleMode,
                RemoteButton.tvHome.rawValue: .keyCombo(keyCode: 30, modifiers: [.command, .shift], label: "Next Tab (Cmd+Shift+])")
            ]
        )

        let mediaPlayers = AppProfile(
            id: "media-players",
            name: "影音播放器 (TV / IINA / VLC / QuickTime)",
            bundleIdentifiers: [
                "com.apple.TV",
                "com.colliderli.iina",
                "org.videolan.vlc",
                "com.apple.QuickTimePlayerX"
            ],
            preferredMode: .remote,
            bindings: [
                RemoteButton.playPause.rawValue: .keyCombo(keyCode: 49, modifiers: [], label: "Space"),
                RemoteButton.select.rawValue: .keyCombo(keyCode: 36, modifiers: [], label: "Return"),
                RemoteButton.menu.rawValue: .keyCombo(keyCode: 53, modifiers: [], label: "Escape"),
                RemoteButton.left.rawValue: .keyCombo(keyCode: 123, modifiers: [], label: "Seek Back"),
                RemoteButton.right.rawValue: .keyCombo(keyCode: 124, modifiers: [], label: "Seek Forward")
            ],
            longPressBindings: [
                RemoteButton.menu.rawValue: .toggleMode,
                RemoteButton.select.rawValue: .keyCombo(keyCode: 3, modifiers: [], label: "Fullscreen (F)")
            ]
        )

        return SiriRemoteConfig(
            version: 1,
            defaultMode: .remote,
            longPressThreshold: 0.45,
            seizeDevice: true,
            gestureSettings: GestureSettings(),
            globalProfile: global,
            appProfiles: [infuse, browsers, mediaPlayers]
        )
    }
}

public struct ProfileResolver {
    public let config: SiriRemoteConfig

    public init(config: SiriRemoteConfig) {
        self.config = config
    }

    public func matchedProfile(for bundleIdentifier: String?) -> AppProfile {
        guard let bundleID = bundleIdentifier, !bundleID.isEmpty else {
            return config.globalProfile
        }
        if let match = config.appProfiles.first(where: { $0.bundleIdentifiers.contains(bundleID) }) {
            return match
        }
        return config.globalProfile
    }

    /// Unified behavior (2026-12-25): one always-on trackpad + physical buttons experience.
    /// - Touch-surface click (select) is always a left mouse click.
    /// - Direction ring (up/down/left/right) always sends the arrow keys.
    /// - Back / Menu always sends Escape.
    /// - Mode switching no longer exists, so any "toggleMode" action in config.json is ignored.
    /// - Every other button keeps the per-app / global bindings from config.json.
    /// `mode` is accepted for source compatibility and ignored.
    public func resolveAction(
        for button: RemoteButton,
        isLongPress: Bool,
        bundleIdentifier: String?,
        mode: ControlMode = .trackpad
    ) -> RemoteAction {
        let appProfile = matchedProfile(for: bundleIdentifier)
        let key = button.rawValue

        if isLongPress {
            var action: RemoteAction = .none
            if let a = appProfile.longPressBindings[key] {
                action = a
            } else if let a = config.globalProfile.longPressBindings[key] {
                action = a
            }
            return action == .toggleMode ? .none : action
        }

        switch button {
        case .select:
            return .mouseClick(.left)
        case .up:
            return .keyCombo(keyCode: 126, modifiers: [], label: "Up Arrow")
        case .down:
            return .keyCombo(keyCode: 125, modifiers: [], label: "Down Arrow")
        case .left:
            return .keyCombo(keyCode: 123, modifiers: [], label: "Left Arrow")
        case .right:
            return .keyCombo(keyCode: 124, modifiers: [], label: "Right Arrow")
        case .menu:
            return .keyCombo(keyCode: 53, modifiers: [], label: "Escape")
        default:
            break
        }

        if let action = appProfile.bindings[key] {
            return action == .toggleMode ? .none : action
        }
        if let action = config.globalProfile.bindings[key] {
            return action == .toggleMode ? .none : action
        }
        return .none
    }
}

public final class ConfigStore {
    public let configURL: URL

    public init(configURL: URL? = nil) {
        if let configURL {
            self.configURL = configURL
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.configURL = home
                .appendingPathComponent(".config", isDirectory: true)
                .appendingPathComponent("siri-remote-mini", isDirectory: true)
                .appendingPathComponent("config.json", isDirectory: false)
        }
    }

    public func loadOrCreate() -> SiriRemoteConfig {
        let fm = FileManager.default
        if fm.fileExists(atPath: configURL.path),
           let data = try? Data(contentsOf: configURL),
           let decoded = try? JSONDecoder().decode(SiriRemoteConfig.self, from: data) {
            return decoded
        }

        let fallback = SiriRemoteConfig.defaultConfig()
        try? save(fallback)
        return fallback
    }

    public func save(_ config: SiriRemoteConfig) throws {
        let fm = FileManager.default
        let dir = configURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: configURL, options: .atomic)
    }
}
