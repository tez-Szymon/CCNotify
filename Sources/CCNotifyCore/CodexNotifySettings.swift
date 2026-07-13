import Foundation

public enum CodexNotifySettingsError: LocalizedError {
    case invalidUTF8
    case malformedManagedBlock
    case unsupportedExistingNotify

    public var errorDescription: String? {
        switch self {
        case .invalidUTF8:
            "The Codex config is not valid UTF-8."
        case .malformedManagedBlock:
            "The CCNotify block in the Codex config is incomplete."
        case .unsupportedExistingNotify:
            "The existing Codex notify command uses unsupported TOML syntax and was not changed."
        }
    }
}

public enum CodexNotifySettings {
    public static let beginMarker = "# ccnotify:notify:v1:begin"
    public static let endMarker = "# ccnotify:notify:v1:end"
    private static let previousPrefix = "# ccnotify:previous:"

    public static func installing(in data: Data?, executablePath: String) throws -> Data {
        var configuration = try string(from: data)
        if configuration.contains(beginMarker) || configuration.contains(endMarker) {
            configuration = try uninstallingString(configuration)
        }

        let assignment = try topLevelNotifyAssignment(in: configuration)
        let previous = assignment.map { String(configuration[$0]) } ?? ""
        let previousCommand = assignment.flatMap { try? parseNotifyCommand(String(configuration[$0])) }
        if assignment != nil, previousCommand == nil {
            throw CodexNotifySettingsError.unsupportedExistingNotify
        }
        let insertionOffset = assignment.map {
            configuration.distance(from: configuration.startIndex, to: $0.lowerBound)
        }
        if let assignment {
            configuration.removeSubrange(assignment)
        }

        var command = [
            executablePath,
            "--hook",
            "--provider",
            "codex",
            "--payload-argument",
            "--source",
            "ccnotify"
        ]
        if let previousCommand, !previousCommand.isEmpty {
            let encoded = try JSONEncoder().encode(previousCommand).base64EncodedString()
            command.append(contentsOf: ["--forward-notify", encoded])
        }

        let previousEncoded = Data(previous.utf8).base64EncodedString()
        let notify = "notify = [\(command.map(tomlString).joined(separator: ", "))]"
        let block = """
        \(beginMarker)
        \(previousPrefix)\(previousEncoded)
        \(notify)
        \(endMarker)
        """ + "\n"
        configuration = inserting(block, into: configuration, at: insertionOffset)
        return Data(configuration.utf8)
    }

    public static func uninstalling(from data: Data?) throws -> Data {
        Data(try uninstallingString(string(from: data)).utf8)
    }

    public static func isInstalled(in data: Data?) -> Bool {
        guard let data, let configuration = String(data: data, encoding: .utf8) else { return false }
        return configuration.contains(beginMarker)
            && configuration.contains(endMarker)
            && configuration.contains("\"--provider\", \"codex\"")
    }

    private static func string(from data: Data?) throws -> String {
        guard let data, !data.isEmpty else { return "" }
        guard let string = String(data: data, encoding: .utf8) else {
            throw CodexNotifySettingsError.invalidUTF8
        }
        return string
    }

    private static func uninstallingString(_ configuration: String) throws -> String {
        let hasBegin = configuration.contains(beginMarker)
        let hasEnd = configuration.contains(endMarker)
        guard hasBegin || hasEnd else { return configuration }
        guard
            let begin = configuration.range(of: beginMarker),
            let end = configuration.range(of: endMarker, range: begin.upperBound..<configuration.endIndex),
            let previousLine = configuration[begin.lowerBound..<end.upperBound]
                .split(separator: "\n", omittingEmptySubsequences: false)
                .first(where: { $0.hasPrefix(previousPrefix) })
        else {
            throw CodexNotifySettingsError.malformedManagedBlock
        }

        let encoded = previousLine.dropFirst(previousPrefix.count)
        guard
            let previousData = Data(base64Encoded: String(encoded)),
            let previous = String(data: previousData, encoding: .utf8)
        else {
            throw CodexNotifySettingsError.malformedManagedBlock
        }

        var blockRange = begin.lowerBound..<end.upperBound
        if blockRange.upperBound < configuration.endIndex,
           configuration[blockRange.upperBound] == "\n" {
            blockRange = blockRange.lowerBound..<configuration.index(after: blockRange.upperBound)
        }
        var result = configuration
        result.replaceSubrange(blockRange, with: previous)
        return result
    }

    private static func inserting(
        _ block: String,
        into configuration: String,
        at offset: Int?
    ) -> String {
        if let offset {
            let index = configuration.index(configuration.startIndex, offsetBy: offset)
            return String(configuration[..<index]) + block + String(configuration[index...])
        }
        let section = firstSectionIndex(in: configuration) ?? configuration.endIndex
        var head = String(configuration[..<section])
        let tail = String(configuration[section...])
        if !head.isEmpty, !head.hasSuffix("\n") { head.append("\n") }
        return head + block + tail
    }

