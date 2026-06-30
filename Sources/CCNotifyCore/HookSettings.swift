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

    public static func installing(in data: Data?, executablePath: String) throws -> Data {
        var root = try rootObject(from: data)
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        var notificationGroups = hooks["Notification"] as? [[String: Any]] ?? []

        for matcher in ["permission_prompt", "idle_prompt"] {
            if let index = notificationGroups.firstIndex(where: { $0["matcher"] as? String == matcher }) {
                var group = notificationGroups[index]
                var handlers = group["hooks"] as? [[String: Any]] ?? []
                if !handlers.contains(where: isCCNotifyHandler) {
                    handlers.append(handler(executablePath: executablePath))
                }
                group["hooks"] = handlers
                notificationGroups[index] = group
            } else {
                notificationGroups.append([
                    "matcher": matcher,
                    "hooks": [handler(executablePath: executablePath)]
                ])
            }
        }

        hooks["Notification"] = notificationGroups
        root["hooks"] = hooks
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    public static func uninstalling(from data: Data?) throws -> Data {
        var root = try rootObject(from: data)
        guard var hooks = root["hooks"] as? [String: Any] else {
            return try serialize(root)
        }

        let groups = hooks["Notification"] as? [[String: Any]] ?? []
        let cleanedGroups = groups.compactMap { original -> [String: Any]? in
            var group = original
            let handlers = (group["hooks"] as? [[String: Any]] ?? []).filter { !isCCNotifyHandler($0) }
            guard !handlers.isEmpty else { return nil }
            group["hooks"] = handlers
            return group
        }

        if cleanedGroups.isEmpty {
            hooks.removeValue(forKey: "Notification")
        } else {
            hooks["Notification"] = cleanedGroups
        }

        if hooks.isEmpty {
            root.removeValue(forKey: "hooks")
        } else {
            root["hooks"] = hooks
        }
        return try serialize(root)
    }

    public static func isInstalled(in data: Data?) -> Bool {
        guard
            let data,
            let object = try? JSONSerialization.jsonObject(with: data),
            let root = object as? [String: Any],
            let hooks = root["hooks"] as? [String: Any],
            let groups = hooks["Notification"] as? [[String: Any]]
        else {
            return false
        }

        let installedMatchers = Set(groups.compactMap { group -> String? in
            guard
                let matcher = group["matcher"] as? String,
                let handlers = group["hooks"] as? [[String: Any]],
                handlers.contains(where: isCCNotifyHandler)
            else { return nil }
            return matcher
        })
        return installedMatchers.isSuperset(of: ["permission_prompt", "idle_prompt"])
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
            "args": ["--hook", "--source", marker],
            "timeout": 5
        ]
    }

    private static func isCCNotifyHandler(_ handler: [String: Any]) -> Bool {
        guard let args = handler["args"] as? [String] else { return false }
        return args.contains("--source") && args.contains(marker)
    }

    private static func serialize(_ root: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
