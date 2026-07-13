import Foundation

/// Stable provider identifier. This is intentionally not an enum so adding a
/// provider does not require changing the transport contract on every platform.
public struct AgentProvider: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let claude = AgentProvider(rawValue: "claude")
    public static let openCode = AgentProvider(rawValue: "opencode")
    public static let gemini = AgentProvider(rawValue: "gemini")
    public static let codex = AgentProvider(rawValue: "codex")

    public var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .openCode: "OpenCode"
        case .gemini: "Gemini CLI"
        case .codex: "Codex"
        default: rawValue
        }
    }
}

public enum AgentEventType: String, Codable, CaseIterable, Sendable {
    case needsAction = "needs_action"
    case completed
    case failed
    case status
}

public enum AgentEventSeverity: String, Codable, Sendable {
    case informational
    case attention
    case error
}

public enum AgentEnvironment: String, Codable, Sendable {
    case macOS = "macos"
    case windows
    case wsl
}

public struct AgentEventSource: Codable, Equatable, Sendable {
    public let environment: AgentEnvironment
    public let distribution: String?

    public init(environment: AgentEnvironment, distribution: String? = nil) {
        self.environment = environment
        self.distribution = distribution
    }
}

public enum RoutingConfidence: String, Codable, Sendable {
    case none
    case application
    case window
    case session
}

public struct AgentEventTarget: Codable, Equatable, Sendable {
    public let terminal: String?
    public let tty: String?
    public let windowToken: String?
    public let routingConfidence: RoutingConfidence

    public init(
        terminal: String? = nil,
        tty: String? = nil,
        windowToken: String? = nil,
        routingConfidence: RoutingConfidence = .none
    ) {
        self.terminal = terminal
        self.tty = tty
        self.windowToken = windowToken
        self.routingConfidence = routingConfidence
    }
}

