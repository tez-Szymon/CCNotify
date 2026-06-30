import AppKit
import Foundation

@MainActor
final class TerminalController {
    private let terminalBundleIdentifier = "com.apple.Terminal"

    func isTargetActive(tty: String?) -> Bool {
        guard
            let tty,
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier == terminalBundleIdentifier,
            let selectedTTY = selectedTTYOfFrontWindow()
        else {
            return false
        }
        return selectedTTY == tty
    }

    @discardableResult
    func focus(tty: String?) -> Bool {
        guard let tty else {
            if let terminal = NSRunningApplication.runningApplications(withBundleIdentifier: terminalBundleIdentifier).first {
                return terminal.activate()
            }
            let url = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return true
        }

        let escapedTTY = appleScriptString(tty)
        let source = """
        tell application "Terminal"
            if not running then return "missing"
            repeat with terminalWindow in windows
                repeat with terminalTab in tabs of terminalWindow
                    if tty of terminalTab is "\(escapedTTY)" then
                        set selected tab of terminalWindow to terminalTab
                        set miniaturized of terminalWindow to false
                        set frontmost of terminalWindow to true
                        activate
                        return "ok"
                    end if
                end repeat
            end repeat
            activate
            return "not-found"
        end tell
        """

        return execute(source) == "ok"
    }

    private func selectedTTYOfFrontWindow() -> String? {
        let source = """
        tell application "Terminal"
            if not running then return ""
            if (count of windows) is 0 then return ""
            return tty of selected tab of front window
        end tell
        """
        let result = execute(source)
        return result?.isEmpty == false ? result : nil
    }

    private func execute(_ source: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard error == nil else { return nil }
        return result?.stringValue
    }

    private func appleScriptString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
