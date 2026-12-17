import AppKit
import Foundation
import WebKit

/// Gemini app usage (5-hour and weekly), fetched silently via a persistent in-app WKWebView.
enum GeminiUsageClient {
    static let loginURL = URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fgemini.google.com%2Fusage")!
    static let usageURL = URL(string: "https://gemini.google.com/usage")!

    static func fetch() -> ProviderReading {
        switch GeminiWebSession.shared.fetchRawUsage(timeout: 20) {
        case .payload(let text):
            if let reading = parse(text) {
                return reading.percent == nil ? signedOutReading() : reading
            }
            if looksSignedOut(text) {
                return signedOutReading()
            }
            return .unavailable(
                id: "gemini",
                shortName: "Gemini",
                title: L10n.t("provider.gemini"),
                detail: L10n.t("error.geminiParse")
            )
        case .signedOut:
            return signedOutReading()
        case .failed(let message):
            return .unavailable(
                id: "gemini",
                shortName: "Gemini",
                title: L10n.t("provider.gemini"),
                detail: message
            )
        }
    }

    static func presentLogin(completion: @escaping () -> Void) {
        DispatchQueue.main.async {
            GeminiWebSession.shared.presentLoginWindow(completion: completion)
        }
    }

    static func parse(_ raw: String) -> ProviderReading? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.firstIndex(of: "[") ?? trimmed.firstIndex(of: "{") else { return nil }
        let jsonText = String(trimmed[start...])
        guard let data = jsonText.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data)
        else { return nil }

        let chunks: [Any] = (json as? [Any]) ?? [json]
        var usage: [String: Any]?
        var denied = false

        for chunk in chunks {
            guard let root = chunk as? [String: Any] else { continue }
            let dataObj = (root["data"] as? [String: Any]) ?? root
            guard let viewer = dataObj["viewer"] as? [String: Any] else { continue }
            if let status = viewer["status"] as? [String: Any],
               let reason = status["rejectionReason"] as? String,
               reason.uppercased() == "UNAUTHENTICATED" {
                denied = true
            }
            if let found = usageObject(in: viewer) {
                usage = found
                break
            }
            if viewer["if_can_see_usage_limits"] is NSNull {
                denied = true
            } else if let container = viewer["if_can_see_usage_limits"] as? [String: Any],
                      let rpcs = container["rpcs"] as? [String: Any],
                      rpcs["getUsageInfo"] is NSNull {
                denied = true
            }
        }

        guard let usage else {
            return denied ? signedOutReading() : nil
        }

        let pools = (usage["pools"] as? [[String: Any]]) ?? []
        var windows: [QuotaWindow] = []
        for pool in pools {
            let type = (pool["poolType"] as? String) ?? ""
            guard let used = usedPercent(pool["percentageUsed"]) else { continue }
            let name: String
            switch type {
            case "GXU_FIVE_HOURLY": name = L10n.t("window.fiveHour")
            case "GXU_WEEKLY": name = L10n.t("window.weekly")
            default: continue
            }
            let gxu = pool["gxu"] as? [String: Any]
            windows.append(
                QuotaWindow(
                    name: name,
                    percent: used,
                    resetsAt: ISODates.parse(gxu?["windowRefreshesAt"] as? String)
                )
            )
        }
        windows.sort { rank($0.name) < rank($1.name) }
        guard let headline = windows.map(\.percent).max() else {
            return denied ? signedOutReading() : nil
        }
        return ProviderReading(
            id: "gemini",
            shortName: "Gemini",
            title: L10n.t("provider.gemini"),
            percent: headline,
            windows: windows,
            detail: friendlyTier(usage["subscriptionTier"] as? String),
            fetchedAt: Date()
        )
    }

    private static func usageObject(in viewer: [String: Any]) -> [String: Any]? {
        if let container = viewer["if_can_see_usage_limits"] as? [String: Any],
           let rpcs = container["rpcs"] as? [String: Any],
           let usage = rpcs["getUsageInfo"] as? [String: Any] {
            return usage
        }
        if let rpcs = viewer["rpcs"] as? [String: Any],
           let usage = rpcs["getUsageInfo"] as? [String: Any] {
            return usage
        }
        return nil
    }

    private static func usedPercent(_ value: Any?) -> Double? {
        guard let number = JSONValue.double(value) else { return nil }
        let percent = number <= 1 ? number * 100 : number
        return JSONValue.clampPercent(percent)
    }

    private static func friendlyTier(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        switch raw.uppercased() {
        case "TIER1", "PRO": return L10n.t("provider.codexPlan", "Pro")
        case "TIER2", "ULTRA": return L10n.t("provider.codexPlan", "Ultra")
        case "FREE": return L10n.t("provider.codexPlan", "Free")
        default: return L10n.t("provider.codexPlan", raw)
        }
    }

    private static func rank(_ name: String) -> Int {
        if name == L10n.t("window.fiveHour") { return 0 }
        if name == L10n.t("window.weekly") { return 1 }
        return 2
    }

    private static func looksSignedOut(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("unauthenticated")
            || lower.contains("accounts.google.com")
            || text.contains("<html")
    }

    private static func signedOutReading() -> ProviderReading {
        .unavailable(
            id: "gemini",
            shortName: "Gemini",
            title: L10n.t("provider.gemini"),
            detail: L10n.t("error.geminiSignIn")
        )
    }
}

private enum WebFetchResult {
    case payload(String)
    case signedOut
    case failed(String)
}

