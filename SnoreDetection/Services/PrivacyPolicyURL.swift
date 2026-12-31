import Foundation

enum PrivacyPolicyURL {
    private static let supportedLanguageCodes = Set([
        "en", "es", "ca", "fr", "de", "it", "pt-BR",
        "ja", "ko", "zh-Hans", "zh-Hant", "nl", "sv",
        "da", "nb", "pl", "tr", "ar"
    ])

    static var current: URL? {
        let languagePath = languageCode.map { "\($0)/" } ?? ""
        return URL(string: "https://healthysleep.toha.cat/privacy/\(languagePath)")
    }

    private static var languageCode: String? {
        let preferredLanguage = (Locale.preferredLanguages.first ?? Locale.current.identifier)
            .replacingOccurrences(of: "_", with: "-")

        switch preferredLanguage {
        case "pt-BR", "pt":
            return "pt-BR"
        case "zh-Hans", "zh-CN", "zh-SG":
            return "zh-Hans"
        case "zh-Hant", "zh-TW", "zh-HK", "zh-MO":
            return "zh-Hant"
        case "nb", "no":
            return "nb"
        case "en":
            return nil
        default:
            let baseLanguage = preferredLanguage.split(separator: "-").first.map(String.init) ?? "en"

            guard supportedLanguageCodes.contains(baseLanguage), baseLanguage != "en" else {
                return nil
            }

            return baseLanguage
        }
    }
}
