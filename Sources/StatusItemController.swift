import AppKit

final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let barView = CapsuleBarView()
    private let chromeView = CapsuleChromeView()
    private let panel = UsagePanelController()
    private var timer: Timer?
    private var board = UsageBoard.empty
    private var grokReading: UsageReading?
    private var isRefreshing = false
    private var refreshHovered = false
    private var fetchFinished = false
    private var spinFinished = false
    private var spinTimer: Timer?
    private var spinStartedAt: Date?
    private var spinDegrees: CGFloat = 0
    private var isSigningInGemini = false
    private var refreshAgain = false
    private var capsulePressed = false

    /// Exactly two revolutions, eased over this duration.
    private let spinDuration: CFTimeInterval = 1.05
    private let spinRevolutions: CGFloat = 2

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configurePanel()
        configureStatusItem()
        render()
        refreshAsync()
        startTimer()
    }

    private func configureStatusItem() {
        // Custom view → no NSStatusBarButton system fat-capsule highlight.
        statusItem.menu = nil
        barView.onRefresh = { [weak self] in
            self?.refreshAsync()
        }
        barView.onOpenMenu = { [weak self] in
            self?.togglePanel()
        }
        barView.onRefreshHoverChange = { [weak self] hovered in
            guard let self else { return }
            self.refreshHovered = hovered
            self.renderBar()
        }
        barView.onPressChange = { [weak self] pressed in
            guard let self else { return }
            self.capsulePressed = pressed
            self.suppressSystemHighlight()
            self.renderBar()
        }
        barView.clipsToBounds = false
        barView.onWindowReady = { [weak self] in
            self?.scheduleStatusWindowFit()
        }
        statusItem.view = barView
        barView.superview?.clipsToBounds = false
        fitBarViewToStatusWindow()
        suppressSystemHighlight()
    }

    /// The menu bar draws its own capsule around a clicked status item.
    /// Keep that system highlight off so only our capsule changes color.
    private func suppressSystemHighlight() {
        statusItem.highlightMode = false
        if statusItem.responds(to: NSSelectorFromString("setButtonHighlighted:")) {
            statusItem.setValue(false, forKey: "buttonHighlighted")
        }
        for delay in [0.0, 0.05, 0.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.statusItem.highlightMode = false
                if self.statusItem.responds(to: NSSelectorFromString("setButtonHighlighted:")) {
                    self.statusItem.setValue(false, forKey: "buttonHighlighted")
                }
            }
        }
    }

    private func configurePanel() {
        panel.onRefresh = { [weak self] in self?.refreshAsync() }
        panel.onOpenUsage = { [weak self] in self?.openGeminiUsage() }
        panel.onQuit = { NSApp.terminate(nil) }
        panel.onSignInGrok = { [weak self] in self?.signInGrok() }
        panel.onSignInGemini = { [weak self] in self?.signInGemini() }
        panel.onSettingsChanged = { [weak self] in
            guard let self else { return }
            self.startTimer()
            self.render()
            // If a newly enabled provider has never been fetched, refresh it.
            let needsFetch = self.board.providers.contains {
                Preferences.isProviderVisible($0.id) && $0.fetchedAt == nil
            }
            if needsFetch {
                self.refreshAsync()
            }
        }
        panel.onVisibilityChange = { [weak self] in
            guard let self else { return }
            if !self.panel.isVisible {
                self.capsulePressed = false
            }
            self.suppressSystemHighlight()
            self.renderBar()
        }
    }

    private func togglePanel() {
        panel.toggle(relativeTo: barView, model: panelModel())
        suppressSystemHighlight()
        renderBar()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = nil
        guard Preferences.autoRefreshEnabled else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Preferences.refreshInterval, repeats: true) { [weak self] _ in
            self?.refreshAsync()
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func signInGemini() {
        guard !isSigningInGemini else { return }
        isSigningInGemini = true
        render()
        GeminiUsageClient.presentLogin { [weak self] in
            self?.isSigningInGemini = false
            self?.refreshAsync()
        }
    }

    private func openGeminiUsage() {
        if let url = URL(string: "https://gemini.google.com/usage") {
            NSWorkspace.shared.open(url)
        }
    }

    private func signInGrok() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                _ = try AuthService.shared.signInWithBrowser()
                DispatchQueue.main.async {
                    self?.refreshAsync()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.board.grok = .unavailable(
                        id: "grok",
                        shortName: "Grok",
                        title: L10n.t("provider.grok"),
                        detail: error.localizedDescription
                    )
                    self?.render()
                }
            }
        }
    }

    private func refreshAsync() {
        if isRefreshing {
            refreshAgain = true
            return
        }
        isRefreshing = true
        fetchFinished = false
        spinFinished = true
        refreshHovered = false
        barView.refreshHovered = false
        barView.isRefreshing = true
        renderBar()
        if panel.isVisible {
            panel.render(panelModel())
        }

        let fetchGrokEnabled = Preferences.isProviderVisible("grok")
        let fetchCodexEnabled = Preferences.isProviderVisible("codex")
        let fetchGeminiEnabled = Preferences.isProviderVisible("gemini")
        let existingBoard = board
        let existingGrok = grokReading

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let group = DispatchGroup()
            var grokResult: (provider: ProviderReading, reading: UsageReading?) = (existingBoard.grok, existingGrok)
            var codex = existingBoard.codex
            var gemini = existingBoard.gemini

            if fetchGrokEnabled {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    grokResult = Self.fetchGrok()
                    group.leave()
                }
            }
            if fetchCodexEnabled {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    codex = CodexUsageClient.fetch()
                    group.leave()
                }
            }
            if fetchGeminiEnabled {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    gemini = GeminiUsageClient.fetch()
                    group.leave()
                }
            }
            group.wait()

            DispatchQueue.main.async {
                self?.grokReading = grokResult.reading
                self?.board = UsageBoard(grok: grokResult.provider, codex: codex, gemini: gemini)
                self?.fetchFinished = true
                self?.maybeFinishRefresh()
            }
        }
    }

    private static func fetchGrok() -> (provider: ProviderReading, reading: UsageReading?) {
        do {
            guard var session = AuthService.shared.loadSession() else {
                throw AppError.notSignedIn
            }
            session = try AuthService.shared.validAccessToken(for: session)
            let next = try BillingClient.fetch(session: session)
            var windows = [
                QuotaWindow(name: next.periodLabel, percent: next.percent, resetsAt: next.periodEnd),
            ]
            windows.append(contentsOf: next.products.map {
                QuotaWindow(name: $0.name, percent: $0.percent, resetsAt: nil)
            })
            let provider = ProviderReading(
                id: "grok",
                shortName: "Grok",
                title: L10n.t("provider.grok"),
                percent: next.percent,
                windows: windows,
                detail: nil,
                fetchedAt: next.fetchedAt
            )
            return (provider, next)
        } catch {
            return (
                .unavailable(
                    id: "grok",
                    shortName: "Grok",
                    title: L10n.t("provider.grok"),
                    detail: error.localizedDescription
                ),
                nil
            )
        }
    }

    /// Finish only after both the network call and the 2-turn spin complete.
    private func maybeFinishRefresh() {
        guard fetchFinished, spinFinished else {
            if fetchFinished { render() }
            return
        }
        isRefreshing = false
        barView.isRefreshing = false
        spinDegrees = 0
        render()
        if refreshAgain {
            refreshAgain = false
            refreshAsync()
        }
    }

    private func startSpinAnimation() {
        stopSpinTimer()
        spinStartedAt = Date()
        spinDegrees = 0
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tickSpin()
        }
        RunLoop.main.add(timer, forMode: .common)
        spinTimer = timer
        tickSpin()
    }

    private func stopSpinTimer() {
        spinTimer?.invalidate()
        spinTimer = nil
        spinStartedAt = nil
    }

    private func tickSpin() {
        guard isRefreshing, let started = spinStartedAt else { return }
        let elapsed = Date().timeIntervalSince(started)
        let t = min(1, CGFloat(elapsed / spinDuration))
        spinDegrees = RefreshMotion.easeInOutCubic(t) * 360 * spinRevolutions
        renderBar()

        if t >= 1 {
            stopSpinTimer()
            spinFinished = true
            spinDegrees = 360 * spinRevolutions
            maybeFinishRefresh()
        }
    }

    private func render() {
        renderBar()
        if panel.isVisible {
            let model = panelModel()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.panel.isVisible else { return }
                self.panel.render(model)
            }
        }
    }

    private func panelModel() -> UsagePanelModel {
        let stamps = board.providers.compactMap(\.fetchedAt)
        let updated: String
        if let latest = stamps.max() {
            updated = L10n.t("menu.updated", UsageFormat.relative(latest))
        } else {
            updated = L10n.t("menu.updatedUnknown")
        }
        let geminiNeedsSignIn = board.gemini.percent == nil
            && (board.gemini.detail == L10n.t("error.geminiSignIn") || board.gemini.detail == L10n.t("status.notSignedIn"))
        return UsagePanelModel(
            board: board,
            grokPeriodLabel: grokReading?.periodLabel,
            grokPeriodEnd: grokReading?.periodEnd,
            updatedText: updated,
            grokSignedIn: AuthService.shared.loadSession() != nil,
            geminiNeedsSignIn: geminiNeedsSignIn || isSigningInGemini,
            signingInGemini: isSigningInGemini,
            refreshing: isRefreshing
        )
    }

    private func renderBar() {
        let visibleProviders = board.providers.filter { Preferences.isProviderVisible($0.id) }
        let segments = visibleProviders.map { provider in
            CapsuleRenderer.Segment(
                name: provider.shortName,
                percent: provider.percent,
                value: provider.percent.map(UsageFormat.percent) ?? "—"
            )
        }
        let contentWidth = CapsuleRenderer.contentWidth(segments: segments, showRefresh: false)
        statusItem.length = contentWidth
        barView.clipsToBounds = false
        barView.superview?.clipsToBounds = false
        fitBarViewToStatusWindow()

        let contentSize = barView.window?.contentView?.bounds.size
        let windowSize = contentSize ?? barView.window?.frame.size ?? NSSize(width: contentWidth + 16, height: 30)
        let canvas = NSSize(
            width: max(contentWidth, windowSize.width),
            height: max(CapsuleRenderer.viewHeight, windowSize.height)
        )
        let bleed = max(0, (canvas.width - contentWidth) / 2)
        let snapshot = CapsuleRenderer.make(
            segments: segments,
            showRefresh: false,
            refreshing: isRefreshing,
            refreshHovered: refreshHovered && !isRefreshing,
            refreshRotationDegrees: spinDegrees,
            emphasized: capsulePressed || panel.isVisible,
            appearance: barView.effectiveAppearance,
            canvasSize: canvas,
            horizontalBleed: bleed
        )
        let tips = board.providers.map { provider -> String in
            if let percent = provider.percent {
                return "\(provider.shortName) \(UsageFormat.percent(percent))"
            }
            return "\(provider.shortName) —"
        }
        barView.toolTip = tips.joined(separator: "  ·  ")
        barView.snapshot = snapshot
        barView.isRefreshing = isRefreshing
        barView.needsDisplay = true
        installChrome(image: snapshot.image)
        fitBarViewToStatusWindow()
        scheduleStatusWindowFit()
    }

    /// The status bar resets the click view to the 22 pt thickness.
    /// Paint the window-sized capsule on the content view, which stays 30 pt tall.
    private func installChrome(image: NSImage) {
        guard let content = barView.window?.contentView else {
            barView.drawsCapsule = true
            return
        }
        if chromeView.superview !== content {
            chromeView.removeFromSuperview()
            content.addSubview(chromeView, positioned: .below, relativeTo: nil)
        }
        chromeView.frame = content.bounds
        chromeView.autoresizingMask = [.width, .height]
        chromeView.image = image
        barView.drawsCapsule = false
        barView.needsDisplay = true
    }

    /// The status bar lays the item view out at the 22 pt thickness, inset inside a 30 pt window.
    /// The click highlight follows that window, so the capsule view has to occupy the same rect.
    private func fitBarViewToStatusWindow() {
        guard let superview = barView.superview, let content = barView.window?.contentView else { return }
        let fitted = content.convert(content.bounds, to: superview)
        guard fitted.width > 1, fitted.height > 1 else { return }
        barView.fittedHeight = fitted.height
        if barView.frame != fitted {
            barView.frame = fitted
        }
    }

    /// Status-bar layout can put the view back on the 22 pt thickness. Re-fit on the next turn.
    private func scheduleStatusWindowFit() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let previous = self.barView.snapshot?.image.size
            self.fitBarViewToStatusWindow()
            if let image = self.barView.snapshot?.image {
                self.installChrome(image: image)
            }
            let content = self.barView.window?.contentView?.bounds.size
            if previous?.width != content?.width || previous?.height != content?.height {
                self.renderBar()
            }
        }
    }
}
