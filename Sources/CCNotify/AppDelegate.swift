import AppKit
import CCNotifyCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let terminalController = TerminalController()
    private lazy var bannerController = BannerController(terminalController: terminalController)
    private let providerRegistry = ProviderRegistry.macOS()
    private let mobileNotificationService = MobileNotificationService()
    private lazy var helperWindowController = HelperWindowController(
        mobileNotificationService: mobileNotificationService,
        providerSnapshots: { [weak self] in self?.providerRegistry.snapshots ?? [] },
        isLaunchAtLoginEnabled: { SMAppService.mainApp.status == .enabled },
        installProvider: { [weak self] provider in self?.performInstall(provider) ?? false },
        removeProvider: { [weak self] provider in self?.performUninstall(provider) ?? false },
        toggleLaunchAtLogin: { [weak self] in self?.performToggleLaunchAtLogin() ?? false },
        showTestBanner: { [weak self] in self?.bannerController.showTestBanner() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureStatusItem()
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(receiveHookNotification(_:)),
            name: .ccNotifyHookEvent,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func receiveHookNotification(_ notification: Notification) {
        guard
            let userInfo = notification.userInfo,
            let propertyList = userInfo as? [String: Any],
            let event = HookEvent(propertyList: propertyList)
        else { return }
        bannerController.receive(event)
        mobileNotificationService.handle(event)
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bell.badge", accessibilityDescription: "CCNotify")
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let status = NSMenuItem(
            title: adapterSummary,
            action: nil,
            keyEquivalent: ""
        )
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Install All Adapters", action: #selector(installHook), keyEquivalent: "")
        menu.addItem(withTitle: "Remove All Adapters", action: #selector(uninstallHook), keyEquivalent: "")
        menu.addItem(withTitle: "Show Test Banner", action: #selector(showTestBanner), keyEquivalent: "")
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Helper…", action: #selector(showHelper), keyEquivalent: "?")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit CCNotify", action: #selector(quit), keyEquivalent: "q")

        for item in menu.items where item.action != nil { item.target = self }
        return menu
    }

    private func refreshMenu() {
        statusItem.menu = makeMenu()
    }

    @objc private func installHook() {
        _ = performInstallHook()
    }

    @discardableResult
    private func performInstallHook() -> Bool {
        do {
            try providerRegistry.installAll(executablePath: Bundle.main.executableURL!.path)
            refreshMenu()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    @objc private func uninstallHook() {
        _ = performUninstallHook()
    }

    @discardableResult
    private func performUninstallHook() -> Bool {
        do {
            try providerRegistry.uninstallAll()
            refreshMenu()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    private func performInstall(_ provider: AgentProvider) -> Bool {
        do {
            try providerRegistry.install(provider, executablePath: Bundle.main.executableURL!.path)
            refreshMenu()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    private func performUninstall(_ provider: AgentProvider) -> Bool {
        do {
            try providerRegistry.uninstall(provider)
            refreshMenu()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    private var adapterSummary: String {
        let snapshots = providerRegistry.snapshots
        let installed = snapshots.count { $0.isInstalled }
        return "CLI adapters: \(installed) of \(snapshots.count) installed"
    }

    @objc private func showTestBanner() {
        bannerController.showTestBanner()
    }

    @objc private func toggleLaunchAtLogin() {
        _ = performToggleLaunchAtLogin()
    }

    @discardableResult
    private func performToggleLaunchAtLogin() -> Bool {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            refreshMenu()
            return SMAppService.mainApp.status == .enabled
        } catch {
            showError(error)
            return SMAppService.mainApp.status == .enabled
        }
    }

    @objc private func showHelper() {
        helperWindowController.present()
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "CCNotify"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
