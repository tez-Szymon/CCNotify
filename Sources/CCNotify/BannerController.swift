import AppKit
import CCNotifyCore
import Foundation

@MainActor
final class BannerController: NSObject {
    private let terminalController: TerminalController
    private var queue: [HookEvent] = []
    private var panel: NSPanel?
    private var currentEvent: HookEvent?

    init(terminalController: TerminalController) {
        self.terminalController = terminalController
    }

    func receive(_ event: HookEvent) {
        guard event.eventType != .status else { return }
        guard !terminalController.isTargetActive(tty: event.tty) else { return }

        queue.removeAll { $0.deduplicationKey == event.deduplicationKey }
        if currentEvent?.deduplicationKey == event.deduplicationKey {
            dismissCurrent(showNext: false)
        }
        queue.append(event)
        showNextIfNeeded()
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

    private func showNextIfNeeded() {
        guard panel == nil, !queue.isEmpty else { return }
        let event = queue.removeFirst()
        currentEvent = event

        let bannerView = BannerView(event: event)
        bannerView.onOpen = { [weak self] in self?.openCurrent() }
        bannerView.onDismiss = { [weak self] in self?.dismissCurrent(showNext: true) }

        let size = NSSize(width: 390, height: 116)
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
        panel.setFrameOrigin(origin(for: size))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func origin(for size: NSSize) -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return .zero }
        return NSPoint(x: frame.maxX - size.width - 18, y: frame.maxY - size.height - 18)
    }

    private func openCurrent() {
        guard let event = currentEvent else { return }
        _ = terminalController.focus(tty: event.tty)
        dismissCurrent(showNext: true)
    }

    private func dismissCurrent(showNext: Bool) {
        panel?.orderOut(nil)
        panel = nil
        currentEvent = nil
        if showNext { showNextIfNeeded() }
    }
}

@MainActor
private final class BannerView: NSVisualEffectView {
    var onOpen: (() -> Void)?
    var onDismiss: (() -> Void)?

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
        message.maximumNumberOfLines = 2
        message.lineBreakMode = .byTruncatingTail

        let textStack = NSStackView(views: [title, project, message])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let dismiss = NSButton(title: "", target: self, action: #selector(dismissTapped))
        dismiss.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
        dismiss.isBordered = false
        dismiss.translatesAutoresizingMaskIntoConstraints = false

        let open = NSButton(title: "", target: self, action: #selector(openTapped))
        open.isBordered = false
        open.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(textStack)
        addSubview(dismiss)
        addSubview(open)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 17),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
            textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 13),
            textStack.trailingAnchor.constraint(equalTo: dismiss.leadingAnchor, constant: -8),
            textStack.topAnchor.constraint(equalTo: topAnchor, constant: 15),
            textStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -13),
            dismiss.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            dismiss.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            dismiss.widthAnchor.constraint(equalToConstant: 22),
            dismiss.heightAnchor.constraint(equalToConstant: 22),
            open.leadingAnchor.constraint(equalTo: leadingAnchor),
            open.trailingAnchor.constraint(equalTo: trailingAnchor),
            open.topAnchor.constraint(equalTo: topAnchor),
            open.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Keep the close button above the full-size click target.
        addSubview(dismiss, positioned: .above, relativeTo: open)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func openTapped() { onOpen?() }
    @objc private func dismissTapped() { onDismiss?() }

    private func label(_ text: String, font: NSFont, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }
}
