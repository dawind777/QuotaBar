import Foundation

/// Reads SuperGrok / Grok Build included usage from the CLI billing meter.
/// This endpoint is read-only and does not consume inference credits.
enum BillingClient {
    static func fetch(session: Session) throws -> UsageReading {
        let live = try AuthService.shared.validAccessToken(for: session)

        var req = URLRequest(url: URL(string: "\(Constants.proxyBase)/billing?format=credits")!)
        applyAuthHeaders(&req, token: live.accessToken, userID: live.userID)

        let (data, http) = try URLSession.shared.syncData(for: req)
        guard http.statusCode < 400 else {
            let msg = errorMessage(data) ?? L10n.t("error.billingHTTP", http.statusCode)
            throw AppError.network(msg)
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppError.network(L10n.t("error.billingParse"))
        }

        let config = (root["config"] as? [String: Any]) ?? [:]
        let period = (config["currentPeriod"] as? [String: Any]) ?? [:]

        guard let percent = double(config["creditUsagePercent"]) else {
            throw AppError.network(L10n.t("error.billingPercent"))
        }

        let products: [(String, Double)] = ((config["productUsage"] as? [[String: Any]]) ?? []).compactMap { item in
            guard let name = item["product"] as? String,
                  let value = double(item["usagePercent"])
            else { return nil }
            return (friendlyProduct(name), value)
        }

        let periodType = (period["type"] as? String) ?? ""
        let label: String
        if periodType.uppercased().contains("WEEK") {
            label = L10n.t("window.weekly")
        } else if periodType.uppercased().contains("MONTH") {
            label = L10n.t("window.monthly")
        } else {
            label = L10n.t("window.current")
        }

        return UsageReading(
            percent: min(100, max(0, percent)),
            periodEnd: ISODates.parse(period["end"] as? String),
            periodLabel: label,
            products: products,
            fetchedAt: Date()
        )
    }

    private static func double(_ value: Any?) -> Double? {
        if let n = value as? Double { return n }
        if let n = value as? Int { return Double(n) }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private static func errorMessage(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8)
        }
        return (obj["error"] as? String)
            ?? (obj["message"] as? String)
            ?? ((obj["error"] as? [String: Any])?["message"] as? String)
    }

    private static func friendlyProduct(_ raw: String) -> String {
        switch raw {
        case "GrokBuild", "PRODUCT_GROK_BUILD": return "Grok Build"
        case "GrokChat", "PRODUCT_GROK_CHAT": return "Grok Chat"
        case "GrokVoice", "PRODUCT_GROK_VOICE": return "Grok Voice"
        case "GrokImagine", "PRODUCT_GROK_IMAGINE": return "Grok Imagine"
        default:
            return raw
                .replacingOccurrences(of: "PRODUCT_", with: "")
                .replacingOccurrences(of: "_", with: " ")
        }
    }
}
