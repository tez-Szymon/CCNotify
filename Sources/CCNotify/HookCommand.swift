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

        guard input.count <= maximumPayloadSize else {
            finish(provider: provider, payload: input, arguments: arguments)
        }
        let registry = ProviderRegistry.macOS()
        let context = ProviderEventContext(tty: TTYDetector.controllingTTY())
        guard
            let adapter = registry.adapter(for: provider),
            let event = adapter.normalize(payload: input, context: context)
        else {
            finish(provider: provider, payload: input, arguments: arguments)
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
        finish(provider: provider, payload: input, arguments: arguments)
    }

    private static func finish(
        provider: AgentProvider,
        payload: Data,
        arguments: [String]
    ) -> Never {
        if provider == .codex {
            forwardCodexNotification(payload: payload, arguments: arguments)
        }
        if provider == .gemini {
            FileHandle.standardOutput.write(Data("{}\n".utf8))
        }
        exit(EXIT_SUCCESS)
    }

    private static func forwardCodexNotification(payload: Data, arguments: [String]) {
        guard
            let encoded = value(after: "--forward-notify", in: arguments),
            let data = Data(base64Encoded: encoded),
            let command = try? JSONDecoder().decode([String].self, from: data),
            let executable = command.first,
            !executable.isEmpty,
            let payloadString = String(data: payload, encoding: .utf8)
        else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [executable] + Array(command.dropFirst()) + [payloadString]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try? process.run()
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
