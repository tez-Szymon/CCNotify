import CCNotifyCore
import Foundation

struct CodexProviderAdapter: ProviderAdapter {
    private let fileManager = FileManager.default

    let descriptor = ProviderDescriptor(
        id: .codex,
        displayName: AgentProvider.codex.displayName,
        capabilities: [.completion],
        capabilityLevel: .completionOnly
    )

    var settingsURL: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent("config.toml")
    }

    func isInstalled() -> Bool {
        CodexNotifySettings.isInstalled(in: try? Data(contentsOf: settingsURL))
    }

    func install(executablePath: String) throws {
        try fileManager.createDirectory(
            at: settingsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let existing = try? Data(contentsOf: settingsURL)
        if let existing, !fileManager.fileExists(atPath: backupURL.path) {
            try existing.write(to: backupURL, options: .atomic)
        }
        let updated = try CodexNotifySettings.installing(
            in: existing,
            executablePath: executablePath
        )
        try updated.write(to: settingsURL, options: .atomic)
    }

    func uninstall() throws {
        guard fileManager.fileExists(atPath: settingsURL.path) else { return }
        let updated = try CodexNotifySettings.uninstalling(
            from: try Data(contentsOf: settingsURL)
        )
        try updated.write(to: settingsURL, options: .atomic)
    }

    func normalize(payload: Data, context: ProviderEventContext) -> AgentEvent? {
        CodexEventNormalizer.normalize(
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
