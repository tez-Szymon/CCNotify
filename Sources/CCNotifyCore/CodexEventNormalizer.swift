import Foundation

public enum CodexEventNormalizer {
    public static func normalize(
        payload data: Data,
        target: AgentEventTarget = .init(),
        source: AgentEventSource = .init(environment: .macOS),
        occurredAt: Date = Date()
    ) -> AgentEvent? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let payload = object as? [String: Any],
            payload["type"] as? String == "agent-turn-complete",
            let projectPath = payload["cwd"] as? String,
            !projectPath.isEmpty
        else {
            return nil
        }

        let sessionID = nonEmpty(payload["thread-id"] as? String)
            ?? "codex:\(projectPath)"
        let eventID = (payload["turn-id"] as? String)
            .flatMap(UUID.init(uuidString:)) ?? UUID()
        return AgentEvent(
            eventID: eventID,
            provider: .codex,
            eventType: .completed,
            sessionID: sessionID,
            projectPath: projectPath,
            occurredAt: occurredAt,
            source: source,
            target: target,
            message: "Codex finished and is ready for your next prompt."
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        value?.isEmpty == false ? value : nil
    }
}
