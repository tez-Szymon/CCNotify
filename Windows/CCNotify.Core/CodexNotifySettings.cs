using System.Text;
using System.Text.Json;

namespace CCNotify.Core;

public static class CodexNotifySettings
{
    public const string BeginMarker = "# ccnotify:notify:v1:begin";
    public const string EndMarker = "# ccnotify:notify:v1:end";
    private const string PreviousPrefix = "# ccnotify:previous:";

    public static string Install(string? input, string executablePath)
        => Install(input, previousCommand => WindowsCommand(executablePath, previousCommand));

    public static string InstallWsl(string? input, string bridgePath)
        => Install(input, previousCommand => WslCommand(bridgePath, previousCommand));

    private static string Install(
        string? input,
        Func<string[]?, IReadOnlyList<string>> createCommand)
    {
        var configuration = input ?? "";
        if (configuration.Contains(BeginMarker, StringComparison.Ordinal) ||
            configuration.Contains(EndMarker, StringComparison.Ordinal))
            configuration = Uninstall(configuration);

        var assignment = TopLevelNotifyAssignment(configuration);
        var previous = assignment is null
            ? ""
            : configuration.Substring(assignment.Value.Start, assignment.Value.Length);
        string[]? previousCommand = null;
        if (assignment is not null)
        {
            previousCommand = ParseNotifyCommand(previous);
            configuration = configuration.Remove(assignment.Value.Start, assignment.Value.Length);
        }

        var command = createCommand(previousCommand);
        var previousEncoded = Convert.ToBase64String(Encoding.UTF8.GetBytes(previous));
        var notify = $"notify = [{string.Join(", ", command.Select(TomlString))}]";
        var block = $"{BeginMarker}\n{PreviousPrefix}{previousEncoded}\n{notify}\n{EndMarker}\n";
        if (assignment is not null)
            return configuration.Insert(assignment.Value.Start, block);
        var section = FirstSectionIndex(configuration) ?? configuration.Length;
        var head = configuration[..section];
        if (head.Length > 0 && !head.EndsWith('\n')) head += "\n";
        return head + block + configuration[section..];
    }

    private static IReadOnlyList<string> WindowsCommand(string executablePath, string[]? previousCommand)
    {
        var command = new List<string>
        {
            executablePath, "--hook", "--provider", "codex",
            "--payload-argument", "--source", "ccnotify"
        };
        if (previousCommand is { Length: > 0 })
        {
            var encoded = Convert.ToBase64String(JsonSerializer.SerializeToUtf8Bytes(previousCommand));
            command.AddRange(["--forward-notify", encoded]);
        }
        return command;
    }

    private static IReadOnlyList<string> WslCommand(string bridgePath, string[]? previousCommand)
    {
        if (previousCommand is not { Length: > 0 })
            return [bridgePath, "--provider", "codex", "--payload-argument"];

        var forward = string.Join(" ", previousCommand.Select(PosixQuote));
        var script = $"{PosixQuote(bridgePath)} --provider codex --payload-argument \"$1\" " +
                     $">/dev/null 2>&1 || true; {forward} \"$1\" >/dev/null 2>&1 || true";
        return ["sh", "-c", script, "ccnotify-codex"];
    }

    public static string Uninstall(string? input)
    {
        var configuration = input ?? "";
        var begin = configuration.IndexOf(BeginMarker, StringComparison.Ordinal);
        var end = configuration.IndexOf(EndMarker, Math.Max(0, begin), StringComparison.Ordinal);
        if (begin < 0 && end < 0) return configuration;
        if (begin < 0 || end < 0) throw new InvalidDataException("The CCNotify block in Codex config is incomplete.");
        var blockEnd = end + EndMarker.Length;
        var block = configuration[begin..blockEnd];
        var previousLine = block.Split('\n').FirstOrDefault(line => line.StartsWith(PreviousPrefix, StringComparison.Ordinal))
            ?? throw new InvalidDataException("The CCNotify block has no restore data.");
        string previous;
        try
        {
            previous = Encoding.UTF8.GetString(Convert.FromBase64String(previousLine[PreviousPrefix.Length..]));
        }
        catch (FormatException error) { throw new InvalidDataException("The CCNotify restore data is invalid.", error); }
        if (blockEnd < configuration.Length && configuration[blockEnd] == '\n') blockEnd++;
        return configuration[..begin] + previous + configuration[blockEnd..];
    }

    public static bool IsInstalled(string? configuration)
        => configuration?.Contains(BeginMarker, StringComparison.Ordinal) == true &&
           configuration.Contains(EndMarker, StringComparison.Ordinal) &&
           (configuration.Contains("\"--provider\", \"codex\"", StringComparison.Ordinal) ||
            configuration.Contains("--provider codex", StringComparison.Ordinal));

