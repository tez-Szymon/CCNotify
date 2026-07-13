import CCNotifyCore
import Foundation

struct GeminiProviderAdapter: ProviderAdapter {
    private let fileManager = FileManager.default

    let descriptor = ProviderDescriptor(
        id: .gemini,
        displayName: AgentProvider.gemini.displayName,
        capabilities: [.needsAction, .completion, .status],
        capabilityLevel: .actionAndCompletion
    )

    var settingsURL: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    func isInstalled() -> Bool {
        GeminiHookSettings.isInstalled(in: try? Data(contentsOf: settingsURL))
    }

    func install(executablePath: String) throws {
        let directory = settingsURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let existing = try? Data(contentsOf: settingsURL)
        if let existing, !fileManager.fileExists(atPath: backupURL.path) {
            try existing.write(to: backupURL, options: .atomic)
        }
        let updated = try GeminiHookSettings.installing(
            in: existing,
            executablePath: executablePath
        )
        try updated.write(to: settingsURL, options: .atomic)
    }

    func uninstall() throws {
        let updated = try GeminiHookSettings.uninstalling(
            from: try? Data(contentsOf: settingsURL)
        )
        try updated.write(to: settingsURL, options: .atomic)
    }

    func normalize(payload: Data, context: ProviderEventContext) -> AgentEvent? {
        GeminiEventNormalizer.normalize(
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
