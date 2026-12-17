import Foundation

enum Preferences {
    private static let defaults = UserDefaults.standard

    private enum Key {
        static let autoRefreshEnabled = "autoRefreshEnabled"
        static let refreshIntervalMinutes = "refreshIntervalMinutes"
        static let hiddenProviders = "hiddenProviders"
        static let languageCode = "languageCode"
    }

    static let intervalOptions: [Int] = [1, 5, 15, 30]
    static let allProviderIDs: [String] = ["grok", "codex", "gemini"]

    static var languageCode: String {
        get {
            if let saved = defaults.string(forKey: Key.languageCode),
               saved == "zh-Hans" || saved == "en" {
                return saved
            }
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh-hans"
            return preferred.hasPrefix("zh") ? "zh-Hans" : "en"
        }
        set {
            defaults.set(newValue, forKey: Key.languageCode)
        }
    }

    static var autoRefreshEnabled: Bool {
        get {
            if defaults.object(forKey: Key.autoRefreshEnabled) == nil {
                return true
            }
            return defaults.bool(forKey: Key.autoRefreshEnabled)
        }
        set {
            defaults.set(newValue, forKey: Key.autoRefreshEnabled)
        }
    }

    static var refreshIntervalMinutes: Int {
        get {
            let value = defaults.integer(forKey: Key.refreshIntervalMinutes)
            return intervalOptions.contains(value) ? value : 5
        }
        set {
            let clamped = intervalOptions.contains(newValue) ? newValue : 5
            defaults.set(clamped, forKey: Key.refreshIntervalMinutes)
        }
    }

    static var refreshInterval: TimeInterval {
        TimeInterval(refreshIntervalMinutes * 60)
    }

    static var hiddenProviders: Set<String> {
        get {
            Set(defaults.stringArray(forKey: Key.hiddenProviders) ?? [])
        }
        set {
            defaults.set(Array(newValue), forKey: Key.hiddenProviders)
        }
    }

    static func isProviderVisible(_ id: String) -> Bool {
        !hiddenProviders.contains(id)
    }

    @discardableResult
    static func toggleProvider(_ id: String) -> Bool {
        var hidden = hiddenProviders
        if hidden.contains(id) {
            hidden.remove(id)
        } else {
            // Keep at least one provider visible so the menu bar capsule is never empty.
            let remaining = allProviderIDs.filter { !hidden.contains($0) && $0 != id }
            guard !remaining.isEmpty else { return false }
            hidden.insert(id)
        }
        hiddenProviders = hidden
        return true
    }
}