    private static (int Start, int Length)? TopLevelNotifyAssignment(string configuration)
    {
        var limit = FirstSectionIndex(configuration) ?? configuration.Length;
        var lineStart = 0;
        while (lineStart < limit)
        {
            var lineEnd = configuration.IndexOf('\n', lineStart, limit - lineStart);
            if (lineEnd < 0) lineEnd = limit;
            var line = configuration[lineStart..lineEnd];
            var offset = 0;
            while (offset < line.Length && line[offset] is ' ' or '\t') offset++;
            if (line.AsSpan(offset).StartsWith("notify", StringComparison.Ordinal))
            {
                var value = offset + "notify".Length;
                while (value < line.Length && line[value] is ' ' or '\t') value++;
                if (value < line.Length && line[value] == '=')
                    return NotifyAssignmentRange(configuration, lineStart, lineStart + value + 1, limit);
            }
            lineStart = lineEnd < limit ? lineEnd + 1 : limit;
        }
        return null;
    }

    private static (int Start, int Length) NotifyAssignmentRange(
        string configuration, int lineStart, int valueStart, int limit)
    {
        var index = valueStart;
        while (index < limit && char.IsWhiteSpace(configuration[index])) index++;
        if (index >= limit || configuration[index] != '[')
            throw new InvalidDataException("The existing Codex notify command uses unsupported TOML syntax.");
        var depth = 0;
        char? quote = null;
        var escaped = false;
        var comment = false;
        for (; index < limit; index++)
        {
            var character = configuration[index];
            if (comment)
            {
                if (character == '\n') comment = false;
            }
            else if (quote is { } active)
            {
                if (active == '"' && escaped) escaped = false;
                else if (active == '"' && character == '\\') escaped = true;
                else if (character == active) quote = null;
            }
            else
            {
                switch (character)
                {
                    case '"' or '\'': quote = character; break;
                    case '#': comment = true; break;
                    case '[': depth++; break;
                    case ']':
                        depth--;
                        if (depth == 0)
                        {
                            var end = configuration.IndexOf('\n', index);
                            end = end < 0 || end >= limit ? index + 1 : end + 1;
                            return (lineStart, end - lineStart);
                        }
                        break;
                }
            }
        }
        throw new InvalidDataException("The existing Codex notify command uses unsupported TOML syntax.");
    }

    private static string[] ParseNotifyCommand(string assignment)
    {
        var open = assignment.IndexOf('[');
        var close = assignment.LastIndexOf(']');
        if (open < 0 || close <= open) throw new InvalidDataException("Unsupported Codex notify command.");
        var content = assignment[(open + 1)..close];
        var values = new List<string>();
        var index = 0;
        while (index < content.Length)
        {
            SkipTrivia(content, ref index);
            if (index >= content.Length) break;
            var quote = content[index++];
            if (quote is not ('"' or '\'')) throw new InvalidDataException("Unsupported Codex notify command.");
            var value = new StringBuilder();
            var closed = false;
            while (index < content.Length)
            {
                var character = content[index++];
                if (character == quote) { closed = true; break; }
                if (quote == '"' && character == '\\')
                {
                    if (index >= content.Length) throw new InvalidDataException("Unsupported Codex notify escape.");
                    value.Append(content[index++] switch
                    {
                        '"' => '"', '\\' => '\\', 'b' => '\b', 't' => '\t',
                        'n' => '\n', 'f' => '\f', 'r' => '\r',
                        _ => throw new InvalidDataException("Unsupported Codex notify escape.")
                    });
                }
                else value.Append(character);
            }
            if (!closed) throw new InvalidDataException("Unsupported Codex notify command.");
            values.Add(value.ToString());
            SkipTrivia(content, ref index);
            if (index < content.Length)
            {
                if (content[index] != ',') throw new InvalidDataException("Unsupported Codex notify command.");
                index++;
            }
        }
        return values.ToArray();
    }

    private static void SkipTrivia(string content, ref int index)
    {
        while (index < content.Length)
        {
            if (char.IsWhiteSpace(content[index])) index++;
            else if (content[index] == '#')
            {
                var newline = content.IndexOf('\n', index);
                index = newline < 0 ? content.Length : newline + 1;
            }
            else return;
        }
    }

    private static int? FirstSectionIndex(string configuration)
    {
        var index = 0;
        while (index < configuration.Length)
        {
            var lineEnd = configuration.IndexOf('\n', index);
            if (lineEnd < 0) lineEnd = configuration.Length;
            if (configuration[index..lineEnd].TrimStart().StartsWith("[", StringComparison.Ordinal)) return index;
            index = lineEnd < configuration.Length ? lineEnd + 1 : configuration.Length;
        }
        return null;
    }

    private static string TomlString(string value)
    {
        var result = new StringBuilder("\"");
        foreach (var character in value)
            result.Append(character switch
            {
                '\\' => "\\\\", '"' => "\\\"", '\n' => "\\n", '\r' => "\\r", '\t' => "\\t",
                _ => character.ToString()
            });
        return result.Append('"').ToString();
    }

    private static string PosixQuote(string value)
        => "'" + value.Replace("'", "'\"'\"'", StringComparison.Ordinal) + "'";
}
