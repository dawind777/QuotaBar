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
    var onSettingsChanged: (() -> Void)?
    var onVisibilityChange: (() -> Void)?

    private let panel: NSPanel
    private let stack = NSStackView()
    private let content = NSView()
    private let arrowView = PopoverArrowView()
    private var arrowCenterXConstraint: NSLayoutConstraint?
    private let arrowHeight: CGFloat = 7
    private var outsideMonitor: Any?
    private var localMonitor: Any?
    private var anchorObservers: [NSObjectProtocol] = []
    private weak var anchorView: NSView?
    private var lastTargetHeight: CGFloat = 0
    private var showSettings = false
    private var lastModel: UsagePanelModel?
    private var updateState: UpdateState = .idle

    private let panelWidth: CGFloat = 352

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
        ])

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor

        arrowView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(arrowView)
        let arrowX = arrowView.centerXAnchor.constraint(equalTo: root.leadingAnchor, constant: panelWidth / 2)
        arrowCenterXConstraint = arrowX
        NSLayoutConstraint.activate([
            arrowX,
            arrowView.topAnchor.constraint(equalTo: root.topAnchor),
            arrowView.widthAnchor.constraint(equalToConstant: 18),
            arrowView.heightAnchor.constraint(equalToConstant: arrowHeight + 1),
        ])

        let body: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .clear
            glass.cornerRadius = 22
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = true
            }
            glass.contentView = content
            body = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.state = .active
            effect.blendingMode = .behindWindow
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 22
            effect.layer?.masksToBounds = true
            effect.layer?.borderWidth = 0.5
            effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
            content.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                content.topAnchor.constraint(equalTo: effect.topAnchor),
                content.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])
            body = effect
        }
        body.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(body)
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.topAnchor.constraint(equalTo: root.topAnchor, constant: arrowHeight),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        panel.contentView = root
    }

    func toggle(relativeTo view: NSView, model: UsagePanelModel) {
        if panel.isVisible {
            close()
        } else {
            show(relativeTo: view, model: model)
        }
    }

    private var isClosing = false

    func show(relativeTo view: NSView, model: UsagePanelModel) {
        isClosing = false
        anchorView = view
        let targetFrame = rebuildAndComputeFrame(model)
        var startFrame = targetFrame
        startFrame.origin.y += 6
        panel.setFrame(startFrame, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(targetFrame, display: true)
        }
        startMonitors()
        onVisibilityChange?()
    }

    func close() {
        guard panel.isVisible, !isClosing else { return }
        isClosing = true
        stopMonitors()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.isClosing else { return }
            self.isClosing = false
            self.showSettings = false
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
            self.onVisibilityChange?()
        })
    }

    func render(_ model: UsagePanelModel, animated: Bool = true) {
        let wasShowingSettings = settingsCardView != nil
        let targetFrame = rebuildAndComputeFrame(model)
        if animated && panel.isVisible {
            if !wasShowingSettings, let settingsView = settingsCardView {
                settingsView.alphaValue = 0
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.32
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(targetFrame, display: true)
                if !wasShowingSettings, let settingsView = settingsCardView {
                    settingsView.animator().alphaValue = 1
                }
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    func reposition(animated: Bool = true) {
        guard panel.isVisible, !isClosing, lastTargetHeight > 0 else { return }
        let frame = targetFrame(forHeight: lastTargetHeight)
        let dx = abs(frame.origin.x - panel.frame.origin.x)
        let dy = abs(frame.origin.y - panel.frame.origin.y)
        if dx <= 0.5 && dy <= 0.5 {
            panel.contentView?.layoutSubtreeIfNeeded()
            return
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(frame, display: true)
                panel.contentView?.layoutSubtreeIfNeeded()
            }
        } else {
            panel.setFrame(frame, display: true)
            panel.contentView?.layoutSubtreeIfNeeded()
        }
    }

    private weak var settingsCardView: NSView?

    private func rebuildAndComputeFrame(_ model: UsagePanelModel) -> NSRect {
        lastModel = model
        settingsCardView = nil
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for provider in model.board.providers where Preferences.isProviderVisible(provider.id) {
            stack.addArrangedSubview(card(for: provider, model: model))
        }
        if showSettings {
            let sCard = settingsCard()
            settingsCardView = sCard
            stack.addArrangedSubview(sCard)
        }
        stack.addArrangedSubview(footer(model))
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        // Force layout at exact panelWidth so fittingSize.height is accurate.
        content.frame = NSRect(x: 0, y: 0, width: panelWidth, height: 1000)
        content.layoutSubtreeIfNeeded()
        let height = ceil(stack.fittingSize.height) + 20 + arrowHeight
        lastTargetHeight = height
        return targetFrame(forHeight: height)
    }

    private func targetFrame(forHeight height: CGFloat) -> NSRect {
        if let view = anchorView, let window = view.window {
            let winFrame = window.frame
            var frame = NSRect(
                x: (winFrame.midX - panelWidth / 2).rounded(),
                y: winFrame.minY - height - 2,
                width: panelWidth,
                height: height
            )
            if let screen = window.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                frame.origin.x = min(max(frame.origin.x, visible.minX + 8), visible.maxX - frame.width - 8)
                if frame.origin.y < visible.minY + 8 {
                    frame.origin.y = winFrame.maxY + 6
                }
            }
            let localArrowX = min(max(winFrame.midX - frame.origin.x, 30), panelWidth - 30)
            arrowCenterXConstraint?.constant = localArrowX
            return frame
        }
        var frame = panel.frame
        let top = frame.maxY
        frame.size = NSSize(width: panelWidth, height: height)
        frame.origin.y = top - height
        return frame
    }

    private func card(for provider: ProviderReading, model: UsagePanelModel) -> NSView {
        let card = CardView()
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .width
        column.spacing = 6
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -11),
        ])

        let eyebrowLabel = label(eyebrow(for: provider, model: model), size: 10.5, color: .secondaryLabelColor, weight: .medium)
        column.addArrangedSubview(eyebrowLabel)
        column.setCustomSpacing(2, after: eyebrowLabel)

        let title = NSStackView()
        title.orientation = .horizontal
        title.alignment = .centerY
        title.spacing = 7
        title.addArrangedSubview(logoView(provider.id, size: 16))
        let name = label(provider.title, size: 15, color: .labelColor, weight: .semibold)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        title.addArrangedSubview(name)
        title.addArrangedSubview(spacer())
        let percent = label(provider.percent.map(UsageFormat.percent) ?? "—", size: 21, color: .labelColor, weight: .bold)
        percent.setContentHuggingPriority(.required, for: .horizontal)
        percent.setContentCompressionResistancePriority(.required, for: .horizontal)
        title.addArrangedSubview(percent)
        column.addArrangedSubview(title)
        column.setCustomSpacing(9, after: title)

        let meter = MeterView(percent: provider.percent, height: 7)
        column.addArrangedSubview(meter)
        column.setCustomSpacing(9, after: meter)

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
            if let plan = planName(provider.detail) {
                return plan
            }
            return tightestWindow(provider)?.name ?? L10n.t("window.monthly")
        case "gemini":
            if let plan = planName(provider.detail) {
                return plan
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
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(name)
        row.addArrangedSubview(spacer())

        let percent = label(UsageFormat.percent(window.percent), size: 12, color: .labelColor.withAlphaComponent(0.85), weight: .medium)
        percent.alignment = .right
        percent.setContentHuggingPriority(.required, for: .horizontal)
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
        row.edgeInsets = NSEdgeInsets(top: 2, left: 4, bottom: 2, right: 2)

        let updated = label(model.updatedText, size: 11, color: .secondaryLabelColor, weight: .regular)
        updated.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(updated)
        row.addArrangedSubview(spacer())

        let refreshTitle = model.refreshing ? L10n.t("menu.refreshing") : L10n.t("menu.refresh")
        let refresh = pill(refreshTitle, action: #selector(refresh))
        refresh.isEnabled = !model.refreshing
        row.addArrangedSubview(refresh)
        row.addArrangedSubview(pill(L10n.t("menu.settings"), action: #selector(toggleSettings), active: showSettings))
        row.addArrangedSubview(pill(L10n.t("menu.quitShort"), action: #selector(quit)))
        return row
    }

    private func settingsCard() -> NSView {
        let card = CardView()
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .width
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        // Auto-refresh toggle
        let autoRow = NSStackView()
        autoRow.orientation = .horizontal
        autoRow.alignment = .centerY
        autoRow.addArrangedSubview(label(L10n.t("settings.autoRefresh"), size: 12, color: .labelColor, weight: .medium))
        autoRow.addArrangedSubview(spacer())
        let toggle = AccentSwitch(isOn: Preferences.autoRefreshEnabled) { [weak self] isOn in
            Preferences.autoRefreshEnabled = isOn
            self?.onSettingsChanged?()
        }
        autoRow.addArrangedSubview(toggle)
        column.addArrangedSubview(autoRow)

        // Refresh interval
        if Preferences.autoRefreshEnabled {
            let intervalRow = NSStackView()
            intervalRow.orientation = .horizontal
            intervalRow.alignment = .centerY
            intervalRow.spacing = 6
            intervalRow.addArrangedSubview(label(L10n.t("settings.interval"), size: 12, color: .secondaryLabelColor, weight: .regular))
            intervalRow.addArrangedSubview(spacer())
            for minutes in Preferences.intervalOptions {
                let active = (minutes == Preferences.refreshIntervalMinutes)
                let btn = pill(L10n.t("settings.intervalOption", minutes), action: #selector(intervalButtonTapped(_:)), active: active)
                btn.tag = minutes
                intervalRow.addArrangedSubview(btn)
            }
            column.addArrangedSubview(intervalRow)
        }

        // Visible providers
        let providersRow = NSStackView()
        providersRow.orientation = .horizontal
        providersRow.alignment = .centerY
        providersRow.spacing = 6
        providersRow.addArrangedSubview(label(L10n.t("settings.providers"), size: 12, color: .secondaryLabelColor, weight: .regular))
        providersRow.addArrangedSubview(spacer())
        let providerItems: [(id: String, name: String)] = [
            ("grok", "Grok"),
            ("codex", "Codex"),
            ("gemini", "Gemini"),
        ]
        for item in providerItems {
            let visible = Preferences.isProviderVisible(item.id)
            let btn = pill(item.name, action: #selector(toggleProvider(_:)), active: visible)
            btn.identifier = NSUserInterfaceItemIdentifier(item.id)
            providersRow.addArrangedSubview(btn)
        }
        column.addArrangedSubview(providersRow)

        // Language
        let langRow = NSStackView()
        langRow.orientation = .horizontal
        langRow.alignment = .centerY
        langRow.spacing = 6
        langRow.addArrangedSubview(label(L10n.t("settings.language"), size: 12, color: .secondaryLabelColor, weight: .regular))
        langRow.addArrangedSubview(spacer())
        let currentLang = Preferences.languageCode
        let zhBtn = pill("中文", action: #selector(selectLanguage(_:)), active: currentLang == "zh-Hans")
        zhBtn.identifier = NSUserInterfaceItemIdentifier("zh-Hans")
        let enBtn = pill("EN", action: #selector(selectLanguage(_:)), active: currentLang == "en")
        enBtn.identifier = NSUserInterfaceItemIdentifier("en")
        langRow.addArrangedSubview(zhBtn)
        langRow.addArrangedSubview(enBtn)
        column.addArrangedSubview(langRow)

        // Website
        let siteRow = NSStackView()
        siteRow.orientation = .horizontal
        siteRow.alignment = .centerY
        siteRow.addArrangedSubview(label(L10n.t("settings.website"), size: 12, color: .secondaryLabelColor, weight: .regular))
        siteRow.addArrangedSubview(spacer())
        siteRow.addArrangedSubview(linkButton("crescentarc.cc ↗", action: #selector(openWebsite)))
        column.addArrangedSubview(siteRow)

        // Version & one-click update
        let versionRow = NSStackView()
        versionRow.orientation = .horizontal
        versionRow.alignment = .centerY
        versionRow.addArrangedSubview(label("\(L10n.t("settings.version")) v\(Updater.currentVersion)", size: 12, color: .secondaryLabelColor, weight: .regular))
        versionRow.addArrangedSubview(spacer())
        switch updateState {
        case .idle:
            versionRow.addArrangedSubview(pill(L10n.t("update.check"), action: #selector(checkUpdates)))
        case .checking:
            let btn = pill(L10n.t("update.checking"), action: #selector(checkUpdates))
            btn.isEnabled = false
            versionRow.addArrangedSubview(btn)
        case .upToDate:
            versionRow.addArrangedSubview(pill(L10n.t("update.upToDate"), action: #selector(checkUpdates)))
        case .available(let release):
            versionRow.addArrangedSubview(pill(L10n.t("update.install", release.version), action: #selector(installUpdate), active: true))
        case .installing:
            let btn = pill(L10n.t("update.installing"), action: #selector(installUpdate), active: true)
            btn.isEnabled = false
            versionRow.addArrangedSubview(btn)
        case .failed:
            versionRow.addArrangedSubview(pill(L10n.t("update.failed"), action: #selector(checkUpdates)))
        }
        column.addArrangedSubview(versionRow)

        for view in column.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        return card
    }

    @objc private func toggleSettings() {
        showSettings.toggle()
        if let lastModel {
            render(lastModel)
        }
    }

    @objc private func intervalButtonTapped(_ sender: NSButton) {
        Preferences.refreshIntervalMinutes = sender.tag
        onSettingsChanged?()
    }

    @objc private func toggleProvider(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        if Preferences.toggleProvider(id) {
            onSettingsChanged?()
        }
    }

    @objc private func selectLanguage(_ sender: NSButton) {
        guard let code = sender.identifier?.rawValue else { return }
        Preferences.languageCode = code
        onSettingsChanged?()
    }

    @objc private func openWebsite() {
        if let url = URL(string: "https://crescentarc.cc/") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func checkUpdates() {
        updateState = .checking
        if let lastModel { render(lastModel, animated: false) }
        Updater.check { [weak self] state in
            guard let self else { return }
            self.updateState = state
            if let lastModel = self.lastModel, self.panel.isVisible {
                self.render(lastModel, animated: false)
            }
        }
    }

    @objc private func installUpdate() {
        guard case .available(let release) = updateState else { return }
        updateState = .installing
        if let lastModel { render(lastModel, animated: false) }
        Updater.install(release) { [weak self] message in
            guard let self else { return }
            self.updateState = .failed(message)
            if let lastModel = self.lastModel, self.panel.isVisible {
                self.render(lastModel, animated: false)
            }
        }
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

    private func pill(_ title: String, action: Selector, active: Bool = false) -> NSButton {
        let button = PillButton(title: title, target: self, action: action)
        button.isActive = active
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        button.contentTintColor = active ? .white : .labelColor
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
        if let anchorWin = anchorView?.window {
            let nc = NotificationCenter.default
            let names: [Notification.Name] = [NSWindow.didMoveNotification, NSWindow.didResizeNotification]
            anchorObservers = names.map { name in
                nc.addObserver(forName: name, object: anchorWin, queue: .main) { [weak self] _ in
                    self?.reposition(animated: true)
                }
            }
        }
    }

    private func stopMonitors() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        outsideMonitor = nil
        localMonitor = nil
        for obs in anchorObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        anchorObservers.removeAll()
    }
}

private final class PopoverArrowView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let w = bounds.width
        let h = bounds.height
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: 0))
        path.curve(
            to: NSPoint(x: w / 2, y: h - 1),
            controlPoint1: NSPoint(x: w * 0.28, y: 0),
            controlPoint2: NSPoint(x: w * 0.42, y: h - 1)
        )
        path.curve(
            to: NSPoint(x: w, y: 0),
            controlPoint1: NSPoint(x: w * 0.58, y: h - 1),
            controlPoint2: NSPoint(x: w * 0.72, y: 0)
        )
        path.close()

        NSColor.white.withAlphaComponent(dark ? 0.20 : 0.60).setFill()
        path.fill()

        let stroke = NSBezierPath()
        stroke.move(to: NSPoint(x: 0.5, y: 0.5))
        stroke.curve(
            to: NSPoint(x: w / 2, y: h - 1),
            controlPoint1: NSPoint(x: w * 0.28, y: 0.5),
            controlPoint2: NSPoint(x: w * 0.42, y: h - 1)
        )
        stroke.curve(
            to: NSPoint(x: w - 0.5, y: 0.5),
            controlPoint1: NSPoint(x: w * 0.58, y: h - 1),
            controlPoint2: NSPoint(x: w * 0.72, y: 0.5)
        )
        NSColor.white.withAlphaComponent(dark ? 0.35 : 0.75).setStroke()
        stroke.lineWidth = 0.6
        stroke.stroke()
    }
}

private final class CardView: NSView {
    private let sheenLayer = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        sheenLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheenLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.insertSublayer(sheenLayer, at: 0)
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheenLayer.frame = bounds
        CATransaction.commit()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        sheenLayer.colors = [
            NSColor.white.withAlphaComponent(dark ? 0.16 : 0.54).cgColor,
            NSColor.white.withAlphaComponent(dark ? 0.06 : 0.30).cgColor,
        ]
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = (dark
            ? NSColor.white.withAlphaComponent(0.24)
            : NSColor.black.withAlphaComponent(0.11)).cgColor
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

private final class AccentSwitch: NSControl {
    var isOn: Bool {
        didSet { updateAppearance(animated: true) }
    }
    private let onToggle: (Bool) -> Void
    private let trackLayer = CALayer()
    private let knobLayer = CALayer()

    init(isOn: Bool, onToggle: @escaping (Bool) -> Void) {
        self.isOn = isOn
        self.onToggle = onToggle
        super.init(frame: NSRect(x: 0, y: 0, width: 34, height: 19))
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 34),
            heightAnchor.constraint(equalToConstant: 19),
        ])

        trackLayer.frame = NSRect(x: 0, y: 0, width: 34, height: 19)
        trackLayer.cornerRadius = 9.5
        layer?.addSublayer(trackLayer)

        knobLayer.cornerRadius = 7.5
        knobLayer.backgroundColor = NSColor.white.cgColor
        knobLayer.shadowColor = NSColor.black.cgColor
        knobLayer.shadowOpacity = 0.18
        knobLayer.shadowRadius = 1.5
        knobLayer.shadowOffset = CGSize(width: 0, height: -0.5)
        layer?.addSublayer(knobLayer)

        updateAppearance(animated: false)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: 34, height: 19) }

    override func mouseDown(with event: NSEvent) {
        isOn.toggle()
        onToggle(isOn)
    }

    private func updateAppearance(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.16)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        trackLayer.backgroundColor = (isOn
            ? NSColor.controlAccentColor
            : NSColor.labelColor.withAlphaComponent(0.20)).cgColor
        let knobX: CGFloat = isOn ? 17 : 2
        knobLayer.frame = CGRect(x: knobX, y: 2, width: 15, height: 15)
        CATransaction.commit()
    }
}

private final class PillButton: NSButton {
    var isActive = false {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        if isActive {
            NSColor.controlAccentColor.withAlphaComponent(isHighlighted ? 0.95 : 0.85).setFill()
            path.fill()
        } else {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.16 : 0.08).setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.14).setStroke()
            path.lineWidth = 0.5
            path.stroke()
        }
        super.draw(dirtyRect)
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        size.width += 18
        size.height = 24
        return size
    }
}
