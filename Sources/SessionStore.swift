import Foundation

/// File-backed session store. Never uses Keychain.
enum SessionStore {
    private static var directoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("QuotaBar", isDirectory: true)
    }

    private static var legacyFileURLs: [URL] {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return ["AIUsageBar", "GrokUsageBar"].map {
            base.appendingPathComponent($0, isDirectory: true).appendingPathComponent("session.json")
        }
    }

    private static var fileURL: URL {
        directoryURL.appendingPathComponent("session.json")
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    static func save(_ session: Session) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try encoder.encode(session)
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: fileURL.path
        )
    }

    static func load() -> Session? {
        if let data = try? Data(contentsOf: fileURL),
           let session = try? decoder.decode(Session.self, from: data) {
            return session
        }
        for url in legacyFileURLs {
            if let data = try? Data(contentsOf: url),
               let session = try? decoder.decode(Session.self, from: data) {
                return session
            }
        }
        return nil
    }

    static func delete() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
