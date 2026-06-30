import Darwin
import Foundation

public enum TTYDetector {
    public static func controllingTTY(parentPID: pid_t = getppid()) -> String? {
        var pid = parentPID

        for _ in 0..<8 where pid > 1 {
            let tty = processOutput(arguments: ["-o", "tty=", "-p", String(pid)])
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if !tty.isEmpty, tty != "??", tty != "?" {
                return tty.hasPrefix("/dev/") ? tty : "/dev/\(tty)"
            }

            let parent = processOutput(arguments: ["-o", "ppid=", "-p", String(pid)])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let nextPID = pid_t(parent), nextPID != pid else { break }
            pid = nextPID
        }

        return nil
    }

    private static func processOutput(arguments: [String]) -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
