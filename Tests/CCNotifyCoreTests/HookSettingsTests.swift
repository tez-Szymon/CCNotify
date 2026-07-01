import Foundation
import Testing
@testable import CCNotifyCore

@Test func installPreservesExistingHooksAndAddsPermissionRequest() throws {
    let existing = try #require("""
    {
      "hooks": {
        "PostToolUse": [{"matcher":"Edit","hooks":[{"type":"command","command":"lint"}]}]
      },
      "theme": "dark"
    }
    """.data(using: .utf8))

    let installed = try HookSettings.installing(
        in: existing,
        executablePath: "/Applications/CCNotify.app/Contents/MacOS/CCNotify",
        permissionActionsEnabled: true
    )
    #expect(HookSettings.isInstalled(in: installed))
    #expect(HookSettings.permissionActionsEnabled(in: installed))

    let root = try #require(JSONSerialization.jsonObject(with: installed) as? [String: Any])
    #expect(root["theme"] as? String == "dark")
    let hooks = try #require(root["hooks"] as? [String: Any])
    #expect(hooks["PostToolUse"] != nil)
    #expect(hooks["PermissionRequest"] != nil)
}

@Test func installIsIdempotentAndUninstallPreservesOtherHandlers() throws {
    let first = try HookSettings.installing(
        in: nil,
        executablePath: "/one/CCNotify",
        permissionActionsEnabled: true
    )
    let second = try HookSettings.installing(
        in: first,
        executablePath: "/two/CCNotify",
        permissionActionsEnabled: true
    )

    let root = try #require(JSONSerialization.jsonObject(with: second) as? [String: Any])
    let hooks = try #require(root["hooks"] as? [String: Any])
    let groups = try #require(hooks["Notification"] as? [[String: Any]])
    #expect(groups.count == 1)
    #expect(groups.allSatisfy { ($0["hooks"] as? [[String: Any]])?.count == 1 })
    let permissionGroups = try #require(hooks["PermissionRequest"] as? [[String: Any]])
    #expect(permissionGroups.count == 1)
    #expect((permissionGroups[0]["hooks"] as? [[String: Any]])?.count == 1)

    let removed = try HookSettings.uninstalling(from: second)
    #expect(!HookSettings.isInstalled(in: removed))
}

@Test func permissionModesCanBeSwitchedWithoutDuplicateHandlers() throws {
    let notificationMode = try HookSettings.installing(in: nil, executablePath: "/one/CCNotify")
    #expect(!HookSettings.permissionActionsEnabled(in: notificationMode))

    let actionableMode = try HookSettings.installing(
        in: notificationMode,
        executablePath: "/one/CCNotify",
        permissionActionsEnabled: true
    )
    #expect(HookSettings.permissionActionsEnabled(in: actionableMode))
    var root = try #require(JSONSerialization.jsonObject(with: actionableMode) as? [String: Any])
    var hooks = try #require(root["hooks"] as? [String: Any])
    var groups = try #require(hooks["Notification"] as? [[String: Any]])
    #expect(!groups.contains { $0["matcher"] as? String == "permission_prompt" })

    let switchedBack = try HookSettings.installing(
        in: actionableMode,
        executablePath: "/one/CCNotify",
        permissionActionsEnabled: false
    )
    #expect(!HookSettings.permissionActionsEnabled(in: switchedBack))
    root = try #require(JSONSerialization.jsonObject(with: switchedBack) as? [String: Any])
    hooks = try #require(root["hooks"] as? [String: Any])
    groups = try #require(hooks["Notification"] as? [[String: Any]])
    #expect(groups.contains { $0["matcher"] as? String == "permission_prompt" })
}
