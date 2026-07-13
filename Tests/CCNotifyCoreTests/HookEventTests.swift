import Foundation
import Testing
@testable import CCNotifyCore

@Test func decodesLegacyClaudeNotificationPayload() throws {
    let payload = try #require("""
    {
      "session_id": "session-123",
      "cwd": "/Users/me/Project",
      "notification_type": "permission_prompt",
      "message": "Claude needs your permission"
    }
    """.data(using: .utf8))

    let event = try #require(HookEvent(hookPayload: payload, tty: "/dev/ttys002"))
    #expect(event.sessionID == "session-123")
    #expect(event.projectName == "Project")
    #expect(event.tty == "/dev/ttys002")
    #expect(event.provider == .claude)
    #expect(event.eventType == .needsAction)
    #expect(event.title == "Claude Code needs attention")
}

@Test func propertyListRoundTrip() throws {
    let original = HookEvent(
        sessionID: "abc",
        workingDirectory: "/tmp/example",
        notificationType: "idle_prompt",
        message: "Waiting",
        tty: "/dev/ttys003"
    )
    let decoded = try #require(HookEvent(propertyList: original.propertyList))
    #expect(decoded.id == original.id)
    #expect(decoded.sessionID == original.sessionID)
    #expect(decoded.workingDirectory == original.workingDirectory)
    #expect(decoded.notificationType == original.notificationType)
    #expect(decoded.message == original.message)
    #expect(decoded.tty == original.tty)
    #expect(abs(decoded.receivedAt.timeIntervalSince(original.receivedAt)) < 0.001)
}

@Test func normalizedFixtureRoundTrip() throws {
    let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let fixture = repository.appendingPathComponent("docs/fixtures/normalized/claude-needs-action.json")
    let decoded = try JSONDecoder().decode(AgentEvent.self, from: Data(contentsOf: fixture))

    #expect(decoded.schemaVersion == 1)
    #expect(decoded.provider == .claude)
    #expect(decoded.eventType == .needsAction)
    #expect(decoded.target.routingConfidence == .session)

    let roundTrip = try JSONDecoder().decode(AgentEvent.self, from: JSONEncoder().encode(decoded))
    #expect(roundTrip == decoded)
}

@Test func providerIdentifierIsForwardCompatible() throws {
    let provider = try JSONDecoder().decode(AgentProvider.self, from: Data("\"future-cli\"".utf8))
    #expect(provider.rawValue == "future-cli")
    #expect(provider.displayName == "future-cli")
}
