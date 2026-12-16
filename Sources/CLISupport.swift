import Foundation

enum CLILocator {
    static func codex() -> String? {
        firstExisting([
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            home("Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"),
            "/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex",
            home(".local/bin/codex"),
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
        ]) ?? which("codex")
    }

    static func agy() -> String? {
        firstExisting([
            home(".gemini/bin/agy"),
            home(".local/bin/agy"),
            "/Applications/Gemini.app/Contents/Helpers/agy",
            home("Applications/Gemini.app/Contents/Helpers/agy"),
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
        ]) ?? which("agy")
    }

    private static func home(_ relative: String) -> String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(relative).path
    }

    private static func firstExisting(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func which(_ name: String) -> String? {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for dir in path.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent(name).path
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }
}

enum CommandRunner {
    static func run(
        _ launchPath: String,
        arguments: [String],
        timeout: TimeInterval,
        extraEnv: [String: String] = [:],
        allowBrowser: Bool = false
    ) throws -> (status: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.environment = allowBrowser
            ? ProcessInfo.processInfo.environment.merging(extraEnv) { _, new in new }
            : guardedEnvironment(extraEnv)

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        try process.run()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            process.waitUntilExit()
            group.leave()
        }
        if group.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            throw AppError.network(L10n.t("error.cliTimeout", URL(fileURLWithPath: launchPath).lastPathComponent))
        }

        let out = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (process.terminationStatus, out, err)
    }

    /// Keep helper CLIs from opening a browser sign-in during a background refresh.
    static func guardedEnvironment(_ extra: [String: String] = [:]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["BROWSER"] = "/usr/bin/false"
        for (key, value) in extra { env[key] = value }
        return env
    }
}

enum JSONValue {
    static func double(_ value: Any?) -> Double? {
        if let n = value as? Double { return n }
        if let n = value as? Int { return Double(n) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    static func date(unix value: Any?) -> Date? {
        guard let seconds = double(value), seconds > 0 else { return nil }
        // Codex reset stamps are seconds; ignore obvious millisecond values.
        let interval = seconds > 10_000_000_000 ? seconds / 1000 : seconds
        return Date(timeIntervalSince1970: interval)
    }

    static func windowLabel(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return L10n.t("window.current") }
        if minutes >= 28 * 24 * 60 { return L10n.t("window.monthly") }
        if minutes >= 6 * 24 * 60 { return L10n.t("window.weekly") }
        if minutes == 5 * 60 { return L10n.t("window.fiveHour") }
        if minutes % (24 * 60) == 0 { return L10n.t("window.days", minutes / (24 * 60)) }
        if minutes % 60 == 0 { return L10n.t("window.hours", minutes / 60) }
        return L10n.t("window.minutes", minutes)
    }

    static func clampPercent(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}
