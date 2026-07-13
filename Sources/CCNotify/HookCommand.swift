import AppKit
import CCNotifyCore
import Foundation

enum HookCommand {
    private static let maximumPayloadSize = 64 * 1_024

    static func run() -> Never {
        let arguments = CommandLine.arguments
        let provider = AgentProvider(rawValue: value(after: "--provider", in: arguments) ?? "claude")
        let input: Data
        if arguments.contains("--payload-argument"), let value = arguments.last {
            input = Data(value.utf8)
        } else {
            input = FileHandle.standardInput.readDataToEndOfFile()
        }

        guard input.count <= maximumPayloadSize else { finish(provider: provider) }
        let registry = ProviderRegistry.macOS()
        let context = ProviderEventContext(tty: TTYDetector.controllingTTY())
        guard
            let adapter = registry.adapter(for: provider),
            let event = adapter.normalize(payload: input, context: context)
        else {
            finish(provider: provider)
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
        finish(provider: provider)
    }

    private static func finish(provider: AgentProvider) -> Never {
        if provider == .gemini {
            FileHandle.standardOutput.write(Data("{}\n".utf8))
        }
        exit(EXIT_SUCCESS)
    }

    private static func value(after option: String, in arguments: [String]) -> String? {
        guard
            let index = arguments.firstIndex(of: option),
            arguments.indices.contains(index + 1)
        else { return nil }
        return arguments[index + 1]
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
