import AppKit
import CCNotifyCore
import Foundation

enum HookCommand {
    static func run() -> Never {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let event = HookEvent(hookPayload: input, tty: TTYDetector.controllingTTY()) else {
            exit(EXIT_SUCCESS)
        }

        if event.isPermissionRequest {
            runPermissionRequest(event)
        }

        deliver(event)
        exit(EXIT_SUCCESS)
    }

    private static func runPermissionRequest(_ event: HookEvent) -> Never {
        let waiter = PermissionDecisionWaiter(requestID: event.id)
        waiter.start()
        deliver(event)

        guard let decision = waiter.wait(timeout: 590), decision != "fallback" else {
            // No output means Claude Code falls back to its native permission prompt.
            exit(EXIT_SUCCESS)
        }

        let payload: [String: Any] = [
            "hookSpecificOutput": [
                "hookEventName": "PermissionRequest",
                "decision": decision == "allow"
                    ? ["behavior": "allow"]
                    : ["behavior": "deny", "message": "Denied by the user in CCNotify"]
            ]
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let output = String(data: data, encoding: .utf8) {
            print(output)
        }
        exit(EXIT_SUCCESS)
    }

    private static func deliver(_ event: HookEvent) {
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

private final class PermissionDecisionWaiter: NSObject {
    private let requestID: UUID
    private var decision: String?

    init(requestID: UUID) {
        self.requestID = requestID
    }

    func start() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(receive(_:)),
            name: .ccNotifyPermissionDecision,
            object: requestID.uuidString,
            suspensionBehavior: .deliverImmediately
        )
    }

    func wait(timeout: TimeInterval) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        while decision == nil && Date() < deadline {
            RunLoop.current.run(until: min(deadline, Date().addingTimeInterval(0.25)))
        }
        DistributedNotificationCenter.default().removeObserver(self)
        return decision
    }

    @objc private func receive(_ notification: Notification) {
        decision = notification.userInfo?["decision"] as? String
    }
}
