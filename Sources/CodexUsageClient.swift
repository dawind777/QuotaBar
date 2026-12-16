import Foundation

/// ChatGPT / Codex plan limits. Prefers the signed-in Codex CLI app-server,
/// then the local `~/.codex/auth.json` session. Read-only; no model calls.
enum CodexUsageClient {
    static func fetch() -> ProviderReading {
        if let cli = CLILocator.codex() {
            do {
                return try fetchViaAppServer(cli)
            } catch {
                if let fallback = try? fetchViaAuthFile() {
                    return fallback
                }
                return .unavailable(
                    id: "codex",
                    shortName: "Codex",
                    title: L10n.t("provider.codex"),
                    detail: error.localizedDescription
                )
            }
        }
        do {
            return try fetchViaAuthFile()
        } catch {
            return .unavailable(
                id: "codex",
                shortName: "Codex",
                title: L10n.t("provider.codex"),
                detail: error.localizedDescription
            )
        }
    }

    private static func fetchViaAppServer(_ launchPath: String) throws -> ProviderReading {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = ["app-server"]
        process.environment = CommandRunner.guardedEnvironment()

        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let timeoutWork = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(
            deadline: .now() + Constants.cliTimeout,
            execute: timeoutWork
        )
        defer {
            timeoutWork.cancel()
            stdin.fileHandleForWriting.closeFile()
            if process.isRunning { process.terminate() }
        }

        func send(_ object: [String: Any]) throws {
            let data = try JSONSerialization.data(withJSONObject: object)
            stdin.fileHandleForWriting.write(data)
            stdin.fileHandleForWriting.write(Data([0x0A]))
        }

        try send([
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": [
                "clientInfo": [
                    "name": "grok-usage-bar",
                    "title": "Grok Usage Bar",
                    "version": "1.0.0",
                ],
            ],
        ])

        let handle = stdout.fileHandleForReading
        let deadline = Date().addingTimeInterval(Constants.cliTimeout)
        var buffer = Data()
        var initialized = false

