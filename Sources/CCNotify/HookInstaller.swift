import CCNotifyCore
import Foundation

struct HookInstaller {
    private let fileManager = FileManager.default

    var settingsURL: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    func isInstalled() -> Bool {
        HookSettings.isInstalled(in: try? Data(contentsOf: settingsURL))
    }

    func permissionActionsEnabled() -> Bool {
        HookSettings.permissionActionsEnabled(in: try? Data(contentsOf: settingsURL))
    }

    func install(executablePath: String, permissionActionsEnabled: Bool = false) throws {
        let directory = settingsURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = try? Data(contentsOf: settingsURL)

        if let existing, !fileManager.fileExists(atPath: backupURL.path) {
            try existing.write(to: backupURL, options: .atomic)
        }

        let updated = try HookSettings.installing(
            in: existing,
            executablePath: executablePath,
            permissionActionsEnabled: permissionActionsEnabled
        )
        try updated.write(to: settingsURL, options: .atomic)
    }

    func uninstall() throws {
        let existing = try? Data(contentsOf: settingsURL)
        let updated = try HookSettings.uninstalling(from: existing)
        try updated.write(to: settingsURL, options: .atomic)
    }

    private var backupURL: URL {
        settingsURL.appendingPathExtension("ccnotify-backup")
    }
}
