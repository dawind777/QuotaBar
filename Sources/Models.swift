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

enum AppError: LocalizedError {
    case notSignedIn
    case loginTimeout
    case oauth(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Sign in to see Grok usage."
        case .loginTimeout: return "Sign-in timed out. Try again."
        case .oauth(let message), .network(let message): return message
        }
    }
}