/// Version 1 of the operating-system-neutral event sent by provider adapters.
public struct AgentEvent: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let eventID: UUID
    public let provider: AgentProvider
    public let eventType: AgentEventType
    public let severity: AgentEventSeverity
    public let sessionID: String
    public let projectPath: String
    public let projectName: String
    public let occurredAt: Date
    public let source: AgentEventSource
    public let target: AgentEventTarget
    public let message: String

    public init(
        schemaVersion: Int = AgentEvent.currentSchemaVersion,
        eventID: UUID = UUID(),
        provider: AgentProvider,
        eventType: AgentEventType,
        severity: AgentEventSeverity? = nil,
        sessionID: String,
        projectPath: String,
        projectName: String? = nil,
        occurredAt: Date = Date(),
        source: AgentEventSource = .init(environment: .macOS),
        target: AgentEventTarget = .init(),
        message: String
    ) {
        self.schemaVersion = schemaVersion
        self.eventID = eventID
        self.provider = provider
        self.eventType = eventType
        self.severity = severity ?? eventType.defaultSeverity
        self.sessionID = String(sessionID.prefix(200))
        self.projectPath = String(projectPath.prefix(4_096))
        self.projectName = String((projectName ?? Self.projectName(from: projectPath)).prefix(100))
        self.occurredAt = occurredAt
        self.source = source
        self.target = target
        self.message = String(message.prefix(240))
    }

    public var title: String {
        switch eventType {
        case .needsAction: "\(provider.displayName) needs attention"
        case .completed: "\(provider.displayName) is ready"
        case .failed: "\(provider.displayName) failed"
        case .status: "\(provider.displayName) update"
        }
    }

    public var deduplicationKey: String {
        "\(provider.rawValue):\(sessionID):\(eventType.rawValue)"
    }

    public var propertyList: [String: Any] {
        [
            "schemaVersion": schemaVersion,
            "eventID": eventID.uuidString,
            "provider": provider.rawValue,
            "eventType": eventType.rawValue,
            "severity": severity.rawValue,
            "sessionID": sessionID,
            "projectPath": projectPath,
            "projectName": projectName,
            "occurredAt": occurredAt.timeIntervalSince1970,
            "sourceEnvironment": source.environment.rawValue,
            "sourceDistribution": source.distribution ?? "",
            "targetTerminal": target.terminal ?? "",
            "targetTTY": target.tty ?? "",
            "targetWindowToken": target.windowToken ?? "",
            "routingConfidence": target.routingConfidence.rawValue,
            "message": message
        ]
    }

    public init?(propertyList: [String: Any]) {
        if propertyList["schemaVersion"] == nil {
            self.init(legacyPropertyList: propertyList)
            return
        }

        guard
            let schemaVersion = propertyList["schemaVersion"] as? Int,
            schemaVersion == Self.currentSchemaVersion,
            let eventIDString = propertyList["eventID"] as? String,
            let eventID = UUID(uuidString: eventIDString),
            let providerValue = propertyList["provider"] as? String,
            let eventTypeValue = propertyList["eventType"] as? String,
            let eventType = AgentEventType(rawValue: eventTypeValue),
            let severityValue = propertyList["severity"] as? String,
            let severity = AgentEventSeverity(rawValue: severityValue),
            let sessionID = propertyList["sessionID"] as? String,
            let projectPath = propertyList["projectPath"] as? String,
            let projectName = propertyList["projectName"] as? String,
            let occurredAt = propertyList["occurredAt"] as? TimeInterval,
            let environmentValue = propertyList["sourceEnvironment"] as? String,
            let environment = AgentEnvironment(rawValue: environmentValue),
            let confidenceValue = propertyList["routingConfidence"] as? String,
            let confidence = RoutingConfidence(rawValue: confidenceValue),
            let message = propertyList["message"] as? String
        else {
            return nil
        }

        let distribution = Self.nonEmpty(propertyList["sourceDistribution"] as? String)
        let terminal = Self.nonEmpty(propertyList["targetTerminal"] as? String)
        let tty = Self.nonEmpty(propertyList["targetTTY"] as? String)
        let windowToken = Self.nonEmpty(propertyList["targetWindowToken"] as? String)
        self.init(
            schemaVersion: schemaVersion,
            eventID: eventID,
            provider: AgentProvider(rawValue: providerValue),
            eventType: eventType,
            severity: severity,
            sessionID: sessionID,
            projectPath: projectPath,
            projectName: projectName,
            occurredAt: Date(timeIntervalSince1970: occurredAt),
            source: .init(environment: environment, distribution: distribution),
            target: .init(
                terminal: terminal,
                tty: tty,
                windowToken: windowToken,
                routingConfidence: confidence
            ),
            message: message
        )
    }

    private static func projectName(from path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }

    private static func nonEmpty(_ value: String?) -> String? {
        value?.isEmpty == false ? value : nil
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case eventID = "eventId"
        case provider
        case eventType
        case severity
        case sessionID = "sessionId"
        case projectPath
        case projectName
        case occurredAt
        case source
        case target
        case message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported AgentEvent schema version \(schemaVersion)."
            )
        }
        guard let date = Self.date(from: try container.decode(String.self, forKey: .occurredAt)) else {
            throw DecodingError.dataCorruptedError(
                forKey: .occurredAt,
                in: container,
                debugDescription: "occurredAt must be an ISO 8601 timestamp."
            )
        }
        self.init(
            schemaVersion: schemaVersion,
            eventID: try container.decode(UUID.self, forKey: .eventID),
            provider: try container.decode(AgentProvider.self, forKey: .provider),
            eventType: try container.decode(AgentEventType.self, forKey: .eventType),
            severity: try container.decode(AgentEventSeverity.self, forKey: .severity),
            sessionID: try container.decode(String.self, forKey: .sessionID),
            projectPath: try container.decode(String.self, forKey: .projectPath),
            projectName: try container.decode(String.self, forKey: .projectName),
            occurredAt: date,
            source: try container.decode(AgentEventSource.self, forKey: .source),
            target: try container.decode(AgentEventTarget.self, forKey: .target),
            message: try container.decode(String.self, forKey: .message)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(eventID, forKey: .eventID)
        try container.encode(provider, forKey: .provider)
        try container.encode(eventType, forKey: .eventType)
        try container.encode(severity, forKey: .severity)
        try container.encode(sessionID, forKey: .sessionID)
        try container.encode(projectPath, forKey: .projectPath)
        try container.encode(projectName, forKey: .projectName)
        try container.encode(Self.timestamp(from: occurredAt), forKey: .occurredAt)
        try container.encode(source, forKey: .source)
        try container.encode(target, forKey: .target)
        try container.encode(message, forKey: .message)
    }

    private static func timestamp(from date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private static func date(from value: String) -> Date? {
        ISO8601DateFormatter().date(from: value)
    }
}

