import AppKit
import SwiftUI

@MainActor
final class HelperWindowController: NSWindowController {
    init(
        isHookInstalled: @escaping @MainActor () -> Bool,
        isLaunchAtLoginEnabled: @escaping @MainActor () -> Bool,
        installHook: @escaping @MainActor () -> Bool,
        removeHook: @escaping @MainActor () -> Bool,
        toggleLaunchAtLogin: @escaping @MainActor () -> Bool,
        showTestBanner: @escaping @MainActor () -> Void
    ) {
        let view = HelperView(
            hookInstalled: isHookInstalled(),
            launchAtLoginEnabled: isLaunchAtLoginEnabled(),
            installHook: installHook,
            removeHook: removeHook,
            toggleLaunchAtLogin: toggleLaunchAtLogin,
            showTestBanner: showTestBanner
        )
        let hostingController = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "CCNotify Helper"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 620, height: 650))
        window.minSize = NSSize(width: 560, height: 560)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

@MainActor
private struct HelperView: View {
    @State private var hookInstalled: Bool
    @State private var launchAtLoginEnabled: Bool

    let installHook: @MainActor () -> Bool
    let removeHook: @MainActor () -> Bool
    let toggleLaunchAtLogin: @MainActor () -> Bool
    let showTestBanner: @MainActor () -> Void

    init(
        hookInstalled: Bool,
        launchAtLoginEnabled: Bool,
        installHook: @escaping @MainActor () -> Bool,
        removeHook: @escaping @MainActor () -> Bool,
        toggleLaunchAtLogin: @escaping @MainActor () -> Bool,
        showTestBanner: @escaping @MainActor () -> Void
    ) {
        _hookInstalled = State(initialValue: hookInstalled)
        _launchAtLoginEnabled = State(initialValue: launchAtLoginEnabled)
        self.installHook = installHook
        self.removeHook = removeHook
        self.toggleLaunchAtLogin = toggleLaunchAtLogin
        self.showTestBanner = showTestBanner
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                setupCard
                explanationCard
                privacyCard
                terminalCard
            }
            .padding(24)
        }
        .frame(minWidth: 560, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text("CCNotify Helper")
                    .font(.title2.weight(.semibold))
                Text("Everything you need to connect Claude Code safely.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var setupCard: some View {
        GroupBox("Setup") {
            VStack(alignment: .leading, spacing: 12) {
                statusRow(
                    label: "Claude Code hook",
                    enabled: hookInstalled,
                    enabledText: "Installed",
                    disabledText: "Not installed"
                )
                statusRow(
                    label: "Launch at login",
                    enabled: launchAtLoginEnabled,
                    enabledText: "Enabled",
                    disabledText: "Disabled"
                )

                HStack {
                    Button(hookInstalled ? "Repair Hook" : "Install Hook") {
                        hookInstalled = installHook()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Remove Hook") {
                        if removeHook() { hookInstalled = false }
                    }
                    .disabled(!hookInstalled)

                    Button(launchAtLoginEnabled ? "Disable Launch at Login" : "Enable Launch at Login") {
                        launchAtLoginEnabled = toggleLaunchAtLogin()
                    }
                }

                Button("Show Test Banner") { showTestBanner() }
            }
            .padding(.top, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var explanationCard: some View {
        infoCard(
            title: "What are Claude Code hooks?",
            symbol: "link",
            text: "Hooks are local commands that Claude Code runs when specific events occur. CCNotify installs two notification hooks: one when Claude needs permission and one when Claude has finished and is waiting for your next prompt. Existing Claude Code settings and hooks are preserved."
        )
    }

    private var privacyCard: some View {
        infoCard(
            title: "Privacy",
            symbol: "hand.raised.fill",
            text: "Everything stays on your Mac. CCNotify receives only the session identifier, project directory, notification type, notification message, and Terminal TTY. It does not read your Claude transcript, prompts, source files, or credentials."
        )
    }

    private var terminalCard: some View {
        infoCard(
            title: "Why Terminal access is required",
            symbol: "terminal.fill",
            text: "macOS asks for Automation permission so CCNotify can select the exact Terminal window and tab when you click a banner. A banner is suppressed only when that exact tab is already active. You can review this permission in System Settings → Privacy & Security → Automation."
        )
    }

    private func statusRow(
        label: String,
        enabled: Bool,
        enabledText: String,
        disabledText: String
    ) -> some View {
        HStack {
            Text(label)
            Spacer()
            Label(enabled ? enabledText : disabledText, systemImage: enabled ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(enabled ? .green : .secondary)
        }
    }

    private func infoCard(title: String, symbol: String, text: String) -> some View {
        GroupBox {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline)
                    Text(text)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }
}
