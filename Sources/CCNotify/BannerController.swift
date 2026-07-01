import AppKit
import CCNotifyCore
import Foundation

@MainActor
final class BannerController: NSObject {
    private let terminalController: TerminalController
    private let onResolved: (HookEvent) -> Void
    private var queue: [HookEvent] = []
    private var panel: NSPanel?
    private var currentEvent: HookEvent?
    private var targetMonitor: Timer?

    init(terminalController: TerminalController, onResolved: @escaping (HookEvent) -> Void = { _ in }) {
        self.terminalController = terminalController
        self.onResolved = onResolved
    }

    @discardableResult
    func receive(_ event: HookEvent) -> Bool {
        guard event.isPermissionRequest || !terminalController.isTargetActive(tty: event.tty) else { return false }

        if event.isPermissionRequest {
            if let currentEvent, !currentEvent.isPermissionRequest {
                queue.insert(currentEvent, at: 0)
                dismissCurrent(showNext: false, resolved: false)
            }
            let insertionIndex = queue.firstIndex(where: { !$0.isPermissionRequest }) ?? queue.endIndex
            queue.insert(event, at: insertionIndex)
        } else {
            let superseded = queue.filter { !$0.isPermissionRequest && $0.sessionID == event.sessionID }
            superseded.forEach(onResolved)
            queue.removeAll { !$0.isPermissionRequest && $0.sessionID == event.sessionID }
            if currentEvent?.isPermissionRequest == false && currentEvent?.sessionID == event.sessionID {
                dismissCurrent(showNext: false)
            }
            queue.append(event)
        }
        showNextIfNeeded()
        return true
    }

    func showTestBanner() {
        receive(HookEvent(
            sessionID: "test-session",
            workingDirectory: FileManager.default.currentDirectoryPath,
            notificationType: "permission_prompt",
            message: "This is a test notification from CCNotify.",
            tty: nil
        ))
    }

    func showTestApproval() {
        receive(HookEvent(
            sessionID: "test-permission-session",
            workingDirectory: FileManager.default.currentDirectoryPath,
            notificationType: "permission_request",
            message: "Claude wants to run a command",
            toolName: "Bash",
            toolDetails: "npm run build",
            tty: nil
        ))
    }

    private func showNextIfNeeded() {
        guard panel == nil, !queue.isEmpty else { return }
        let event = queue.removeFirst()
        currentEvent = event

        let bannerView = BannerView(event: event)
        bannerView.onOpen = { [weak self] in self?.openCurrent() }
        bannerView.onDismiss = { [weak self] in
            if event.isPermissionRequest {
                self?.respond(to: event, decision: "deny")
            } else {
                self?.dismissCurrent(showNext: true)
            }
        }
        bannerView.onAllow = { [weak self] in self?.respond(to: event, decision: "allow") }
        bannerView.onDeny = { [weak self] in self?.respond(to: event, decision: "deny") }

        let size = event.isPermissionRequest
            ? NSSize(width: 440, height: 184)
            : NSSize(width: 390, height: 116)
        bannerView.frame = NSRect(origin: .zero, size: size)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.contentView = bannerView
        panel.setContentSize(size)
        panel.setFrameOrigin(origin(for: size))
        panel.orderFrontRegardless()
        self.panel = panel
        startTargetMonitorIfNeeded(for: event)
    }

    private func origin(for size: NSSize) -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return .zero }
        return NSPoint(x: frame.maxX - size.width - 18, y: frame.maxY - size.height - 18)
    }

    private func openCurrent() {
        guard let event = currentEvent else { return }
        _ = terminalController.focus(tty: event.tty)
        if event.isPermissionRequest {
            respond(to: event, decision: "fallback")
        } else {
            dismissCurrent(showNext: true)
        }
    }

    private func respond(to event: HookEvent, decision: String) {
        DistributedNotificationCenter.default().postNotificationName(
            .ccNotifyPermissionDecision,
            object: event.id.uuidString,
            userInfo: ["decision": decision],
            deliverImmediately: true
        )
        dismissCurrent(showNext: true)
    }

    private func dismissCurrent(showNext: Bool, resolved: Bool = true) {
        targetMonitor?.invalidate()
        targetMonitor = nil
        if resolved, let currentEvent, !currentEvent.isPermissionRequest {
            onResolved(currentEvent)
        }
        panel?.orderOut(nil)
        panel = nil
        currentEvent = nil
        if showNext { showNextIfNeeded() }
    }

    private func startTargetMonitorIfNeeded(for event: HookEvent) {
        guard !event.isPermissionRequest else { return }
        targetMonitor?.invalidate()
        targetMonitor = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.currentEvent?.id == event.id else { return }
                if self.terminalController.isTargetActive(tty: event.tty) {
                    self.dismissCurrent(showNext: true)
                }
            }
        }
    }
}

