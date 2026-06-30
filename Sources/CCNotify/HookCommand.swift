import AppKit
import CCNotifyCore
import Foundation

enum HookCommand {
    static func run() -> Never {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let event = HookEvent(hookPayload: input, tty: TTYDetector.controllingTTY()) else {
            exit(EXIT_SUCCESS)
        }

        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "pl.ccnotify.app"
        let appIsRunning = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .contains { $0.processIdentifier != getpid() }

        if !appIsRunning {
            launchContainingApplication()
            Thread.sleep(forTimeInterval: 0.45)
        }

        DistributedNotificationCenter.default().postNotificationName(
            .ccNotifyHookEvent,
            object: nil,
            userInfo: event.propertyList,
            deliverImmediately: true
        )
        exit(EXIT_SUCCESS)
    }

    private static func launchContainingApplication() {
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let appURL = executable
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        guard appURL.pathExtension == "app" else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-gj", appURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
