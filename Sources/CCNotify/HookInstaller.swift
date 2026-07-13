import CCNotifyCore
import Foundation

struct ClaudeProviderAdapter: ProviderAdapter {
    private let fileManager = FileManager.default

    let descriptor = ProviderDescriptor(
        id: .claude,
        displayName: AgentProvider.claude.displayName,
        capabilities: [.needsAction, .completion, .failure, .status],
        capabilityLevel: .rich
    )

    var settingsURL: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    func isInstalled() -> Bool {
        HookSettings.isInstalled(in: try? Data(contentsOf: settingsURL))
    }

    func install(executablePath: String) throws {
        let directory = settingsURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = try? Data(contentsOf: settingsURL)

        if let existing, !fileManager.fileExists(atPath: backupURL.path) {
            try existing.write(to: backupURL, options: .atomic)
        }

        let updated = try HookSettings.installing(in: existing, executablePath: executablePath)
        try updated.write(to: settingsURL, options: .atomic)
    }

    func uninstall() throws {
        let existing = try? Data(contentsOf: settingsURL)
        let updated = try HookSettings.uninstalling(from: existing)
        try updated.write(to: settingsURL, options: .atomic)
    }

    func normalize(payload: Data, context: ProviderEventContext) -> AgentEvent? {
        ClaudeEventNormalizer.normalize(
            payload: payload,
            target: context.target,
            source: context.source,
            occurredAt: context.occurredAt
        )
    }

    private var backupURL: URL {
        settingsURL.appendingPathExtension("ccnotify-backup")
    }
}
