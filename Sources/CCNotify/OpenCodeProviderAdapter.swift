import CCNotifyCore
import Foundation

enum OpenCodeProviderAdapterError: LocalizedError {
    case unmanagedPluginExists

    var errorDescription: String? {
        switch self {
        case .unmanagedPluginExists:
            "The OpenCode plugin path is already occupied by a file not managed by CCNotify."
        }
    }
}

struct OpenCodeProviderAdapter: ProviderAdapter {
    private let fileManager: FileManager
    private let environment: [String: String]

    let descriptor = ProviderDescriptor(
        id: .openCode,
        displayName: AgentProvider.openCode.displayName,
        capabilities: [.needsAction, .completion, .failure, .status],
        capabilityLevel: .rich
    )

    init(
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.fileManager = fileManager
        self.environment = environment
    }

    var pluginURL: URL {
        let configurationRoot: URL
        if let configured = environment["XDG_CONFIG_HOME"], configured.hasPrefix("/") {
            configurationRoot = URL(fileURLWithPath: configured, isDirectory: true)
        } else {
            configurationRoot = fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent(".config", isDirectory: true)
        }
        return configurationRoot
            .appendingPathComponent("opencode/plugins", isDirectory: true)
            .appendingPathComponent("ccnotify.js")
    }

    func isInstalled() -> Bool {
        OpenCodePlugin.isManaged(try? Data(contentsOf: pluginURL))
    }

    func install(executablePath: String) throws {
        let existing = try? Data(contentsOf: pluginURL)
        if existing != nil, !OpenCodePlugin.isManaged(existing) {
            throw OpenCodeProviderAdapterError.unmanagedPluginExists
        }

        try fileManager.createDirectory(
            at: pluginURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try OpenCodePlugin.contents(executablePath: executablePath)
            .write(to: pluginURL, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pluginURL.path)
    }

    func uninstall() throws {
        guard isInstalled() else { return }
        try fileManager.removeItem(at: pluginURL)
    }

    func normalize(payload: Data, context: ProviderEventContext) -> AgentEvent? {
        OpenCodeEventNormalizer.normalize(
            payload: payload,
            target: context.target,
            source: context.source,
            occurredAt: context.occurredAt
        )
    }
}
