import Foundation
import ServiceManagement

/// Starting at login, as a real Open at Login item (System Settings > General > Login Items).
///
/// macOS lists these by the app's name and icon. A LaunchAgent plist was used before, but macOS
/// files those under the name on the signing certificate, so Login Items showed the developer's
/// own name instead of "Touchbar Claude".
///
/// install.sh --login leaves a marker file; the app registers itself the next time it starts and
/// removes the marker, so turning it off in System Settings sticks.
enum LoginItem {
    static var marker: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claudebar/login-item")
    }

    /// Called at launch.
    static func applyRequest() {
        guard FileManager.default.fileExists(atPath: marker.path) else { return }
        guard #available(macOS 13.0, *) else { return }
        do {
            try SMAppService.mainApp.register()
            try? FileManager.default.removeItem(at: marker)
            NSLog("TouchbarClaude: added to Open at Login")
        } catch {
            NSLog("TouchbarClaude: couldn't add to Open at Login: %@", error.localizedDescription)
        }
    }

    /// `TouchbarClaude --remove-login-item`, from install.sh --uninstall.
    static func remove() {
        guard #available(macOS 13.0, *) else { return }
        try? SMAppService.mainApp.unregister()
    }
}
