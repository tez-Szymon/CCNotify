import Foundation
import Testing
@testable import CCNotifyCore

@Test func codexInstallAndUninstallRoundTripExistingNotifyExactly() throws {
    let original = try #require("""
    model = "gpt-5"
    notify = [
      "/usr/local/bin/other notifier",
      '--literal-argument', # keep this comment
    ]

    [tui]
    notifications = ["agent-turn-complete"]
    """.data(using: .utf8))

    let installed = try CodexNotifySettings.installing(
        in: original,
        executablePath: "/Applications/Agent Tools/CCNotify.app/Contents/MacOS/CCNotify"
    )
    #expect(CodexNotifySettings.isInstalled(in: installed))
    let installedText = try #require(String(data: installed, encoding: .utf8))
    #expect(installedText.contains("--forward-notify"))
    #expect(installedText.range(of: CodexNotifySettings.beginMarker)!.lowerBound
        < installedText.range(of: "[tui]")!.lowerBound)

    let removed = try CodexNotifySettings.uninstalling(from: installed)
    #expect(removed == original)
}

@Test func codexInstallIsIdempotentAndLeavesTableNotifyAlone() throws {
    let original = try #require("""
    [profiles.work]
    notify = ["profile-only"]
    model = "gpt-5"
    """.data(using: .utf8))
    let first = try CodexNotifySettings.installing(in: original, executablePath: "/one/CCNotify")
    let second = try CodexNotifySettings.installing(in: first, executablePath: "/two/CCNotify")
    let text = try #require(String(data: second, encoding: .utf8))

    #expect(text.components(separatedBy: CodexNotifySettings.beginMarker).count == 2)
    #expect(text.contains("notify = [\"profile-only\"]"))
    #expect(text.contains("/two/CCNotify"))
    #expect(!text.contains("/one/CCNotify"))
    #expect(try CodexNotifySettings.uninstalling(from: second) == original)
}

@Test func codexInstallRejectsUnsupportedNotifyWithoutChangingInput() throws {
    let original = Data("notify = external_command\n".utf8)
    #expect(throws: CodexNotifySettingsError.self) {
        try CodexNotifySettings.installing(in: original, executablePath: "/CCNotify")
    }
    #expect(original == Data("notify = external_command\n".utf8))
}
