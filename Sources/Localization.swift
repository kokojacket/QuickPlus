import Foundation

enum AppLanguage: String, CaseIterable {
  case system
  case simplifiedChinese = "zh-Hans"
  case english = "en"
  case japanese = "ja"

  static let preferenceKey = "QuickPlusInterfaceLanguage"

  static var current: AppLanguage {
    get {
      UserDefaults.standard.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .system
    }
    set {
      if newValue == .system {
        UserDefaults.standard.removeObject(forKey: preferenceKey)
      } else {
        UserDefaults.standard.set(newValue.rawValue, forKey: preferenceKey)
      }
    }
  }

  // Keep language names recognizable even after choosing an unfamiliar language.
  var displayName: String {
    switch self {
    case .system: return tr("systemLanguage")
    case .simplifiedChinese: return "简体中文"
    case .english: return "English"
    case .japanese: return "日本語"
    }
  }

  var bundle: Bundle {
    guard self != .system,
      let url = Bundle.main.url(forResource: rawValue, withExtension: "lproj"),
      let localization = Bundle(url: url)
    else { return .main }
    return localization
  }
}

func tr(_ key: String) -> String {
  let fallback = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
  return AppLanguage.current.bundle.localizedString(forKey: key, value: fallback, table: nil)
}
