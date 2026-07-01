import Foundation

public struct HookEvent: Codable, Equatable, Sendable {
    public let id: UUID
    public let sessionID: String
    public let workingDirectory: String
    public let notificationType: String
    public let message: String
    public let toolName: String?
    public let toolDetails: String?
    public let tty: String?
    public let receivedAt: Date

    public init(
        id: UUID = UUID(),
        sessionID: String,
        workingDirectory: String,
        notificationType: String,
        message: String,
        toolName: String? = nil,
        toolDetails: String? = nil,
        tty: String?,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.sessionID = sessionID
        self.workingDirectory = workingDirectory
        self.notificationType = notificationType
        self.message = message
        self.toolName = toolName
        self.toolDetails = toolDetails
        self.tty = tty
        self.receivedAt = receivedAt
    }

    public var projectName: String {
        let url = URL(fileURLWithPath: workingDirectory)
        let name = url.lastPathComponent
        return name.isEmpty ? workingDirectory : name
    }

    public var title: String {
        switch notificationType {
        case "permission_request":
            return "Claude needs permission"
        case "permission_prompt":
            return "Claude needs permission"
        case "idle_prompt":
            return "Claude is waiting for you"
        default:
            return "Claude Code needs attention"
        }
    }

    public var isPermissionRequest: Bool {
        notificationType == "permission_request"
    }

    public init?(hookPayload: Data, tty: String?) {
        guard
            let object = try? JSONSerialization.jsonObject(with: hookPayload),
            let payload = object as? [String: Any],
            let sessionID = payload["session_id"] as? String,
            let workingDirectory = payload["cwd"] as? String
        else {
            return nil
        }

        let hookEventName = payload["hook_event_name"] as? String
        let notificationType = hookEventName == "PermissionRequest"
            ? "permission_request"
            : payload["notification_type"] as? String ?? "unknown"
        let fallbackMessage = notificationType == "permission_prompt"
            ? "Claude Code needs your permission to continue."
            : "Claude Code has finished and is waiting for your next prompt."
        let toolName = payload["tool_name"] as? String
        let toolInput = payload["tool_input"] as? [String: Any]

        self.init(
            sessionID: sessionID,
            workingDirectory: workingDirectory,
            notificationType: notificationType,
            message: notificationType == "permission_request"
                ? Self.permissionMessage(toolName: toolName)
                : payload["message"] as? String ?? fallbackMessage,
            toolName: toolName,
            toolDetails: Self.permissionDetails(toolName: toolName, input: toolInput),
            tty: tty
        )
    }

    public var propertyList: [String: Any] {
        [
            "id": id.uuidString,
            "sessionID": sessionID,
            "workingDirectory": workingDirectory,
            "notificationType": notificationType,
            "message": message,
            "toolName": toolName ?? "",
            "toolDetails": toolDetails ?? "",
            "tty": tty ?? "",
            "receivedAt": receivedAt.timeIntervalSince1970
        ]
    }

    public init?(propertyList: [String: Any]) {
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

        let ttyValue = propertyList["tty"] as? String
        let toolName = propertyList["toolName"] as? String
        let toolDetails = propertyList["toolDetails"] as? String
        self.init(
            id: id,
            sessionID: sessionID,
            workingDirectory: workingDirectory,
            notificationType: notificationType,
            message: message,
            toolName: toolName?.isEmpty == false ? toolName : nil,
            toolDetails: toolDetails?.isEmpty == false ? toolDetails : nil,
            tty: ttyValue?.isEmpty == false ? ttyValue : nil,
            receivedAt: Date(timeIntervalSince1970: receivedAt)
        )
    }

    private static func permissionMessage(toolName: String?) -> String {
        switch toolName {
        case "Bash": "Claude wants to run a command"
        case "Edit": "Claude wants to edit a file"
        case "Write": "Claude wants to write a file"
        case "WebFetch": "Claude wants to access the web"
        case let name?: "Claude wants to use \(name)"
        case nil: "Claude needs permission to continue"
        }
    }

    private static func permissionDetails(toolName: String?, input: [String: Any]?) -> String? {
        guard let input else { return nil }

        let preferredKeys: [String]
        switch toolName {
        case "Bash": preferredKeys = ["command", "description"]
        case "Edit", "Write", "Read": preferredKeys = ["file_path"]
        case "WebFetch": preferredKeys = ["url", "prompt"]
        default: preferredKeys = ["command", "file_path", "url", "description"]
        }

        for key in preferredKeys {
            if let value = input[key] as? String, !value.isEmpty {
                return limited(value)
            }
        }

        guard
            JSONSerialization.isValidJSONObject(input),
            let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]),
            let text = String(data: data, encoding: .utf8)
        else { return nil }
        return limited(text)
    }

    private static func limited(_ value: String, maximumLength: Int = 2_000) -> String {
        guard value.count > maximumLength else { return value }
        return String(value.prefix(maximumLength)) + "…"
    }
}

public extension Notification.Name {
    static let ccNotifyHookEvent = Notification.Name("pl.ccnotify.hook-event")
    static let ccNotifyPermissionDecision = Notification.Name("pl.ccnotify.permission-decision")
}
