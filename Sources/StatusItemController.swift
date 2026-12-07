import AppKit

final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let barView = CapsuleBarView()
    private let menu = NSMenu()
    private var timer: Timer?
    private var reading: UsageReading?
    private var lastError: String?
    private var isRefreshing = false
    private var refreshHovered = false
    private var fetchFinished = false
    private var spinFinished = false
    private var spinTimer: Timer?
    private var spinStartedAt: Date?
    private var spinDegrees: CGFloat = 0

    /// Exactly two revolutions, eased over this duration.
    private let spinDuration: CFTimeInterval = 1.05
    private let spinRevolutions: CGFloat = 2

    private lazy var usageItem = NSMenuItem()
    private lazy var resetItem = NSMenuItem()
    private lazy var updatedItem = NSMenuItem()
    private lazy var productsHeader = NSMenuItem()
    private var productItems: [NSMenuItem] = []
    private lazy var signInItem = NSMenuItem(
        title: "Sign In…",
        action: #selector(signIn),
        keyEquivalent: ""
    )
    private lazy var refreshMenuItem = NSMenuItem(
        title: "Refresh",
        action: #selector(refreshNow),
        keyEquivalent: "r"
    )
    private lazy var signOutItem = NSMenuItem(
        title: "Sign Out",
        action: #selector(signOut),
        keyEquivalent: ""
    )
    private lazy var quitItem = NSMenuItem(
        title: "Quit Grok Usage Bar",
        action: #selector(quit),
        keyEquivalent: "q"
    )

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        buildMenu()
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
            self?.popUpMenu()
        }
        barView.onRefreshHoverChange = { [weak self] hovered in
            guard let self else { return }
            self.refreshHovered = hovered
            self.renderBar()
        }
        statusItem.view = barView
    }

    private func buildMenu() {
        for item in [signInItem, refreshMenuItem, signOutItem, quitItem] {
            item.target = self
        }

        menu.addItem(usageItem)
        menu.addItem(resetItem)
        menu.addItem(updatedItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(productsHeader)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(signInItem)
        menu.addItem(refreshMenuItem)
        menu.addItem(signOutItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(quitItem)
    }

    /// Non-interactive info row: secondary color + leading SF Symbol.
    private func styleInfo(_ item: NSMenuItem, symbol: String, _ title: String) {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        icon?.isTemplate = true

        item.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.menuFont(ofSize: 12),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        item.image = icon
        item.isEnabled = false
        item.action = nil
        item.target = nil
        item.toolTip = title
    }

    private func popUpMenu() {
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: 0),
            in: barView
        )
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Constants.refreshInterval, repeats: true) { [weak self] _ in
            self?.refreshAsync()
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    @objc private func refreshNow() {
        refreshAsync()
    }

    @objc private func signIn() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                _ = try AuthService.shared.signInWithBrowser()
                DispatchQueue.main.async {
                    self?.lastError = nil
                    self?.refreshAsync()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.lastError = error.localizedDescription
                    self?.render()
                }
            }
        }
    }

    @objc private func signOut() {
        AuthService.shared.clearSession()
        reading = nil
        lastError = nil
        render()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func refreshAsync() {
        guard !isRefreshing else { return }
        isRefreshing = true
        fetchFinished = false
        spinFinished = false
        refreshHovered = false
        barView.refreshHovered = false
        barView.isRefreshing = true
        refreshMenuItem.title = "Refreshing…"
        refreshMenuItem.isEnabled = false
        startSpinAnimation()
        renderBar()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                guard var session = AuthService.shared.loadSession() else {
                    throw AppError.notSignedIn
                }
                session = try AuthService.shared.validAccessToken(for: session)
                let next = try BillingClient.fetch(session: session)
                DispatchQueue.main.async {
                    self?.reading = next
                    self?.lastError = nil
                    self?.fetchFinished = true
                    self?.maybeFinishRefresh()
                }
            } catch {
                DispatchQueue.main.async {
                    if case AppError.notSignedIn = error {
                        self?.reading = nil
                    }
                    self?.lastError = error.localizedDescription
                    self?.fetchFinished = true
                    self?.maybeFinishRefresh()
                }
            }
        }
    }

    /// Finish only after both the network call and the 2-turn spin complete.
    private func maybeFinishRefresh() {
        guard fetchFinished, spinFinished else {
            // Keep showing latest reading while spin finishes.
            if fetchFinished { render() }
            return
        }
        isRefreshing = false
        barView.isRefreshing = false
        refreshMenuItem.title = "Refresh"
        refreshMenuItem.isEnabled = true
        spinDegrees = 0
        render()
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
        let signedIn = AuthService.shared.loadSession() != nil
        signInItem.isHidden = signedIn
        signOutItem.isHidden = !signedIn
        refreshMenuItem.isHidden = !signedIn

        clearProductItems()

        if let reading {
            styleInfo(
                usageItem,
                symbol: "chart.bar.fill",
                "\(reading.periodLabel) usage  \(UsageFormat.percent(reading.percent))"
            )
            if let end = reading.periodEnd {
                styleInfo(
                    resetItem,
                    symbol: "calendar",
                    "Resets \(UsageFormat.reset(end)) · \(UsageFormat.absolute(end))"
                )
            } else {
                styleInfo(resetItem, symbol: "calendar", "Resets —")
            }
            styleInfo(
                updatedItem,
                symbol: "clock",
                "Updated \(UsageFormat.relative(reading.fetchedAt))"
            )

            if !reading.products.isEmpty {
                productsHeader.isHidden = false
                styleInfo(productsHeader, symbol: "square.stack.3d.up", "By product")
                for product in reading.products {
                    let item = NSMenuItem()
                    styleInfo(
                        item,
                        symbol: "circle.fill",
                        "\(product.name)  \(UsageFormat.percent(product.percent))"
                    )
                    let index = menu.index(of: productsHeader) + 1 + productItems.count
                    menu.insertItem(item, at: index)
                    productItems.append(item)
                }
            } else {
                productsHeader.isHidden = true
            }
        } else {
            styleInfo(usageItem, symbol: "exclamationmark.circle", lastError ?? "Not signed in")
            styleInfo(resetItem, symbol: "calendar", "Resets —")
            styleInfo(updatedItem, symbol: "clock", "Updated —")
            productsHeader.isHidden = true
        }

        renderBar()
    }

    private func renderBar() {
        let signedIn = AuthService.shared.loadSession() != nil
        let snapshot: CapsuleRenderer.Snapshot
        if let reading {
            snapshot = CapsuleRenderer.make(
                percent: reading.percent,
                title: UsageFormat.percent(reading.percent),
                showRefresh: signedIn,
                refreshing: isRefreshing,
                refreshHovered: refreshHovered && !isRefreshing,
                refreshRotationDegrees: spinDegrees
            )
            barView.toolTip = "Grok \(reading.periodLabel.lowercased()) usage \(UsageFormat.percent(reading.percent))"
        } else {
            snapshot = CapsuleRenderer.make(
                percent: nil,
                title: "Grok",
                showRefresh: false,
                refreshing: false,
                refreshHovered: false,
                refreshRotationDegrees: 0
            )
            barView.toolTip = lastError ?? "Sign in to see Grok usage"
        }

        barView.snapshot = snapshot
        barView.isRefreshing = isRefreshing
        let size = snapshot.image.size
        barView.frame = NSRect(origin: .zero, size: size)
        statusItem.length = size.width
        barView.needsDisplay = true
    }

    private func clearProductItems() {
        for item in productItems {
            menu.removeItem(item)
        }
        productItems.removeAll()
    }
}
