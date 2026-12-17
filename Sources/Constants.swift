import Foundation

enum Constants {
    static let bundleID = "com.local.quotabar"
    static let githubRepo = "dawind777/QuotaBar"

    /// Public Grok CLI / Grok Build OAuth client (no secret).
    static let oauthClientID = "b1a00492-073a-47ea-816f-4c329264a828"
    static let oauthIssuer = "https://auth.x.ai"
    static let oauthScopes = "openid profile email offline_access grok-cli:access api:access"
    /// Required so the access token is accepted by cli-chat-proxy billing.
    static let oauthReferrer = "grok-build"
    static let oauthPlan = "generic"

    static let proxyBase = "https://cli-chat-proxy.grok.com/v1"
    static let tokenAuthHeader = "xai-grok-cli"
    static let clientVersion = "1.0.4"

    /// Billing is a read-only meter; polling it does not burn Grok Build credits.
    static let refreshInterval: TimeInterval = 5 * 60

    static let codexUsageURL = "https://chatgpt.com/backend-api/wham/usage"
    static let codexUserAgent = "codex-cli"
    static let cliTimeout: TimeInterval = 25
}