    private static func firstSectionIndex(in configuration: String) -> String.Index? {
        var index = configuration.startIndex
        while index < configuration.endIndex {
            let lineEnd = configuration[index...].firstIndex(of: "\n") ?? configuration.endIndex
            let line = configuration[index..<lineEnd].trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { return index }
            index = lineEnd < configuration.endIndex
                ? configuration.index(after: lineEnd)
                : configuration.endIndex
        }
        return nil
    }

    private static func topLevelNotifyAssignment(in configuration: String) throws -> Range<String.Index>? {
        let limit = firstSectionIndex(in: configuration) ?? configuration.endIndex
        var lineStart = configuration.startIndex
        while lineStart < limit {
            let lineEnd = configuration[lineStart..<limit].firstIndex(of: "\n") ?? limit
            let line = configuration[lineStart..<lineEnd]
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            if trimmed.hasPrefix("notify") {
                let afterName = trimmed.dropFirst("notify".count)
                let afterWhitespace = afterName.drop(while: { $0 == " " || $0 == "\t" })
                if afterWhitespace.first == "=" {
                    return try notifyAssignmentRange(
                        from: lineStart,
                        valueStart: afterWhitespace.index(after: afterWhitespace.startIndex),
                        in: configuration,
                        limit: limit
                    )
                }
            }
            lineStart = lineEnd < limit ? configuration.index(after: lineEnd) : limit
        }
        return nil
    }

    private static func notifyAssignmentRange(
        from lineStart: String.Index,
        valueStart: String.Index,
        in configuration: String,
        limit: String.Index
    ) throws -> Range<String.Index> {
        var index = valueStart
        while index < limit, configuration[index].isWhitespace { index = configuration.index(after: index) }
        guard index < limit, configuration[index] == "[" else {
            throw CodexNotifySettingsError.unsupportedExistingNotify
        }

        var depth = 0
        var quote: Character?
        var escaped = false
        var inComment = false
        while index < limit {
            let character = configuration[index]
            if inComment {
                if character == "\n" { inComment = false }
            } else if let activeQuote = quote {
                if activeQuote == "\"", escaped {
                    escaped = false
                } else if activeQuote == "\"", character == "\\" {
                    escaped = true
                } else if character == activeQuote {
                    quote = nil
                }
            } else {
                switch character {
                case "\"", "'": quote = character
                case "#": inComment = true
                case "[": depth += 1
                case "]":
                    depth -= 1
                    if depth == 0 {
                        var end = configuration.index(after: index)
                        while end < limit, configuration[end] != "\n" { end = configuration.index(after: end) }
                        if end < configuration.endIndex { end = configuration.index(after: end) }
                        return lineStart..<end
                    }
                default: break
                }
            }
            index = configuration.index(after: index)
        }
        throw CodexNotifySettingsError.unsupportedExistingNotify
    }

    private static func parseNotifyCommand(_ assignment: String) throws -> [String] {
        guard
            let equals = assignment.firstIndex(of: "="),
            let open = assignment[equals...].firstIndex(of: "["),
            let close = assignment.lastIndex(of: "]"),
            open < close
        else { throw CodexNotifySettingsError.unsupportedExistingNotify }

        let content = assignment[assignment.index(after: open)..<close]
        var values: [String] = []
        var index = content.startIndex
        while index < content.endIndex {
            skipTrivia(in: content, index: &index)
            guard index < content.endIndex else { break }
            let quote = content[index]
            guard quote == "\"" || quote == "'" else {
                throw CodexNotifySettingsError.unsupportedExistingNotify
            }
            index = content.index(after: index)
            var value = ""
            var closed = false
            while index < content.endIndex {
                let character = content[index]
                index = content.index(after: index)
                if character == quote {
                    closed = true
                    break
                }
                if quote == "\"", character == "\\" {
                    guard index < content.endIndex else {
                        throw CodexNotifySettingsError.unsupportedExistingNotify
                    }
                    let escaped = content[index]
                    index = content.index(after: index)
                    switch escaped {
                    case "\"": value.append("\"")
                    case "\\": value.append("\\")
                    case "b": value.append("\u{8}")
                    case "t": value.append("\t")
                    case "n": value.append("\n")
                    case "f": value.append("\u{c}")
                    case "r": value.append("\r")
                    default: throw CodexNotifySettingsError.unsupportedExistingNotify
                    }
                } else {
                    value.append(character)
                }
            }
            guard closed else { throw CodexNotifySettingsError.unsupportedExistingNotify }
            values.append(value)
            skipTrivia(in: content, index: &index)
            if index < content.endIndex {
                guard content[index] == "," else {
                    throw CodexNotifySettingsError.unsupportedExistingNotify
                }
                index = content.index(after: index)
            }
        }
        return values
    }

    private static func skipTrivia(
        in content: Substring,
        index: inout Substring.Index
    ) {
        while index < content.endIndex {
            if content[index].isWhitespace {
                index = content.index(after: index)
            } else if content[index] == "#" {
                index = content[index...].firstIndex(of: "\n") ?? content.endIndex
            } else {
                return
            }
        }
    }

    private static func tomlString(_ value: String) -> String {
        var result = "\""
        for character in value {
            switch character {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default: result.append(character)
            }
        }
        result.append("\"")
        return result
    }
}
