import Foundation

public enum OpenCodeEventNormalizer {
    public static func normalize(
        payload data: Data,
        target: AgentEventTarget = .init(),
        source: AgentEventSource = .init(environment: .macOS),
        occurredAt fallbackDate: Date = Date()
    ) -> AgentEvent? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data),
            let payload = object as? [String: Any],
            let nativeType = payload["event_type"] as? String,
            let sessionID = payload["session_id"] as? String,
            !sessionID.isEmpty,
            let projectPath = payload["cwd"] as? String,
            !projectPath.isEmpty,
            let classification = classification(for: nativeType)
        else {
            return nil
        }

        let occurredAt = (payload["occurred_at"] as? String)
            .flatMap { ISO8601DateFormatter().date(from: $0) } ?? fallbackDate
        return AgentEvent(
            provider: .openCode,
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
        for nativeType: String
    ) -> (type: AgentEventType, message: String)? {
        switch nativeType {
        case "permission.asked", "permission.updated":
            return (.needsAction, "OpenCode needs permission to continue.")
        case "session.idle":
            return (.completed, "OpenCode finished and is ready for your next prompt.")
        case "session.error":
            return (.failed, "OpenCode could not complete the session.")
        case "session.status":
            return (.status, "OpenCode session status changed.")
        default:
            return nil
        }
    }
}

public enum OpenCodePlugin {
    public static let marker = "ccnotify:managed-opencode-plugin:v1"

    public static func contents(executablePath: String) -> Data {
        let encodedPath = (try? JSONEncoder().encode(executablePath))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        let source = """
        // \(marker)
        const executable = \(encodedPath)
        const supportedEvents = new Set([
          "permission.asked",
          "permission.updated",
          "session.idle",
          "session.error",
          "session.status",
        ])

        export const CCNotifyPlugin = async ({ directory, project }) => ({
          event: async ({ event }) => {
            if (!supportedEvents.has(event.type)) return
            const properties = event.properties ?? {}
            const sessionID = properties.sessionID
              ?? properties.sessionId
              ?? properties.info?.id
              ?? project?.id
              ?? `opencode:${directory}`
            const statusType = typeof properties.status === "string"
              ? properties.status
              : properties.status?.type
            const payload = JSON.stringify({
              event_type: event.type,
              session_id: String(sessionID),
              cwd: directory,
              occurred_at: new Date().toISOString(),
              status_type: statusType,
            })

            try {
              const child = Bun.spawn(
                [executable, "--hook", "--provider", "opencode"],
                { stdin: "pipe", stdout: "ignore", stderr: "ignore" },
              )
              child.stdin.write(payload)
              child.stdin.end()
              await Promise.race([
                child.exited,
                new Promise((resolve) => setTimeout(resolve, 250)),
              ])
            } catch {
              // Notification delivery must never affect OpenCode.
            }
          },
        })
        """
        return Data(source.utf8)
    }

    public static func isManaged(_ data: Data?) -> Bool {
        guard let data, let source = String(data: data, encoding: .utf8) else { return false }
        return source.contains(marker)
    }
}
