import Foundation

public struct HookEvent: Codable, Equatable, Sendable {
    public let id: UUID
    public let sessionID: String
    public let workingDirectory: String
    public let notificationType: String
    public let message: String
    public let tty: String?
    public let receivedAt: Date

    public init(
        id: UUID = UUID(),
        sessionID: String,
        workingDirectory: String,
        notificationType: String,
        message: String,
        tty: String?,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.sessionID = sessionID
        self.workingDirectory = workingDirectory
        self.notificationType = notificationType
        self.message = message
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
        case "permission_prompt":
            return "Claude needs permission"
        case "idle_prompt":
            return "Claude is waiting for you"
        default:
            return "Claude Code needs attention"
        }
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

    public var propertyList: [String: Any] {
        [
            "id": id.uuidString,
            "sessionID": sessionID,
            "workingDirectory": workingDirectory,
            "notificationType": notificationType,
            "message": message,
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
        self.init(
            id: id,
            sessionID: sessionID,
            workingDirectory: workingDirectory,
            notificationType: notificationType,
            message: message,
            tty: ttyValue?.isEmpty == false ? ttyValue : nil,
            receivedAt: Date(timeIntervalSince1970: receivedAt)
        )
    }
}

public extension Notification.Name {
    static let ccNotifyHookEvent = Notification.Name("pl.ccnotify.hook-event")
}
