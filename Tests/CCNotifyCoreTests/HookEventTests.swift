import Foundation
import Testing
@testable import CCNotifyCore

@Test func decodesClaudeNotificationPayload() throws {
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
    #expect(event.title == "Claude needs permission")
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

@Test func decodesPermissionRequestWithCommandDetails() throws {
    let payload = try #require("""
    {
      "session_id": "session-456",
      "cwd": "/Users/me/Project",
      "hook_event_name": "PermissionRequest",
      "tool_name": "Bash",
      "tool_input": {
        "command": "npm run build",
        "description": "Build the project"
      }
    }
    """.data(using: .utf8))

    let event = try #require(HookEvent(hookPayload: payload, tty: "/dev/ttys002"))
    #expect(event.isPermissionRequest)
    #expect(event.toolName == "Bash")
    #expect(event.message == "Claude wants to run a command")
    #expect(event.toolDetails == "npm run build")
}