@MainActor
private final class BannerView: NSVisualEffectView {
    var onOpen: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onAllow: (() -> Void)?
    var onDeny: (() -> Void)?

    init(event: HookEvent) {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.masksToBounds = true

        let icon = NSImageView(image: NSImage(systemSymbolName: "bell.badge.fill", accessibilityDescription: nil)!)
        icon.contentTintColor = .systemOrange
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = label(event.title, font: .boldSystemFont(ofSize: 14), color: .labelColor)
        let project = label(event.projectName, font: .systemFont(ofSize: 12, weight: .medium), color: .secondaryLabelColor)
        let message = label(event.message, font: .systemFont(ofSize: 12), color: .secondaryLabelColor)
        message.maximumNumberOfLines = event.isPermissionRequest ? 1 : 2
        message.lineBreakMode = .byTruncatingTail

        var textViews: [NSView] = [title, project, message]
        if event.isPermissionRequest, let details = event.toolDetails {
            let detail = label(details, font: .monospacedSystemFont(ofSize: 11, weight: .regular), color: .labelColor)
            detail.maximumNumberOfLines = 2
            detail.lineBreakMode = .byTruncatingMiddle
            detail.toolTip = details
            textViews.append(detail)
        }
        let textStack = NSStackView(views: textViews)
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false
        for view in textViews {
            view.widthAnchor.constraint(equalTo: textStack.widthAnchor).isActive = true
        }

        let dismiss = NSButton(title: "", target: self, action: #selector(dismissTapped))
        dismiss.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
        dismiss.isBordered = false
        dismiss.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(textStack)
        addSubview(dismiss)

        var constraints = [
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 17),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
            textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 13),
            textStack.trailingAnchor.constraint(equalTo: dismiss.leadingAnchor, constant: -8),
            textStack.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            dismiss.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            dismiss.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            dismiss.widthAnchor.constraint(equalToConstant: 22),
            dismiss.heightAnchor.constraint(equalToConstant: 22)
        ]

        if event.isPermissionRequest {
            let deny = NSButton(title: "Deny", target: self, action: #selector(denyTapped))
            deny.bezelStyle = .rounded
            let open = NSButton(title: "Open Terminal", target: self, action: #selector(openTapped))
            open.bezelStyle = .rounded
            let allow = NSButton(title: "Allow", target: self, action: #selector(allowTapped))
            allow.bezelStyle = .rounded
            allow.keyEquivalent = "\r"

            let actions = NSStackView(views: [deny, open, allow])
            actions.orientation = .horizontal
            actions.spacing = 8
            actions.translatesAutoresizingMaskIntoConstraints = false
            addSubview(actions)
            constraints += [
                textStack.bottomAnchor.constraint(lessThanOrEqualTo: actions.topAnchor, constant: -10),
                actions.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
                actions.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14)
            ]
        } else {
            let open = NSButton(title: "", target: self, action: #selector(openTapped))
            open.isBordered = false
            open.translatesAutoresizingMaskIntoConstraints = false
            addSubview(open, positioned: .below, relativeTo: dismiss)
            constraints += [
                textStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -13),
                open.leadingAnchor.constraint(equalTo: leadingAnchor),
                open.trailingAnchor.constraint(equalTo: trailingAnchor),
                open.topAnchor.constraint(equalTo: topAnchor),
                open.bottomAnchor.constraint(equalTo: bottomAnchor)
            ]
        }
        NSLayoutConstraint.activate(constraints)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func openTapped() { onOpen?() }
    @objc private func dismissTapped() { onDismiss?() }
    @objc private func allowTapped() { onAllow?() }
    @objc private func denyTapped() { onDeny?() }

    private func label(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }
}
