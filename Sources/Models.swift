import Foundation

struct Session: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var userID: String
    var email: String

    var needsRefresh: Bool {
        expiresAt.timeIntervalSinceNow < 120
    }
}

struct UsageReading: Equatable {
    var percent: Double
    var periodEnd: Date?
    var periodLabel: String
    var products: [(name: String, percent: Double)]
    var fetchedAt: Date

    static func == (lhs: UsageReading, rhs: UsageReading) -> Bool {
        lhs.percent == rhs.percent
            && lhs.periodEnd == rhs.periodEnd
            && lhs.periodLabel == rhs.periodLabel
            && lhs.fetchedAt == rhs.fetchedAt
            && lhs.products.map(\.name) == rhs.products.map(\.name)
            && lhs.products.map(\.percent) == rhs.products.map(\.percent)
    }
}

struct QuotaWindow: Equatable {
    var name: String
    var percent: Double
    var resetsAt: Date?
}

/// One provider's latest meter. `percent` is the tightest used window.
struct ProviderReading: Equatable {
    var id: String
    var shortName: String
    var title: String
    var percent: Double?
    var windows: [QuotaWindow]
    var detail: String?
    var fetchedAt: Date?

    static func unavailable(id: String, shortName: String, title: String, detail: String) -> ProviderReading {
        ProviderReading(
            id: id,
            shortName: shortName,
            title: title,
            percent: nil,
            windows: [],
            detail: detail,
            fetchedAt: nil
        )
    }
}

struct UsageBoard: Equatable {
    var grok: ProviderReading
    var codex: ProviderReading
    var gemini: ProviderReading

    var providers: [ProviderReading] { [grok, codex, gemini] }

    static let empty = UsageBoard(
        grok: .unavailable(id: "grok", shortName: "Grok", title: L10n.t("provider.grok"), detail: L10n.t("status.notSignedIn")),
        codex: .unavailable(id: "codex", shortName: "Codex", title: L10n.t("provider.codex"), detail: L10n.t("status.notSignedIn")),
        gemini: .unavailable(id: "gemini", shortName: "Gemini", title: L10n.t("provider.gemini"), detail: L10n.t("status.notSignedIn"))
    )
}

enum AppError: LocalizedError {
    case notSignedIn
    case loginTimeout
    case oauth(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return L10n.t("error.notSignedInGrok")
        case .loginTimeout: return L10n.t("error.loginTimeout")
        case .oauth(let message), .network(let message): return message
        }
    }
}
