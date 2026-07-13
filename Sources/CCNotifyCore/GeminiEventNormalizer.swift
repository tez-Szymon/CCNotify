import Foundation

public enum GeminiEventNormalizer {
    public static func normalize(
        payload data: Data,
        target: AgentEventTarget = .init(),
        source: AgentEventSource = .init(environment: .macOS),
        occurredAt fallbackDate: Date = Date()
    ) -> AgentEvent? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let payload = object as? [String: Any],
            let sessionID = payload["session_id"] as? String,
            !sessionID.isEmpty,
            let projectPath = payload["cwd"] as? String,
            !projectPath.isEmpty,
            let hookEvent = payload["hook_event_name"] as? String,
            let classification = classification(hookEvent: hookEvent, payload: payload)
        else {
            return nil
        }

        let occurredAt = (payload["timestamp"] as? String)
            .flatMap { ISO8601DateFormatter().date(from: $0) } ?? fallbackDate
        return AgentEvent(
            provider: .gemini,
            eventType: classification.type,
            sessionID: sessionID,
            projectPath: projectPath,
            occurredAt: occurredAt,
            source: source,
            target: target,
            message: classification.message
        )
    }

    private static func classification(
        hookEvent: String,
        payload: [String: Any]
    ) -> (type: AgentEventType, message: String)? {
        switch hookEvent {
        case "Notification":
            if payload["notification_type"] as? String == "ToolPermission" {
                return (.needsAction, "Gemini CLI needs permission to continue.")
            }
            return (.status, "Gemini CLI status changed.")
        case "AfterAgent":
            return (.completed, "Gemini CLI finished and is ready for your next prompt.")
        case "SessionEnd":
            return (.status, "Gemini CLI session ended.")
        default:
            return nil
        }
    }
}
