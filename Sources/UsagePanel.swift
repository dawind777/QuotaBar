import AppKit

struct UsagePanelModel {
    var board: UsageBoard
    var grokPeriodLabel: String?
    var grokPeriodEnd: Date?
    var updatedText: String
    var grokSignedIn: Bool
    var geminiNeedsSignIn: Bool
    var signingInGemini: Bool
    var refreshing: Bool
}

/// Card panel shown under the menu-bar capsule.
final class UsagePanelController: NSObject {
    var onRefresh: (() -> Void)?
    var onOpenUsage: (() -> Void)?
    var onQuit: (() -> Void)?
    var onSignInGrok: (() -> Void)?
    var onSignInGemini: (() -> Void)?
    var onVisibilityChange: (() -> Void)?

    private let panel: NSPanel
    private let stack = NSStackView()
    private let content = NSView()
    private var outsideMonitor: Any?
    private var localMonitor: Any?
    private weak var anchorView: NSView?

    private let panelWidth: CGFloat = 336

    var isVisible: Bool { panel.isVisible }

    override init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 336, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true

        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
        ])

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = 22
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = true
            }
            glass.contentView = content
            panel.contentView = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.state = .active
            effect.blendingMode = .behindWindow
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 22
            effect.layer?.masksToBounds = true
            content.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                content.topAnchor.constraint(equalTo: effect.topAnchor),
                content.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])
            panel.contentView = effect
        }
    }

    func toggle(relativeTo view: NSView, model: UsagePanelModel) {
        if panel.isVisible {
            close()
        } else {
            show(relativeTo: view, model: model)
        }
    }

    func show(relativeTo view: NSView, model: UsagePanelModel) {
        anchorView = view
        render(model)
        position(relativeTo: view)
        panel.orderFrontRegardless()
        startMonitors()
        onVisibilityChange?()
    }

    func close() {
        panel.orderOut(nil)
        stopMonitors()
        onVisibilityChange?()
    }

    func render(_ model: UsagePanelModel) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        stack.addArrangedSubview(card(for: model.board.grok, model: model))
        stack.addArrangedSubview(card(for: model.board.codex, model: model))
        stack.addArrangedSubview(card(for: model.board.gemini, model: model))
        stack.addArrangedSubview(footer(model))
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        panel.contentView?.layoutSubtreeIfNeeded()
        let height = ceil(stack.fittingSize.height) + 20
        var frame = panel.frame
        let top = frame.maxY
        frame.size = NSSize(width: panelWidth, height: height)
        frame.origin.y = top - height
        panel.setFrame(frame, display: true)
        if let anchorView, panel.isVisible {
            position(relativeTo: anchorView)
        }
    }

    private func position(relativeTo view: NSView) {
        guard let window = view.window else { return }
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        var frame = panel.frame
        frame.origin.x = rect.maxX - frame.width
        frame.origin.y = rect.minY - frame.height - 6
        if let screen = window.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            frame.origin.x = min(max(frame.origin.x, visible.minX + 8), visible.maxX - frame.width - 8)
            if frame.origin.y < visible.minY + 8 {
                frame.origin.y = rect.maxY + 6
            }
        }
        panel.setFrame(frame, display: true)
    }

    private func card(for provider: ProviderReading, model: UsagePanelModel) -> NSView {
        let card = CardView()
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .width
        column.spacing = 7
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        column.addArrangedSubview(label(eyebrow(for: provider, model: model), size: 11, color: .secondaryLabelColor, weight: .medium))

        let title = NSStackView()
        title.orientation = .horizontal
        title.alignment = .centerY
        title.spacing = 7
        title.addArrangedSubview(logoView(provider.id, size: 18))
        let name = label(provider.title, size: 15, color: .labelColor, weight: .semibold)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        title.addArrangedSubview(name)
        title.addArrangedSubview(spacer())
        let percent = label(provider.percent.map(UsageFormat.percent) ?? "—", size: 26, color: .labelColor, weight: .bold)
        percent.setContentHuggingPriority(.required, for: .horizontal)
        percent.setContentCompressionResistancePriority(.required, for: .horizontal)
        title.addArrangedSubview(percent)
        column.addArrangedSubview(title)

        column.addArrangedSubview(MeterView(percent: provider.percent, height: 6))

        if provider.percent != nil {
            for window in detailWindows(for: provider, model: model) {
                column.addArrangedSubview(windowRow(window))
            }
            if let meta = cardMeta(for: provider, model: model) {
                column.addArrangedSubview(meta)
            }
        } else {
            let message = label(provider.detail ?? L10n.t("menu.unavailable"), size: 11, color: .secondaryLabelColor, weight: .regular)
            message.maximumNumberOfLines = 3
            message.lineBreakMode = .byWordWrapping
            column.addArrangedSubview(message)
            if provider.id == "grok", !model.grokSignedIn {
                column.addArrangedSubview(linkButton(L10n.t("menu.signInGrok"), action: #selector(signInGrok)))
            } else if provider.id == "gemini", model.geminiNeedsSignIn {
                let signInTitle = model.signingInGemini ? L10n.t("menu.signingInGemini") : L10n.t("menu.signInGemini")
                let button = linkButton(signInTitle, action: #selector(signInGemini))
                button.isEnabled = !model.signingInGemini
                column.addArrangedSubview(button)
            }
        }
        for view in column.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        return card
    }

    private func eyebrow(for provider: ProviderReading, model: UsagePanelModel) -> String {
        switch provider.id {
        case "grok":
            return model.grokPeriodLabel ?? provider.windows.first?.name ?? L10n.t("window.current")
        case "codex":
            let window = tightestWindow(provider)?.name ?? L10n.t("window.monthly")
            if let plan = planName(provider.detail) {
                return "\(window) · \(plan)"
            }
            return window
        case "gemini":
            if provider.windows.count > 1 {
                if let plan = planName(provider.detail) {
                    return "\(L10n.t("panel.tightest")) · \(plan)"
                }
                return L10n.t("panel.tightest")
            }
            return provider.windows.first?.name ?? provider.title
        default:
            return provider.title
        }
    }

    private func detailWindows(for provider: ProviderReading, model: UsagePanelModel) -> [QuotaWindow] {
        if provider.id == "grok" {
            return provider.windows.filter { $0.name != model.grokPeriodLabel }
        }
        if provider.windows.count <= 1 { return [] }
        return provider.windows
    }

    private func windowRow(_ window: QuotaWindow) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8

        let name = label(window.name, size: 12, color: .secondaryLabelColor, weight: .regular)
        name.setContentHuggingPriority(.required, for: .horizontal)
        name.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        row.addArrangedSubview(name)

        let meter = MeterView(percent: window.percent, height: 4)
        meter.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(meter)

        let percent = label(UsageFormat.percent(window.percent), size: 12, color: .labelColor, weight: .medium)
        percent.alignment = .right
        percent.setContentHuggingPriority(.required, for: .horizontal)
        percent.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        row.addArrangedSubview(percent)
        return row
    }

    private func cardMeta(for provider: ProviderReading, model: UsagePanelModel) -> NSView? {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8

        let left: String
        let right: String
        switch provider.id {
        case "gemini" where provider.windows.count > 1:
            let windows = provider.windows
            left = resetPhrase(windows[0])
            right = windows.count > 1 ? resetPhrase(windows[1]) : ""
        case "grok":
            if let end = model.grokPeriodEnd ?? provider.windows.first?.resetsAt {
                left = L10n.t("panel.resets", UsageFormat.until(end))
                right = UsageFormat.clock(end)
            } else {
                return nil
            }
        default:
            if let reset = tightestWindow(provider)?.resetsAt ?? provider.windows.compactMap(\.resetsAt).min() {
                left = L10n.t("panel.resets", UsageFormat.until(reset))
            } else {
                left = ""
            }
            right = provider.detail ?? ""
        }

        guard !left.isEmpty || !right.isEmpty else { return nil }
        let leftLabel = label(left, size: 11, color: .secondaryLabelColor, weight: .regular)
        leftLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(leftLabel)
        row.addArrangedSubview(spacer())
        let rightLabel = label(right, size: 11, color: .secondaryLabelColor, weight: .regular)
        rightLabel.alignment = .right
        rightLabel.setContentHuggingPriority(.required, for: .horizontal)
        rightLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        row.addArrangedSubview(rightLabel)
        return row
    }

    private func resetPhrase(_ window: QuotaWindow) -> String {
        guard let date = window.resetsAt else { return window.name }
        return "\(window.name) \(UsageFormat.until(date))"
    }

    private func footer(_ model: UsagePanelModel) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 2, left: 6, bottom: 2, right: 2)

        let updated = label(model.updatedText, size: 11, color: .secondaryLabelColor, weight: .regular)
        updated.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(updated)
        row.addArrangedSubview(spacer())

        let refreshTitle = model.refreshing ? L10n.t("menu.refreshing") : L10n.t("menu.refresh")
        let refresh = pill(refreshTitle, action: #selector(refresh))
        refresh.isEnabled = !model.refreshing
        row.addArrangedSubview(refresh)
        row.addArrangedSubview(pill(L10n.t("menu.usagePage"), action: #selector(openUsage)))
        row.addArrangedSubview(pill(L10n.t("menu.quitShort"), action: #selector(quit)))
        return row
    }

    private func tightestWindow(_ provider: ProviderReading) -> QuotaWindow? {
        provider.windows.max(by: { $0.percent < $1.percent })
    }

    private func planName(_ detail: String?) -> String? {
        guard var detail, !detail.isEmpty else { return nil }
        for prefix in ["套餐 ", "Plan "] where detail.hasPrefix(prefix) {
            detail = String(detail.dropFirst(prefix.count))
        }
        return detail
    }

    private func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    private func logoView(_ id: String, size: CGFloat) -> NSImageView {
        let view = NSImageView(image: ProductLogo.image(for: id, size: size))
        view.imageScaling = .scaleProportionallyUpOrDown
        view.contentTintColor = .labelColor
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: size).isActive = true
        view.heightAnchor.constraint(equalToConstant: size).isActive = true
        return view
    }

    private func label(_ text: String, size: CGFloat, color: NSColor, weight: NSFont.Weight) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private func pill(_ title: String, action: Selector) -> NSButton {
        let button = PillButton(title: title, target: self, action: action)
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        button.contentTintColor = .labelColor
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    private func linkButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        button.contentTintColor = .controlAccentColor
        return button
    }

    @objc private func refresh() { onRefresh?() }
    @objc private func openUsage() { onOpenUsage?() }
    @objc private func quit() { onQuit?() }
    @objc private func signInGrok() { onSignInGrok?() }
    @objc private func signInGemini() { onSignInGemini?() }

    private func startMonitors() {
        stopMonitors()
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown, event.keyCode == 53 {
                self.close()
                return nil
            }
            if event.window === self.panel { return event }
            if event.window === self.anchorView?.window { return event }
            self.close()
            return event
        }
    }

    private func stopMonitors() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        outsideMonitor = nil
        localMonitor = nil
    }
}

private final class CardView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor.white.withAlphaComponent(dark ? 0.12 : 0.52).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(dark ? 0.18 : 0.72).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }
}

private final class MeterView: NSView {
    var percent: Double?
    var barHeight: CGFloat

    init(percent: Double?, height: CGFloat) {
        self.percent = percent
        self.barHeight = height
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
        setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: barHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds
        guard rect.width > 0 else { return }
        let track = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor.labelColor.withAlphaComponent(0.10).setFill()
        track.fill()
        guard let percent else { return }
        let clamped = min(100, max(0, percent))
        let width = max(rect.height, rect.width * CGFloat(clamped / 100))
        let fillRect = NSRect(x: 0, y: 0, width: min(width, rect.width), height: rect.height)
        let fill = NSBezierPath(roundedRect: fillRect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        ProgressBarImage.fillColor(for: clamped).setFill()
        fill.fill()
    }
}

private final class PillButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.16 : 0.10).setFill()
        path.fill()
        super.draw(dirtyRect)
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.width += 18
        size.height = 26
        return size
    }
}
