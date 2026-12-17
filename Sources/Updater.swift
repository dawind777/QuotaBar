import AppKit
import Foundation

struct ReleaseInfo {
    let version: String
    let downloadURL: URL?
    let releaseURL: URL
}

enum UpdateState {
    case idle
    case checking
    case upToDate
    case available(ReleaseInfo)
    case installing
    case failed(String)
}

enum Updater {
    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    static func check(completion: @escaping (UpdateState) -> Void) {
        let endpoint = "https://github.com/\(Constants.githubRepo)/releases/latest"
        guard let url = URL(string: endpoint) else {
            DispatchQueue.main.async { completion(.failed(L10n.t("update.failed"))) }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15
        request.setValue("QuotaBar/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { _, response, error in
            if let error {
                DispatchQueue.main.async { completion(.failed(error.localizedDescription)) }
                return
            }
            guard let http = response as? HTTPURLResponse,
                  let finalURL = http.url
            else {
                DispatchQueue.main.async { completion(.failed(L10n.t("update.failed"))) }
                return
            }
            guard (200..<400).contains(http.statusCode) else {
                DispatchQueue.main.async { completion(.failed(L10n.t("update.failed"))) }
                return
            }

            let path = finalURL.path
            guard let tagRange = path.range(of: "/releases/tag/") else {
                // No release published yet (redirected to /releases).
                DispatchQueue.main.async { completion(.upToDate) }
                return
            }

            let rawTag = String(path[tagRange.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let latest = rawTag.replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
            let zipURL = URL(string: "https://github.com/\(Constants.githubRepo)/releases/download/\(rawTag)/QuotaBar.zip")

            let state: UpdateState = isNewer(latest, than: currentVersion)
                ? .available(ReleaseInfo(version: latest, downloadURL: zipURL, releaseURL: finalURL))
                : .upToDate
            DispatchQueue.main.async { completion(state) }
        }.resume()
    }

    static func install(_ release: ReleaseInfo, onError: @escaping (String) -> Void) {
        guard let downloadURL = release.downloadURL else {
            NSWorkspace.shared.open(release.releaseURL)
            return
        }

        let targetAppPath = Bundle.main.bundlePath
        guard targetAppPath.hasSuffix(".app") else {
            NSWorkspace.shared.open(release.releaseURL)
            return
        }

        URLSession.shared.downloadTask(with: downloadURL) { tempZip, response, error in
            if let error {
                DispatchQueue.main.async { onError(error.localizedDescription) }
                return
            }
            guard let tempZip,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode)
            else {
                DispatchQueue.main.async { onError(L10n.t("update.failed")) }
                return
            }

            do {
                let fm = FileManager.default
                let staging = fm.temporaryDirectory.appendingPathComponent("QuotaBar-Update-\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(at: staging, withIntermediateDirectories: true)

                let zipCopy = staging.appendingPathComponent("update.zip")
                try fm.copyItem(at: tempZip, to: zipCopy)

                let extractDir = staging.appendingPathComponent("extracted", isDirectory: true)
                try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

                let ditto = Process()
                ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                ditto.arguments = ["-xk", zipCopy.path, extractDir.path]
                try ditto.run()
                ditto.waitUntilExit()
                guard ditto.terminationStatus == 0 else {
                    throw NSError(domain: "Updater", code: Int(ditto.terminationStatus))
                }

                let contents = try fm.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: nil)
                guard let newApp = contents.first(where: { $0.pathExtension == "app" }) else {
                    throw NSError(domain: "Updater", code: 2)
                }

                let pid = ProcessInfo.processInfo.processIdentifier
                let script = """
                while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
                rm -rf "$1"
                mv "$2" "$1"
                open "$1"
                rm -rf "$3"
                """
                let helper = Process()
                helper.executableURL = URL(fileURLWithPath: "/bin/sh")
                helper.arguments = ["-c", script, "_", targetAppPath, newApp.path, staging.path]
                try helper.run()

                DispatchQueue.main.async {
                    NSApp.terminate(nil)
                }
            } catch {
                DispatchQueue.main.async { onError(error.localizedDescription) }
            }
        }.resume()
    }

    private static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        let a = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let b = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
