import AppKit
import CryptoKit
import Foundation
import Security

final class AuthService {
    static let shared = AuthService()

    private init() {}

    func loadSession() -> Session? {
        // File store only — never touch Keychain (avoids ACL prompts on rebuilds).
        if let cli = peekGrokCLISession() { return cli }
        return SessionStore.load()
    }

    func saveSession(_ session: Session) throws {
        try SessionStore.save(session)
    }

    func clearSession() {
        SessionStore.delete()
    }

    func validAccessToken(for session: Session) throws -> Session {
        if !session.needsRefresh { return session }
        guard let refresh = session.refreshToken, !refresh.isEmpty else {
            throw AppError.oauth("Session expired. Sign in again.")
        }
        let refreshed = try refreshSession(session, refreshToken: refresh)
        if refreshed != session {
            try saveSession(refreshed)
        }
        return refreshed
    }

    func signInWithBrowser(timeout: TimeInterval = 300) throws -> Session {
        let verifier = randomURLSafe(32)
        let challenge = sha256Base64URL(verifier)
        let state = randomURLSafe(16)
        let nonce = randomURLSafe(16)

        let server = LoopbackServer()
        let port = try server.start()
        defer { server.stop() }

        let redirect = "http://127.0.0.1:\(port)/callback"
        var comps = URLComponents(string: "\(Constants.oauthIssuer)/oauth2/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: Constants.oauthClientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "scope", value: Constants.oauthScopes),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "plan", value: Constants.oauthPlan),
            URLQueryItem(name: "referrer", value: Constants.oauthReferrer),
        ]
        guard let url = comps.url else { throw AppError.oauth("Could not build the sign-in URL.") }
        NSWorkspace.shared.open(url)

        let query = try server.waitForQuery(timeout: timeout)
        if let err = query["error"] {
            throw AppError.oauth(query["error_description"] ?? err)
        }
        guard query["state"] == state else { throw AppError.oauth("Login state mismatch.") }
        guard let code = query["code"], !code.isEmpty else {
            throw AppError.oauth("Sign-in did not return an authorization code.")
        }

        let tokens = try exchangeCode(code: code, verifier: verifier, redirect: redirect)
        let session = try sessionFromTokens(tokens)
        try saveSession(session)
        return session
    }

    private func refreshSession(_ session: Session, refreshToken: String) throws -> Session {
        let body = form([
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": Constants.oauthClientID,
        ])
        let tokens = try postToken(body)
        var next = try sessionFromTokens(tokens)
        if next.refreshToken == nil { next.refreshToken = refreshToken }
        if next.email.isEmpty { next.email = session.email }
        if next.userID.isEmpty { next.userID = session.userID }
        return next
    }

    private func exchangeCode(code: String, verifier: String, redirect: String) throws -> [String: Any] {
        let body = form([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirect,
            "client_id": Constants.oauthClientID,
            "code_verifier": verifier,
        ])
        return try postToken(body)
    }

    private func postToken(_ body: Data) throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "\(Constants.oauthIssuer)/oauth2/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        let (data, http) = try URLSession.shared.syncData(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppError.oauth("Token endpoint returned invalid JSON.")
        }
        if http.statusCode >= 400 {
            let desc = (obj["error_description"] as? String)
                ?? (obj["error"] as? String)
                ?? "HTTP \(http.statusCode)"
            throw AppError.oauth(desc)
        }
        return obj
    }

    private func sessionFromTokens(_ tokens: [String: Any]) throws -> Session {
        guard let access = tokens["access_token"] as? String, !access.isEmpty else {
            throw AppError.oauth("No access token returned.")
        }
        let refresh = tokens["refresh_token"] as? String
        let expiresIn = (tokens["expires_in"] as? Double)
            ?? Double((tokens["expires_in"] as? Int) ?? 3600)
        let claims = jwtClaims(tokens["id_token"] as? String)
        var userID = (claims?["sub"] as? String) ?? ""
        var email = (claims?["email"] as? String) ?? ""

        if let profile = try? fetchUser(accessToken: access, userID: userID) {
            if let id = profile["userId"] as? String, !id.isEmpty { userID = id }
            if let em = profile["email"] as? String, !em.isEmpty { email = em }
        }
        if userID.isEmpty { throw AppError.oauth("Signed in, but no user id was returned.") }

        return Session(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(expiresIn),
            userID: userID,
            email: email
        )
    }

    private func fetchUser(accessToken: String, userID: String) throws -> [String: Any]? {
        var req = URLRequest(url: URL(string: "\(Constants.proxyBase)/user")!)
        applyAuthHeaders(&req, token: accessToken, userID: userID)
        let (data, http) = try URLSession.shared.syncData(for: req)
        guard http.statusCode < 400,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj
    }

    private func peekGrokCLISession() -> Session? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".grok/auth.json")
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        for (_, value) in root {
            guard let rec = value as? [String: Any],
                  let access = rec["key"] as? String, !access.isEmpty,
                  let userID = rec["user_id"] as? String
            else { continue }
            let email = rec["email"] as? String ?? ""
            let refresh = rec["refresh_token"] as? String
            var expires = Date().addingTimeInterval(30 * 24 * 3600)
            if let raw = rec["expires_at"] as? String {
                expires = ISODates.parse(raw) ?? expires
            }
            return Session(
                accessToken: access,
                refreshToken: refresh,
                expiresAt: expires,
                userID: userID,
                email: email
            )
        }
        return nil
    }

    private func form(_ fields: [String: String]) -> Data {
        fields.map { "\(encode($0.key))=\(encode($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8) ?? Data()
    }

    private func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func randomURLSafe(_ bytes: Int) -> String {
        var buf = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &buf)
        return Data(buf).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func sha256Base64URL(_ value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func jwtClaims(_ token: String?) -> [String: Any]? {
        guard let token else { return nil }
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload.append("=") }
        guard let data = Data(base64Encoded: payload),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj
    }
}

func applyAuthHeaders(_ request: inout URLRequest, token: String, userID: String) {
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue(Constants.tokenAuthHeader, forHTTPHeaderField: "X-XAI-Token-Auth")
    request.setValue(userID.isEmpty ? "unknown" : userID, forHTTPHeaderField: "x-userid")
    request.setValue(Constants.clientVersion, forHTTPHeaderField: "x-grok-client-version")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
}
