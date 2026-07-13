import Foundation

public enum ClaudeEventNormalizer {
    public static func normalize(
        payload data: Data,
        target: AgentEventTarget = .init(),
        source: AgentEventSource = .init(environment: .macOS),
        occurredAt: Date = Date()
    ) -> AgentEvent? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let payload = object as? [String: Any],
            let sessionID = payload["session_id"] as? String,
            !sessionID.isEmpty,
            let projectPath = payload["cwd"] as? String,
            !projectPath.isEmpty
        else {
            return nil
        }

        let hookEvent = payload["hook_event_name"] as? String ?? "Notification"
        guard let normalized = classification(hookEvent: hookEvent, payload: payload) else {
            return nil
        }

        return AgentEvent(
            eventID: eventID(from: payload),
            provider: .claude,
            eventType: normalized.type,
            sessionID: sessionID,
            projectPath: projectPath,
            occurredAt: occurredAt,
            source: source,
            target: target,
            message: normalized.message
        )
    }

    private static func classification(
        hookEvent: String,
        payload: [String: Any]
    ) -> (type: AgentEventType, message: String)? {
        switch hookEvent {
        case "PermissionRequest":
            return (.needsAction, "Claude Code needs permission to continue.")
        case "Stop":
            let hasBackgroundWork = !(payload["background_tasks"] as? [Any] ?? []).isEmpty
                || !(payload["session_crons"] as? [Any] ?? []).isEmpty
            return hasBackgroundWork
                ? (.status, "Claude Code is waiting for background work.")
                : (.completed, "Claude Code finished and is ready for your next prompt.")
        case "StopFailure":
            return (.failed, failureMessage(error: payload["error"] as? String))
        case "Notification":
            return notificationClassification(type: payload["notification_type"] as? String)
        default:
            return nil
        }
    }

    private static func notificationClassification(
        type: String?
    ) -> (type: AgentEventType, message: String)? {
        switch type {
        case "permission_prompt", "elicitation_dialog", "agent_needs_input":
            return (.needsAction, "Claude Code needs your input.")
        case "idle_prompt", "agent_completed":
            return (.completed, "Claude Code finished and is ready for your next prompt.")
        case "auth_success", "elicitation_complete", "elicitation_response":
            return (.status, "Claude Code status changed.")
        default:
            return nil
        }
    }

    private static func failureMessage(error: String?) -> String {
        switch error {
        case "rate_limit": "Claude Code stopped because the rate limit was reached."
        case "overloaded": "Claude Code stopped because the service is overloaded."
        case "authentication_failed", "oauth_org_not_allowed":
            "Claude Code stopped because authentication failed."
        case "billing_error": "Claude Code stopped because of a billing error."
        case "model_not_found": "Claude Code stopped because the model is unavailable."
        case "max_output_tokens": "Claude Code stopped after reaching its output limit."
        default: "Claude Code could not complete the turn."
        }
    }

    private static func eventID(from payload: [String: Any]) -> UUID {
        guard
            let promptID = payload["prompt_id"] as? String,
            let eventID = UUID(uuidString: promptID)
        else { return UUID() }
        return eventID
    }
}