public extension AgentEventType {
    var defaultSeverity: AgentEventSeverity {
        switch self {
        case .needsAction: .attention
        case .completed, .status: .informational
        case .failed: .error
        }
    }
}

// Compatibility layer for the existing Claude-only macOS app. Provider
// normalizers replace this initializer in the next implementation step.
public extension AgentEvent {
    init(
        id: UUID = UUID(),
        sessionID: String,
        workingDirectory: String,
        notificationType: String,
        message: String,
        tty: String?,
        receivedAt: Date = Date()
    ) {
        let type: AgentEventType = notificationType == "permission_prompt" ? .needsAction : .completed
        self.init(
            eventID: id,
            provider: .claude,
            eventType: type,
            sessionID: sessionID,
            projectPath: workingDirectory,
            occurredAt: receivedAt,
            target: .init(tty: tty, routingConfidence: tty == nil ? .none : .session),
            message: message
        )
    }

    init?(hookPayload: Data, tty: String?) {
        guard
            let object = try? JSONSerialization.jsonObject(with: hookPayload),
            let payload = object as? [String: Any],
            let sessionID = payload["session_id"] as? String,
            let workingDirectory = payload["cwd"] as? String
        else {
            return nil
        }

        let notificationType = payload["notification_type"] as? String ?? "unknown"
        let fallbackMessage = notificationType == "permission_prompt"
            ? "Claude Code needs your permission to continue."
            : "Claude Code has finished and is waiting for your next prompt."
        self.init(
            sessionID: sessionID,
            workingDirectory: workingDirectory,
            notificationType: notificationType,
            message: payload["message"] as? String ?? fallbackMessage,
            tty: tty
        )
    }

    var id: UUID { eventID }
    var workingDirectory: String { projectPath }
    var notificationType: String {
        switch eventType {
        case .needsAction: "permission_prompt"
        case .completed: "idle_prompt"
        case .failed: "failed"
        case .status: "unknown"
        }
    }
    var tty: String? { target.tty }
    var receivedAt: Date { occurredAt }

    private init?(legacyPropertyList propertyList: [String: Any]) {
        guard
            let idString = propertyList["id"] as? String,
            let id = UUID(uuidString: idString),
            let sessionID = propertyList["sessionID"] as? String,
            let workingDirectory = propertyList["workingDirectory"] as? String,
            let notificationType = propertyList["notificationType"] as? String,
            let message = propertyList["message"] as? String,
            let receivedAt = propertyList["receivedAt"] as? TimeInterval
        else {
            return nil
        }
        let tty = Self.nonEmpty(propertyList["tty"] as? String)
        self.init(
            id: id,
            sessionID: sessionID,
            workingDirectory: workingDirectory,
            notificationType: notificationType,
            message: message,
            tty: tty,
            receivedAt: Date(timeIntervalSince1970: receivedAt)
        )
    }
}

public typealias HookEvent = AgentEvent

public extension Notification.Name {
    static let ccNotifyAgentEvent = Notification.Name("pl.ccnotify.agent-event")
    static let ccNotifyHookEvent = ccNotifyAgentEvent
}
