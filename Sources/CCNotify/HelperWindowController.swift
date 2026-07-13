import AppKit
import CCNotifyCore
import SwiftUI

@MainActor
final class HelperWindowController: NSWindowController {
    init(
        mobileNotificationService: MobileNotificationService,
        providerSnapshots: @escaping @MainActor () -> [ProviderAdapterSnapshot],
        isLaunchAtLoginEnabled: @escaping @MainActor () -> Bool,
        installProvider: @escaping @MainActor (AgentProvider) -> Bool,
        removeProvider: @escaping @MainActor (AgentProvider) -> Bool,
        toggleLaunchAtLogin: @escaping @MainActor () -> Bool,
        showTestBanner: @escaping @MainActor () -> Void
    ) {
        let view = HelperView(
            mobileNotificationService: mobileNotificationService,
            providers: providerSnapshots(),
            launchAtLoginEnabled: isLaunchAtLoginEnabled(),
            installProvider: installProvider,
            removeProvider: removeProvider,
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
    @ObservedObject var mobileNotificationService: MobileNotificationService
    @State private var providers: [ProviderAdapterSnapshot]
    @State private var launchAtLoginEnabled: Bool
    @State private var pairingCode = ""

    let installProvider: @MainActor (AgentProvider) -> Bool
    let removeProvider: @MainActor (AgentProvider) -> Bool
    let toggleLaunchAtLogin: @MainActor () -> Bool
    let showTestBanner: @MainActor () -> Void

    init(
        mobileNotificationService: MobileNotificationService,
        providers: [ProviderAdapterSnapshot],
        launchAtLoginEnabled: Bool,
        installProvider: @escaping @MainActor (AgentProvider) -> Bool,
        removeProvider: @escaping @MainActor (AgentProvider) -> Bool,
        toggleLaunchAtLogin: @escaping @MainActor () -> Bool,
        showTestBanner: @escaping @MainActor () -> Void
    ) {
        self.mobileNotificationService = mobileNotificationService
        _providers = State(initialValue: providers)
        _launchAtLoginEnabled = State(initialValue: launchAtLoginEnabled)
        self.installProvider = installProvider
        self.removeProvider = removeProvider
        self.toggleLaunchAtLogin = toggleLaunchAtLogin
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
                Text("CCNotify Helper")
                    .font(.title2.weight(.semibold))
                Text("Connect your agent CLIs safely in one place.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var setupCard: some View {
        GroupBox("Setup") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(providers.enumerated()), id: \.element.id) { index, provider in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(provider.descriptor.displayName)
                            Text(provider.descriptor.capabilityLevel.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Label(
                            provider.isInstalled ? "Installed" : "Not installed",
                            systemImage: provider.isInstalled ? "checkmark.circle.fill" : "circle"
                        )
                        .foregroundStyle(provider.isInstalled ? .green : .secondary)
                        Button(provider.isInstalled ? "Repair" : "Install") {
                            let installed = installProvider(provider.id)
                            providers[index] = ProviderAdapterSnapshot(
                                descriptor: provider.descriptor,
                                isInstalled: installed
                            )
                        }
                        Button("Remove") {
                            if removeProvider(provider.id) {
                                providers[index] = ProviderAdapterSnapshot(
                                    descriptor: provider.descriptor,
                                    isInstalled: false
                                )
                            }
                        }
                        .disabled(!provider.isInstalled)
                    }
                }
                statusRow(
                    label: "Launch at login",
                    enabled: launchAtLoginEnabled,
                    enabledText: "Enabled",
                    disabledText: "Disabled"
                )

                HStack {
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
            title: "How CLI adapters work",
            symbol: "link",
            text: "Each adapter uses the CLI's official local hook or plugin mechanism and converts only safe metadata into one common event. Existing settings and third-party hooks are preserved."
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
            text: "CCNotify never reads agent transcripts, prompts, source files, or credentials. Mobile alerts send only a project name, generic event type, safe message, and timestamp through the encrypted relay. Push subscriptions are encrypted before storage, and the relay token stays in your Mac Keychain."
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
