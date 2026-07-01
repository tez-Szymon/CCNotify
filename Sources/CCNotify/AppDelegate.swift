import AppKit
import CCNotifyCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let terminalController = TerminalController()
    private lazy var bannerController = BannerController(
        terminalController: terminalController,
        onResolved: { [weak self] event in self?.mobileNotificationService.resolve(event) }
    )
    private let hookInstaller = HookInstaller()
    private let mobileNotificationService = MobileNotificationService()
    private lazy var helperWindowController = HelperWindowController(
        mobileNotificationService: mobileNotificationService,
        isHookInstalled: { [weak self] in self?.hookInstaller.isInstalled() ?? false },
        permissionActionsEnabled: { [weak self] in self?.hookInstaller.permissionActionsEnabled() ?? false },
        isLaunchAtLoginEnabled: { SMAppService.mainApp.status == .enabled },
        installHook: { [weak self] in self?.performInstallHook() ?? false },
        removeHook: { [weak self] in self?.performUninstallHook() ?? false },
        toggleLaunchAtLogin: { [weak self] in self?.performToggleLaunchAtLogin() ?? false },
        setPermissionActionsEnabled: { [weak self] enabled in
            self?.performSetPermissionActionsEnabled(enabled) ?? false
        },
        showTestBanner: { [weak self] in self?.bannerController.showTestBanner() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        terminateOtherInstances()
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

        // Older CCNotify installations used Notification/permission_prompt.
        // Ignore those events because PermissionRequest now provides the same
        // notification together with the actionable approval response.
        if event.notificationType == "permission_prompt", hookInstaller.permissionActionsEnabled() {
            return
        }

        let displayed = bannerController.receive(event)
        if displayed, !event.isPermissionRequest {
            mobileNotificationService.handle(event)
        }
    }

    private func terminateOtherInstances() {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return }
        for application in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        where application.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            application.terminate()
        }
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bell.badge", accessibilityDescription: "CCNotify")
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let status = NSMenuItem(
            title: hookInstaller.isInstalled() ? "Claude Code hook: installed" : "Claude Code hook: not installed",
            action: nil,
            keyEquivalent: ""
        )
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Install Hook", action: #selector(installHook), keyEquivalent: "")
        menu.addItem(withTitle: "Remove Hook", action: #selector(uninstallHook), keyEquivalent: "")
        menu.addItem(withTitle: "Show Test Banner", action: #selector(showTestBanner), keyEquivalent: "")
        let testApproval = NSMenuItem(
            title: "Show Test Approval",
            action: #selector(showTestApproval),
            keyEquivalent: ""
        )
        testApproval.isEnabled = hookInstaller.permissionActionsEnabled()
        menu.addItem(testApproval)
        menu.addItem(.separator())

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: "?")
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
            try hookInstaller.install(
                executablePath: Bundle.main.executableURL!.path,
                permissionActionsEnabled: hookInstaller.permissionActionsEnabled()
            )
            refreshMenu()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    private func performSetPermissionActionsEnabled(_ enabled: Bool) -> Bool {
        do {
            try hookInstaller.install(
                executablePath: Bundle.main.executableURL!.path,
                permissionActionsEnabled: enabled
            )
            refreshMenu()
            return hookInstaller.permissionActionsEnabled()
        } catch {
            showError(error)
            return hookInstaller.permissionActionsEnabled()
        }
    }

    @objc private func uninstallHook() {
        _ = performUninstallHook()
    }

    @discardableResult
    private func performUninstallHook() -> Bool {
        do {
            try hookInstaller.uninstall()
            refreshMenu()
            return true
        } catch {
            showError(error)
            return false
        }
    }

    @objc private func showTestBanner() {
        bannerController.showTestBanner()
    }

    @objc private func showTestApproval() {
        bannerController.showTestApproval()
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

    @objc private func showSettings() {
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
