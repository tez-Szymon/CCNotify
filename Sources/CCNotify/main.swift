import AppKit
import CCNotifyCore
import Foundation

if CommandLine.arguments.contains("--hook") {
    HookCommand.run()
} else if CommandLine.arguments.contains("--install-hook") {
    do {
        try ProviderRegistry.macOS().installAll(executablePath: Bundle.main.executableURL!.path)
        print("The CCNotify CLI adapters have been installed.")
        exit(EXIT_SUCCESS)
    } catch {
        fputs("Failed to install the hook: \(error.localizedDescription)\n", stderr)
        exit(EXIT_FAILURE)
    }
} else if CommandLine.arguments.contains("--uninstall-hook") {
    do {
        try ProviderRegistry.macOS().uninstallAll()
        print("The CCNotify CLI adapters have been removed.")
        exit(EXIT_SUCCESS)
    } catch {
        fputs("Failed to remove the hook: \(error.localizedDescription)\n", stderr)
        exit(EXIT_FAILURE)
    }
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
}