        while Date() < deadline {
            let chunk = handle.availableData
            if chunk.isEmpty {
                if !process.isRunning { break }
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }
            buffer.append(chunk)
            while let range = buffer.range(of: Data([0x0A])) {
                let line = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
                    continue
                }
                let id = (message["id"] as? Int) ?? (message["id"] as? NSNumber)?.intValue
                if id == 1 {
                    if let error = message["error"] as? [String: Any] {
                        throw AppError.network((error["message"] as? String) ?? L10n.t("error.codexInit"))
                    }
                    if !initialized {
                        initialized = true
                        try send(["jsonrpc": "2.0", "method": "initialized", "params": [:]])
                        try send(["jsonrpc": "2.0", "id": 2, "method": "account/rateLimits/read", "params": [:]])
                    }
                } else if id == 2 {
                    if let error = message["error"] as? [String: Any] {
                        throw AppError.network((error["message"] as? String) ?? L10n.t("error.codexLimits"))
                    }
                    guard let result = message["result"] as? [String: Any] else {
                        throw AppError.network(L10n.t("error.codexEmpty"))
                    }
                    return try reading(fromAppServer: result)
                }
            }
        }

        let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        throw AppError.network(cleanCLIError(err) ?? L10n.t("error.codexLimits"))
    }

    private static func fetchViaAuthFile() throws -> ProviderReading {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/auth.json")
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = root["tokens"] as? [String: Any],
              let access = tokens["access_token"] as? String, !access.isEmpty
        else {
            throw AppError.network(L10n.t("error.codexSignIn"))
        }

        var req = URLRequest(url: URL(string: Constants.codexUsageURL)!)
        req.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        req.setValue(Constants.codexUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let account = tokens["account_id"] as? String, !account.isEmpty {
            req.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id")
        }

        let (body, http) = try URLSession.shared.syncData(for: req)
        guard http.statusCode < 400 else {
            throw AppError.network(L10n.t("error.codexHTTP", http.statusCode))
        }
        guard let json = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            throw AppError.network(L10n.t("error.codexParse"))
        }
        return try reading(fromUsageAPI: json)
    }

    private static func reading(fromAppServer result: [String: Any]) throws -> ProviderReading {
        let buckets = (result["rateLimitsByLimitId"] as? [String: Any]) ?? [:]
        let snapshot = (buckets["codex"] as? [String: Any])
            ?? (result["rateLimits"] as? [String: Any])
            ?? [:]
        var windows: [QuotaWindow] = []
        if let primary = snapshot["primary"] as? [String: Any],
           let window = window(fromAppServer: primary, fallback: L10n.t("window.current")) {
            windows.append(window)
        }
        if let secondary = snapshot["secondary"] as? [String: Any],
           let window = window(fromAppServer: secondary, fallback: L10n.t("window.secondary")) {
            windows.append(window)
        }
        guard let headline = windows.map(\.percent).max() else {
            throw AppError.network(L10n.t("error.codexNoWindows"))
        }
        let plan = (snapshot["planType"] as? String).map { L10n.t("provider.codexPlan", $0) }
        return ProviderReading(
            id: "codex",
            shortName: "Codex",
            title: L10n.t("provider.codex"),
            percent: headline,
            windows: windows,
            detail: plan,
            fetchedAt: Date()
        )
    }

    private static func window(fromAppServer raw: [String: Any], fallback: String) -> QuotaWindow? {
        guard let used = JSONValue.double(raw["usedPercent"]) else { return nil }
        let minutes = JSONValue.double(raw["windowDurationMins"]).map { Int($0) }
        return QuotaWindow(
            name: JSONValue.windowLabel(minutes: minutes) == L10n.t("window.current") ? fallback : JSONValue.windowLabel(minutes: minutes),
            percent: JSONValue.clampPercent(used),
            resetsAt: JSONValue.date(unix: raw["resetsAt"])
        )
    }

    private static func reading(fromUsageAPI root: [String: Any]) throws -> ProviderReading {
        let limit = (root["rate_limit"] as? [String: Any]) ?? [:]
        var windows: [QuotaWindow] = []
        if let primary = limit["primary_window"] as? [String: Any],
           let window = window(fromUsageAPI: primary) {
            windows.append(window)
        }
        if let secondary = limit["secondary_window"] as? [String: Any],
           let window = window(fromUsageAPI: secondary) {
            windows.append(window)
        }
        guard let headline = windows.map(\.percent).max() else {
            throw AppError.network(L10n.t("error.codexNoWindows"))
        }
        let plan = (root["plan_type"] as? String).map { L10n.t("provider.codexPlan", $0) }
        return ProviderReading(
            id: "codex",
            shortName: "Codex",
            title: L10n.t("provider.codex"),
            percent: headline,
            windows: windows,
            detail: plan,
            fetchedAt: Date()
        )
    }

    private static func window(fromUsageAPI raw: [String: Any]) -> QuotaWindow? {
        guard let used = JSONValue.double(raw["used_percent"]) else { return nil }
        let seconds = JSONValue.double(raw["limit_window_seconds"]).map { Int($0) }
        let minutes = seconds.map { $0 / 60 }
        var reset = JSONValue.date(unix: raw["reset_at"])
        if reset == nil, let after = JSONValue.double(raw["reset_after_seconds"]) {
            reset = Date().addingTimeInterval(after)
        }
        return QuotaWindow(
            name: JSONValue.windowLabel(minutes: minutes),
            percent: JSONValue.clampPercent(used),
            resetsAt: reset
        )
    }

    private static func cleanCLIError(_ raw: String) -> String? {
        let line = raw
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("WARNING:") }
        guard let line, !line.isEmpty else { return nil }
        if line.localizedCaseInsensitiveContains("auth") || line.localizedCaseInsensitiveContains("sign") {
            return L10n.t("error.codexSignIn")
        }
        return String(line.prefix(160))
    }
}
