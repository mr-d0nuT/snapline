import Foundation

/// Runtime-switchable localization helper backed by native `.lproj` bundles
/// (`en`, `es`, `ca`, `zh-Hans`). Supports following macOS or overriding per app.
enum SnapLanguage: String, CaseIterable, Identifiable {
    case system
    case en
    case es
    case ca
    case zhHans = "zh-Hans"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .en: return "English"
        case .es: return "Español"
        case .ca: return "Català"
        case .zhHans: return "简体中文"
        }
    }

    static var current: SnapLanguage {
        get { SnapLanguage(rawValue: UserDefaults.standard.string(forKey: "snapline.language") ?? "system") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "snapline.language") }
    }

    static func bundle(for language: SnapLanguage) -> Bundle {
        guard language != .system,
              let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return .main
        }
        return bundle
    }
}

func L(_ key: String) -> String {
    SnapLanguage.bundle(for: SnapLanguage.current).localizedString(forKey: key, value: key, table: nil)
}
