import Foundation

public enum GeminiHookSettingsError: LocalizedError {
    case invalidRoot

    public var errorDescription: String? {
        "The Gemini CLI settings file does not contain a JSON object."
    }
}

public enum GeminiHookSettings {
    public static let marker = "ccnotify"
    private static let managedEvents = ["Notification", "AfterAgent", "SessionEnd"]

    public static func installing(in data: Data?, executablePath: String) throws -> Data {
        var root = try rootObject(from: data)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        hooks = removingManagedHandlers(from: hooks)

        let handler = handler(executablePath: executablePath)
        var notifications = hooks["Notification"] as? [[String: Any]] ?? []
        notifications.append([
            "matcher": "ToolPermission",
            "hooks": [handler]
        ])
        hooks["Notification"] = notifications

        for event in ["AfterAgent", "SessionEnd"] {
            var groups = hooks[event] as? [[String: Any]] ?? []
            groups.append(["hooks": [handler]])
            hooks[event] = groups
        }

        root["hooks"] = hooks
        return try serialize(root)
    }

    public static func uninstalling(from data: Data?) throws -> Data {
        var root = try rootObject(from: data)
        guard let hooks = root["hooks"] as? [String: Any] else {
            return try serialize(root)
        }
        let cleaned = removingManagedHandlers(from: hooks)
        if cleaned.isEmpty {
            root.removeValue(forKey: "hooks")
        } else {
            root["hooks"] = cleaned
        }
        return try serialize(root)
    }

    public static func isInstalled(in data: Data?) -> Bool {
        guard
            let data,
            let object = try? JSONSerialization.jsonObject(with: data),
            let root = object as? [String: Any],
            let hooks = root["hooks"] as? [String: Any]
        else { return false }

        return managedEvents.allSatisfy { event in
            let groups = hooks[event] as? [[String: Any]] ?? []
            return groups.contains { group in
                if event == "Notification", group["matcher"] as? String != "ToolPermission" {
                    return false
                }
                return containsManagedHandler(group)
            }
        }
    }

    private static func removingManagedHandlers(from original: [String: Any]) -> [String: Any] {
        var hooks = original
        for event in managedEvents {
            let groups = hooks[event] as? [[String: Any]] ?? []
            let cleaned = groups.compactMap { originalGroup -> [String: Any]? in
                var group = originalGroup
                let handlers = (group["hooks"] as? [[String: Any]] ?? [])
                    .filter { !isManagedHandler($0) }
                guard !handlers.isEmpty else { return nil }
                group["hooks"] = handlers
                return group
            }
            if cleaned.isEmpty {
                hooks.removeValue(forKey: event)
            } else {
                hooks[event] = cleaned
            }
        }
        return hooks
    }

    private static func rootObject(from data: Data?) throws -> [String: Any] {
        guard let data, !data.isEmpty else { return [:] }
        let object = try JSONSerialization.jsonObject(with: data)
        guard let root = object as? [String: Any] else {
            throw GeminiHookSettingsError.invalidRoot
        }
        return root
    }

    private static func handler(executablePath: String) -> [String: Any] {
        [
            "type": "command",
            "name": "CCNotify",
            "command": "\(shellQuote(executablePath)) --hook --provider gemini --source \(marker)",
            "description": "Send a privacy-safe local attention event to CCNotify",
            "timeout": 1_000
        ]
    }

    private static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static func containsManagedHandler(_ group: [String: Any]) -> Bool {
        let handlers = group["hooks"] as? [[String: Any]] ?? []
        return handlers.contains(where: isManagedHandler)
    }

    private static func isManagedHandler(_ handler: [String: Any]) -> Bool {
        guard
            handler["name"] as? String == "CCNotify",
            let command = handler["command"] as? String
        else { return false }
        return command.contains("--provider gemini") && command.contains("--source \(marker)")
    }

    private static func serialize(_ root: [String: Any]) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
    }
}
