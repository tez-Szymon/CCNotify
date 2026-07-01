import AppKit
import SwiftUI

@MainActor
final class HelperWindowController: NSWindowController {
    init(
        mobileNotificationService: MobileNotificationService,
        isHookInstalled: @escaping @MainActor () -> Bool,
        permissionActionsEnabled: @escaping @MainActor () -> Bool,
        isLaunchAtLoginEnabled: @escaping @MainActor () -> Bool,
        installHook: @escaping @MainActor () -> Bool,
        removeHook: @escaping @MainActor () -> Bool,
        toggleLaunchAtLogin: @escaping @MainActor () -> Bool,
        setPermissionActionsEnabled: @escaping @MainActor (Bool) -> Bool,
        showTestBanner: @escaping @MainActor () -> Void
    ) {
        let view = HelperView(
            mobileNotificationService: mobileNotificationService,
            hookInstalled: isHookInstalled(),
            permissionActionsEnabled: permissionActionsEnabled(),
            launchAtLoginEnabled: isLaunchAtLoginEnabled(),
            installHook: installHook,
            removeHook: removeHook,
            toggleLaunchAtLogin: toggleLaunchAtLogin,
            setPermissionActionsEnabled: setPermissionActionsEnabled,
            showTestBanner: showTestBanner
        )
        let hostingController = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "CCNotify Settings"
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
    @ObservedObject var mobileNotificationService: MobileNotificationService
    @State private var hookInstalled: Bool
    @State private var permissionActionsEnabled: Bool
    @State private var launchAtLoginEnabled: Bool
    @State private var pairingCode = ""

    let installHook: @MainActor () -> Bool
    let removeHook: @MainActor () -> Bool
    let toggleLaunchAtLogin: @MainActor () -> Bool
    let setPermissionActionsEnabled: @MainActor (Bool) -> Bool
    let showTestBanner: @MainActor () -> Void

    init(
        mobileNotificationService: MobileNotificationService,
        hookInstalled: Bool,
        permissionActionsEnabled: Bool,
        launchAtLoginEnabled: Bool,
        installHook: @escaping @MainActor () -> Bool,
        removeHook: @escaping @MainActor () -> Bool,
        toggleLaunchAtLogin: @escaping @MainActor () -> Bool,
        setPermissionActionsEnabled: @escaping @MainActor (Bool) -> Bool,
        showTestBanner: @escaping @MainActor () -> Void
    ) {
        self.mobileNotificationService = mobileNotificationService
        _hookInstalled = State(initialValue: hookInstalled)
        _permissionActionsEnabled = State(initialValue: permissionActionsEnabled)
        _launchAtLoginEnabled = State(initialValue: launchAtLoginEnabled)
        self.installHook = installHook
        self.removeHook = removeHook
        self.toggleLaunchAtLogin = toggleLaunchAtLogin
        self.setPermissionActionsEnabled = setPermissionActionsEnabled
        self.showTestBanner = showTestBanner
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                setupCard
                mobileNotificationsCard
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
                Text("CCNotify Settings")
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
                        if removeHook() {
                            hookInstalled = false
                            permissionActionsEnabled = false
                        }
                    }
                    .disabled(!hookInstalled)

                    Button(launchAtLoginEnabled ? "Disable Launch at Login" : "Enable Launch at Login") {
                        launchAtLoginEnabled = toggleLaunchAtLogin()
                    }
                }

                Toggle("Allow or deny Claude Code requests from banners", isOn: Binding(
                    get: { permissionActionsEnabled },
                    set: { requestedValue in
                        permissionActionsEnabled = setPermissionActionsEnabled(requestedValue)
                        hookInstalled = true
                    }
                ))
                .disabled(!hookInstalled)

                Text(permissionActionsEnabled
                    ? "Permission prompts are handled by CCNotify. Open Terminal hands the decision back to Claude Code."
                    : "Permission prompts remain in Claude Code; CCNotify only notifies you and opens the terminal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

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
            text: "Hooks are local commands that Claude Code runs when specific events occur. CCNotify can either notify you about permission prompts or let you answer them directly from a banner. It also notifies you when Claude has finished and is waiting for your next prompt. Existing Claude Code settings and hooks are preserved."
        )
    }

    private var mobileNotificationsCard: some View {
        GroupBox("Mobile notifications") {
            VStack(alignment: .leading, spacing: 12) {
                statusRow(
                    label: "iPhone companion",
                    enabled: mobileNotificationService.isPaired,
                    enabledText: "Paired",
                    disabledText: "Not paired"
                )

                if mobileNotificationService.isPaired {
                    Toggle(
                        "Send after this Mac has been idle for 15 seconds",
                        isOn: $mobileNotificationService.enabled
                    )
                    HStack {
                        Button("Send Mobile Test") {
                            Task { await mobileNotificationService.sendTest() }
                        }
                        .disabled(mobileNotificationService.isWorking)
                        Button("Disconnect iPhone") {
                            mobileNotificationService.unpair()
                        }
                    }
                } else {
                    Text("Open the CCNotify companion on your iPhone and enter its one-time pairing code here.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        TextField("ABCD 2345", text: $pairingCode)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .monospaced))
                            .onChange(of: pairingCode) { value in
                                pairingCode = String(
                                    value.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8)
                                )
                            }
                        Button("Pair iPhone") {
                            Task { await mobileNotificationService.pair(code: pairingCode) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(pairingCode.count != 8 || mobileNotificationService.isWorking)
                    }
                }

                if let status = mobileNotificationService.statusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Relay: \(mobileNotificationService.relayURL.absoluteString)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
            }
            .padding(.top, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var privacyCard: some View {
        infoCard(
            title: "Privacy",
            symbol: "hand.raised.fill",
            text: "CCNotify never reads your Claude transcript, prompts, source files, or credentials. Mobile alerts send only a project name, generic event type, and timestamp through the encrypted relay. Push subscriptions are encrypted before storage, and the relay token stays in your Mac Keychain."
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
