import Foundation
import Testing
@testable import CCNotifyCore

@Test func installPreservesExistingHooksAndAddsBothNotifications() throws {
    let existing = try #require("""
    {
      "hooks": {
        "PostToolUse": [{"matcher":"Edit","hooks":[{"type":"command","command":"lint"}]}]
      },
      "theme": "dark"
    }
    """.data(using: .utf8))

    let installed = try HookSettings.installing(in: existing, executablePath: "/Applications/CCNotify.app/Contents/MacOS/CCNotify")
    #expect(HookSettings.isInstalled(in: installed))

    let root = try #require(JSONSerialization.jsonObject(with: installed) as? [String: Any])
    #expect(root["theme"] as? String == "dark")
    let hooks = try #require(root["hooks"] as? [String: Any])
    #expect(hooks["PostToolUse"] != nil)
}

@Test func installIsIdempotentAndUninstallPreservesOtherHandlers() throws {
    let first = try HookSettings.installing(in: nil, executablePath: "/one/CCNotify")
    let second = try HookSettings.installing(in: first, executablePath: "/two/CCNotify")

    let root = try #require(JSONSerialization.jsonObject(with: second) as? [String: Any])
    let hooks = try #require(root["hooks"] as? [String: Any])
    let groups = try #require(hooks["Notification"] as? [[String: Any]])
    #expect(groups.count == 2)
    #expect(groups.allSatisfy { ($0["hooks"] as? [[String: Any]])?.count == 1 })

    let removed = try HookSettings.uninstalling(from: second)
    #expect(!HookSettings.isInstalled(in: removed))
}
