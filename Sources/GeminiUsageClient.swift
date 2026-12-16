import AppKit
import Foundation

/// Gemini app usage (5-hour and weekly), read from the browser session the user already uses to sign in.
enum GeminiUsageClient {
    static let loginURL = URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fgemini.google.com%2Fusage")!
    static let usageURL = URL(string: "https://gemini.google.com/usage")!

    static func fetch() -> ProviderReading {
        var signedOut = false
        var lastError: String?

        for browser in Browser.allCases {
            switch browser.readUsage() {
            case .reading(let reading):
                return reading
            case .signedOut:
                signedOut = true
            case .unavailable(let message):
                lastError = message
            case .skipped:
                continue
            }
        }

        if signedOut {
            return signedOutReading()
        }
        return .unavailable(
            id: "gemini",
            shortName: "Gemini",
            title: L10n.t("provider.gemini"),
            detail: lastError ?? L10n.t("error.geminiSignIn")
        )
    }

    static func presentLogin(completion: @escaping () -> Void) {
        DispatchQueue.main.async {
            NSWorkspace.shared.open(loginURL)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let deadline = Date().addingTimeInterval(120)
            while Date() < deadline {
                if fetch().percent != nil { break }
                Thread.sleep(forTimeInterval: 3)
            }
            DispatchQueue.main.async(execute: completion)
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

    fileprivate static func reading(fromBrowserText raw: String) -> BrowserRead {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "NOT_RUNNING" || text == "NO_TAB" { return .skipped }
        if text.hasPrefix("JS_DISABLED") { return .unavailable(L10n.t("error.geminiBrowserJS")) }
        if text.hasPrefix("AUTOMATION_DENIED") { return .unavailable(L10n.t("error.geminiBrowserAutomation")) }
        if let reading = parse(text) {
            return reading.percent == nil ? .signedOut : .reading(reading)
        }
        if looksSignedOut(text) { return .signedOut }
        return .unavailable(L10n.t("error.geminiParse"))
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

private enum BrowserRead {
    case reading(ProviderReading)
    case signedOut
    case unavailable(String)
    case skipped
}

private enum Browser: CaseIterable {
    case chrome
    case safari

    func readUsage() -> BrowserRead {
        switch self {
        case .chrome: return readChrome()
        case .safari: return readSafari()
        }
    }

    private func readChrome() -> BrowserRead {
        let script = """
        tell application "Google Chrome"
          if not running then return "NOT_RUNNING"
          set foundTab to missing value
          repeat with w in windows
            repeat with t in tabs of w
              if URL of t contains "gemini.google.com" then
                set foundTab to t
                exit repeat
              end if
            end repeat
            if foundTab is not missing value then exit repeat
          end repeat
          set openedTab to false
          if foundTab is missing value then
            if (count of windows) is 0 then return "NO_TAB"
            tell window 1
              set foundTab to make new tab with properties {URL:"https://gemini.google.com/usage"}
            end tell
            set openedTab to true
            repeat 20 times
              delay 0.4
              if URL of foundTab contains "gemini.google.com" then exit repeat
            end repeat
          end if
          try
            set payload to execute foundTab javascript "\(Self.javascript)"
          on error errMsg
            if openedTab then close foundTab
            return "JS_DISABLED " & errMsg
          end try
          if openedTab then close foundTab
          return payload
        end tell
        """
        return run(script)
    }

    private func readSafari() -> BrowserRead {
        let script = """
        tell application "Safari"
          if not running then return "NOT_RUNNING"
          set foundTab to missing value
          repeat with w in windows
            repeat with t in tabs of w
              if URL of t contains "gemini.google.com" then
                set foundTab to t
                exit repeat
              end if
            end repeat
            if foundTab is not missing value then exit repeat
          end repeat
          if foundTab is missing value then return "NO_TAB"
          try
            set payload to do JavaScript "\(Self.javascript)" in foundTab
          on error errMsg
            return "JS_DISABLED " & errMsg
          end try
          return payload
        end tell
        """
        return run(script)
    }

    private func run(_ script: String) -> BrowserRead {
        do {
            let result = try CommandRunner.run(
                "/usr/bin/osascript",
                arguments: ["-e", script],
                timeout: 20,
                allowBrowser: true
            )
            let combined = (result.stdout + "\n" + result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            if result.status != 0 {
                let lower = combined.lowercased()
                if lower.contains("not allowed") || lower.contains("10004") || lower.contains("erraeeventnotpermitted") {
                    return .unavailable(L10n.t("error.geminiBrowserAutomation"))
                }
                if lower.contains("javascript") {
                    return .unavailable(L10n.t("error.geminiBrowserJS"))
                }
                if combined.contains("NOT_RUNNING") || lower.contains("application isn't running") {
                    return .skipped
                }
                return .unavailable(L10n.t("error.geminiRead"))
            }
            return GeminiUsageClient.reading(fromBrowserText: result.stdout)
        } catch {
            return .unavailable(error.localizedDescription)
        }
    }

    /// Synchronous usage query. AppleScript returns the page result only after this finishes.
    private static let javascript = """
    (() => { const signature = '2/5lDNmBrHIZkSoin7wYb4bP/STTnKMgWgTsrorauoKeg='; const variables = {g1Request:{entrypoints:['GEMINI_USAGE_SETTINGS_UPGRADE_BANNER']},workspaceRequest:{recommendationsForSurfaceRequests:[]},includeUsageLimits:true}; const url = '/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery?query_signature=' + encodeURIComponent(signature) + '&variables=' + encodeURIComponent(JSON.stringify(variables)); const xhr = new XMLHttpRequest(); xhr.open('GET', url, false); xhr.withCredentials = true; xhr.send(null); return xhr.responseText || ''; })()
    """
}
