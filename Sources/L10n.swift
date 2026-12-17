import Foundation

enum L10n {
    private static var bundle: Bundle {
        let code = Preferences.languageCode
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let localized = Bundle(path: path) {
            return localized
        }
        return .main
    }

    static var locale: Locale {
        Locale(identifier: Preferences.languageCode)
    }

    static func t(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }

    static func t(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: t(key), locale: locale, arguments: arguments)
    }
}
