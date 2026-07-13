import CCNotifyCore
import Foundation

enum ProviderCapability: String, CaseIterable, Sendable {
    case needsAction
    case completion
    case failure
    case status
}

enum ProviderCapabilityLevel: String, Sendable {
    case rich = "Rich"
    case actionAndCompletion = "Action + completion"
    case completionOnly = "Completion only"
    case experimental = "Experimental"
}

struct ProviderDescriptor: Identifiable, Sendable {
    let id: AgentProvider
    let displayName: String
    let capabilities: Set<ProviderCapability>
    let capabilityLevel: ProviderCapabilityLevel
}

struct ProviderAdapterSnapshot: Identifiable, Sendable {
    let descriptor: ProviderDescriptor
    let isInstalled: Bool

    var id: AgentProvider { descriptor.id }
}

struct ProviderEventContext: Sendable {
    let tty: String?
    let terminal: String?
    let occurredAt: Date
    let source: AgentEventSource

    init(
        tty: String?,
        terminal: String? = nil,
        occurredAt: Date = Date(),
        source: AgentEventSource = .init(environment: .macOS)
    ) {
        self.tty = tty
        self.terminal = terminal
        self.occurredAt = occurredAt
        self.source = source
    }

    var target: AgentEventTarget {
        .init(
            terminal: terminal,
            tty: tty,
            routingConfidence: tty == nil ? .none : .session
        )
    }
}

protocol ProviderAdapter {
    var descriptor: ProviderDescriptor { get }
    func isInstalled() -> Bool
    func install(executablePath: String) throws
    func uninstall() throws
    func normalize(payload: Data, context: ProviderEventContext) -> AgentEvent?
}

enum ProviderRegistryError: LocalizedError {
    case unknownProvider(String)
    case operationsFailed([String])

    var errorDescription: String? {
        switch self {
        case let .unknownProvider(provider):
            "Unknown CLI provider: \(provider)."
        case let .operationsFailed(messages):
            messages.joined(separator: "\n")
        }
    }
}

struct ProviderRegistry {
    private let adapters: [any ProviderAdapter]

    init(adapters: [any ProviderAdapter]) {
        self.adapters = adapters
    }

    static func macOS() -> ProviderRegistry {
        ProviderRegistry(adapters: [
            ClaudeProviderAdapter(),
            OpenCodeProviderAdapter(),
            GeminiProviderAdapter(),
            CodexProviderAdapter()
        ])
    }

    var snapshots: [ProviderAdapterSnapshot] {
        adapters.map {
            ProviderAdapterSnapshot(descriptor: $0.descriptor, isInstalled: $0.isInstalled())
        }
    }

    func adapter(for provider: AgentProvider) -> (any ProviderAdapter)? {
        adapters.first { $0.descriptor.id == provider }
    }

    func install(_ provider: AgentProvider, executablePath: String) throws {
        guard let adapter = adapter(for: provider) else {
            throw ProviderRegistryError.unknownProvider(provider.rawValue)
        }
        try adapter.install(executablePath: executablePath)
    }

    func uninstall(_ provider: AgentProvider) throws {
        guard let adapter = adapter(for: provider) else {
            throw ProviderRegistryError.unknownProvider(provider.rawValue)
        }
        try adapter.uninstall()
    }

    func installAll(executablePath: String) throws {
        try performAll { try $0.install(executablePath: executablePath) }
    }

    func uninstallAll() throws {
        try performAll { try $0.uninstall() }
    }

    private func performAll(_ operation: (any ProviderAdapter) throws -> Void) throws {
        var failures: [String] = []
        for adapter in adapters {
            do {
                try operation(adapter)
            } catch {
                failures.append("\(adapter.descriptor.displayName): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty {
            throw ProviderRegistryError.operationsFailed(failures)
        }
    }
}
