import Foundation

enum L10n {
    static var locale: Locale {
        Locale(identifier: Locale.preferredLanguages.first ?? "zh-Hans")
    }

    static func t(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    static func t(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: t(key), locale: locale, arguments: arguments)
    }
}
