import Foundation
import Cocoa

struct FrontmostAppInfo: Equatable {
    let bundleIdentifier: String?
    let localizedName: String
}

final class AppObserver {
    private var observer: NSObjectProtocol?
    private(set) var currentApp: FrontmostAppInfo
    var onAppChanged: ((FrontmostAppInfo) -> Void)?

    init() {
        let app = NSWorkspace.shared.frontmostApplication
        self.currentApp = FrontmostAppInfo(
            bundleIdentifier: app?.bundleIdentifier,
            localizedName: app?.localizedName ?? "桌面"
        )

        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let info = FrontmostAppInfo(
                bundleIdentifier: app?.bundleIdentifier,
                localizedName: app?.localizedName ?? "桌面"
            )
            self.currentApp = info
            self.onAppChanged?(info)
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
}