private final class GeminiWebSession: NSObject, WKNavigationDelegate, NSWindowDelegate {
    static let shared = GeminiWebSession()

    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static let queryJS = """
    (() => {
        const signature = '2/5lDNmBrHIZkSoin7wYb4bP/STTnKMgWgTsrorauoKeg=';
        const variables = {
            g1Request: { entrypoints: ['GEMINI_USAGE_SETTINGS_UPGRADE_BANNER'] },
            workspaceRequest: { recommendationsForSurfaceRequests: [] },
            includeUsageLimits: true
        };
        const url = '/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery?query_signature='
            + encodeURIComponent(signature)
            + '&variables=' + encodeURIComponent(JSON.stringify(variables));
        const xhr = new XMLHttpRequest();
        xhr.open('GET', url, false);
        xhr.withCredentials = true;
        xhr.send(null);
        return xhr.responseText || '';
    })()
    """

    private var hiddenWebView: WKWebView?
    private var pendingFetchCompletion: ((WebFetchResult) -> Void)?

    private var loginWindow: NSWindow?
    private var loginWebView: WKWebView?
    private var loginHostLabel: NSTextField?
    private var loginCompletion: (() -> Void)?

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.customUserAgent = Self.safariUserAgent
        return webView
    }

    func fetchRawUsage(timeout: TimeInterval) -> WebFetchResult {
        let semaphore = DispatchSemaphore(value: 0)
        var outcome: WebFetchResult = .failed(L10n.t("error.geminiRead"))
        var completed = false

        let finish: (WebFetchResult) -> Void = { result in
            guard !completed else { return }
            completed = true
            outcome = result
            semaphore.signal()
        }

        DispatchQueue.main.async {
            let webView: WKWebView
            if let existing = self.hiddenWebView {
                webView = existing
            } else {
                webView = self.makeWebView()
                webView.navigationDelegate = self
                self.hiddenWebView = webView
            }

            if let host = webView.url?.host?.lowercased(), host.contains("gemini.google.com") {
                self.evaluateQuery(in: webView, completion: finish)
            } else {
                self.pendingFetchCompletion = finish
                webView.load(URLRequest(url: GeminiUsageClient.usageURL))
            }
        }

        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            DispatchQueue.main.async {
                self.pendingFetchCompletion = nil
            }
            return .failed(L10n.t("error.geminiRead"))
        }
        return outcome
    }

    private func evaluateQuery(in webView: WKWebView, completion: @escaping (WebFetchResult) -> Void) {
        webView.evaluateJavaScript(Self.queryJS) { result, error in
            if let text = result as? String, !text.isEmpty {
                completion(.payload(text))
            } else if let error {
                completion(.failed(error.localizedDescription))
            } else {
                completion(.failed(L10n.t("error.geminiRead")))
            }
        }
    }

    func presentLoginWindow(completion: @escaping () -> Void) {
        loginCompletion = completion
        if let existing = loginWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 710),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "accounts.google.com"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 710))
        container.autoresizingMask = [.width, .height]

        let header = NSView()
        header.wantsLayer = true
        header.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        header.translatesAutoresizingMaskIntoConstraints = false

        let hostLabel = NSTextField(labelWithString: "🔒 accounts.google.com")
        hostLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
        hostLabel.textColor = .labelColor
        hostLabel.translatesAutoresizingMaskIntoConstraints = false

        let noticeLabel = NSTextField(labelWithString: L10n.t("gemini.loginNotice"))
        noticeLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        noticeLabel.textColor = .secondaryLabelColor
        noticeLabel.lineBreakMode = .byWordWrapping
        noticeLabel.maximumNumberOfLines = 2
        noticeLabel.translatesAutoresizingMaskIntoConstraints = false

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(hostLabel)
        header.addSubview(noticeLabel)
        header.addSubview(divider)

        let webView = makeWebView()
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self

        container.addSubview(header)
        container.addSubview(webView)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: container.topAnchor),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            hostLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 10),
            hostLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            hostLabel.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor, constant: -14),

            noticeLabel.topAnchor.constraint(equalTo: hostLabel.bottomAnchor, constant: 4),
            noticeLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            noticeLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -14),
            noticeLabel.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -10),

            divider.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: header.bottomAnchor),

            webView.topAnchor.constraint(equalTo: header.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        window.contentView = container
        loginWindow = window
        loginWebView = webView
        loginHostLabel = hostLabel

        webView.load(URLRequest(url: GeminiUsageClient.loginURL))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func updateLoginHost(for webView: WKWebView) {
        guard webView === loginWebView, let host = webView.url?.host, !host.isEmpty else { return }
        let scheme = webView.url?.scheme?.lowercased() == "https" ? "🔒 " : ""
        loginHostLabel?.stringValue = "\(scheme)\(host)"
        loginWindow?.title = host
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        updateLoginHost(for: webView)
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        updateLoginHost(for: webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateLoginHost(for: webView)
        let host = webView.url?.host?.lowercased() ?? ""

        if webView === hiddenWebView, let finish = pendingFetchCompletion {
            pendingFetchCompletion = nil
            if host.contains("accounts.google.com") {
                finish(.signedOut)
            } else if host.contains("gemini.google.com") {
                evaluateQuery(in: webView, completion: finish)
            } else {
                finish(.signedOut)
            }
            return
        }

        if webView === loginWebView, host.contains("gemini.google.com") {
            // Reset hiddenWebView so the next silent fetch reloads with the fresh session.
            hiddenWebView = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.closeLoginWindow()
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(webView, error: error)
    }

    private func handleLoadFailure(_ webView: WKWebView, error: Error) {
        guard webView === hiddenWebView, let finish = pendingFetchCompletion else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        pendingFetchCompletion = nil
        finish(.failed(error.localizedDescription))
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === loginWindow else { return }
        let cb = loginCompletion
        loginCompletion = nil
        loginWindow = nil
        loginWebView = nil
        loginHostLabel = nil
        cb?()
    }

    private func closeLoginWindow() {
        guard let window = loginWindow else { return }
        window.close()
    }
}
