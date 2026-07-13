import Foundation
import Testing
@testable import CCNotifyCore

@Test func geminiInstallIsIdempotentAndPreservesSettings() throws {
    let existing = try #require("""
    {
      "hooks": {
        "AfterAgent": [{"hooks":[{"type":"command","name":"Other","command":"other"}]}]
      },
      "theme": "dark"
    }
    """.data(using: .utf8))
    let first = try GeminiHookSettings.installing(
        in: existing,
        executablePath: "/Applications/Agent Tools/CCNotify's.app"
    )
    let second = try GeminiHookSettings.installing(
        in: first,
        executablePath: "/Applications/Agent Tools/CCNotify's.app"
    )

    #expect(GeminiHookSettings.isInstalled(in: second))
    let root = try #require(JSONSerialization.jsonObject(with: second) as? [String: Any])
    #expect(root["theme"] as? String == "dark")
    let hooks = try #require(root["hooks"] as? [String: Any])
    let afterAgent = try #require(hooks["AfterAgent"] as? [[String: Any]])
    #expect(afterAgent.count == 2)
    let managedHandlers = afterAgent.flatMap { $0["hooks"] as? [[String: Any]] ?? [] }
        .filter { $0["name"] as? String == "CCNotify" }
    #expect(managedHandlers.count == 1)
    let command = try #require(managedHandlers.first?["command"] as? String)
    #expect(command.contains("CCNotify'\\''s.app"))
}

@Test func geminiUninstallPreservesThirdPartyHooks() throws {
    let existing = try GeminiHookSettings.installing(in: nil, executablePath: "/CCNotify")
    var root = try #require(JSONSerialization.jsonObject(with: existing) as? [String: Any])
    var hooks = try #require(root["hooks"] as? [String: Any])
    var groups = try #require(hooks["SessionEnd"] as? [[String: Any]])
    groups.append(["hooks": [["type": "command", "name": "Other", "command": "cleanup"]]])
    hooks["SessionEnd"] = groups
    root["hooks"] = hooks
    let combined = try JSONSerialization.data(withJSONObject: root)

    let removed = try GeminiHookSettings.uninstalling(from: combined)
    #expect(!GeminiHookSettings.isInstalled(in: removed))
    let removedRoot = try #require(JSONSerialization.jsonObject(with: removed) as? [String: Any])
    let removedHooks = try #require(removedRoot["hooks"] as? [String: Any])
    let sessionEnd = try #require(removedHooks["SessionEnd"] as? [[String: Any]])
    let handlers = sessionEnd.flatMap { $0["hooks"] as? [[String: Any]] ?? [] }
    #expect(handlers.contains { $0["name"] as? String == "Other" })
}
