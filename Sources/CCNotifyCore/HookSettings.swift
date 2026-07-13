import Foundation

public enum HookSettingsError: LocalizedError {
    case invalidRoot

    public var errorDescription: String? {
        switch self {
        case .invalidRoot:
            return "The Claude Code settings file does not contain a JSON object."
        }
    }
}

public enum HookSettings {
    public static let marker = "ccnotify"

    private static let notificationMatchers = [
        "elicitation_dialog",
        "agent_needs_input",
        "agent_completed"
    ]
    private static let lifecycleEvents = ["PermissionRequest", "Stop", "StopFailure"]
    private static let managedEvents = ["Notification"] + lifecycleEvents

    public static func installing(in data: Data?, executablePath: String) throws -> Data {
        var root = try rootObject(from: data)
        var hooks = root["hooks"] as? [String: Any] ?? [:]

        // Migrate legacy permission_prompt/idle_prompt Notification handlers to
        // precise lifecycle hooks. Other handlers in those groups are retained.
        hooks = removingManagedHandlers(from: hooks)

        var notificationGroups = hooks["Notification"] as? [[String: Any]] ?? []
        for matcher in notificationMatchers {
            notificationGroups.append([
                "matcher": matcher,
                "hooks": [handler(executablePath: executablePath)]
            ])
        }
        hooks["Notification"] = notificationGroups

        for event in lifecycleEvents {
            var groups = hooks[event] as? [[String: Any]] ?? []
            groups.append(["hooks": [handler(executablePath: executablePath)]])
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
        else {
            return false
        }

        let notificationGroups = hooks["Notification"] as? [[String: Any]] ?? []
        let installedMatchers = Set(notificationGroups.compactMap { group -> String? in
            guard
                let matcher = group["matcher"] as? String,
                containsManagedHandler(group)
            else { return nil }
            return matcher
        })
        guard installedMatchers.isSuperset(of: notificationMatchers) else { return false }

        return lifecycleEvents.allSatisfy { event in
            let groups = hooks[event] as? [[String: Any]] ?? []
            return groups.contains(where: containsManagedHandler)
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
            throw HookSettingsError.invalidRoot
        }
        return root
    }

    private static func handler(executablePath: String) -> [String: Any] {
        [
            "type": "command",
            "command": executablePath,
            "args": ["--hook", "--provider", "claude", "--source", marker],
            "timeout": 5
        ]
    }

    private static func containsManagedHandler(_ group: [String: Any]) -> Bool {
        let handlers = group["hooks"] as? [[String: Any]] ?? []
        return handlers.contains(where: isManagedHandler)
    }

    private static func isManagedHandler(_ handler: [String: Any]) -> Bool {
        guard let args = handler["args"] as? [String] else { return false }
        return args.contains("--source") && args.contains(marker)
    }

    private static func serialize(_ root: [String: Any]) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
    }
}
