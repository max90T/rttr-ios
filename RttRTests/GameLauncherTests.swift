import Foundation
import Testing
@testable import RttR

struct GameLauncherTests {
    @Test
    func mapsCommonSystemLanguagesToGameCodes() {
        #expect(GameLauncher.preferredGameLanguage(from: ["de-DE"]) == "de")
        #expect(GameLauncher.preferredGameLanguage(from: ["de-AT", "en-US"]) == "de")
        #expect(GameLauncher.preferredGameLanguage(from: ["en-US"]) == "en")
        #expect(GameLauncher.preferredGameLanguage(from: ["en-GB"]) == "en_GB")
        #expect(GameLauncher.preferredGameLanguage(from: ["fr-FR"]) == "fr")
        #expect(GameLauncher.preferredGameLanguage(from: ["es-ES"]) == "es")
        #expect(GameLauncher.preferredGameLanguage(from: ["it-IT"]) == "it")
        #expect(GameLauncher.preferredGameLanguage(from: ["pt-PT"]) == "pt")
        #expect(GameLauncher.preferredGameLanguage(from: ["pt-BR"]) == "pt_BR")
        #expect(GameLauncher.preferredGameLanguage(from: ["nl-NL"]) == "nl")
        #expect(GameLauncher.preferredGameLanguage(from: ["pl-PL"]) == "pl")
        #expect(GameLauncher.preferredGameLanguage(from: ["cs-CZ"]) == "cs")
        #expect(GameLauncher.preferredGameLanguage(from: ["sk-SK"]) == "sk")
        #expect(GameLauncher.preferredGameLanguage(from: ["sl-SI"]) == "sl")
        #expect(GameLauncher.preferredGameLanguage(from: ["hu-HU"]) == "hu")
        #expect(GameLauncher.preferredGameLanguage(from: ["fi-FI"]) == "fi")
        #expect(GameLauncher.preferredGameLanguage(from: ["sv-SE"]) == "sv")
        #expect(GameLauncher.preferredGameLanguage(from: ["nb-NO"]) == "nb")
        #expect(GameLauncher.preferredGameLanguage(from: ["no-NO"]) == "nb")
        #expect(GameLauncher.preferredGameLanguage(from: ["et-EE"]) == "et")
        #expect(GameLauncher.preferredGameLanguage(from: ["ru-RU"]) == "ru")
        #expect(GameLauncher.preferredGameLanguage(from: ["tr-TR"]) == "tr")
        #expect(GameLauncher.preferredGameLanguage(from: ["he-IL"]) == "he")
        #expect(GameLauncher.preferredGameLanguage(from: ["zh-Hans-CN"]) == "zh_CN")
        #expect(GameLauncher.preferredGameLanguage(from: ["zh-Hans-DE"]) == "zh_CN")
        #expect(GameLauncher.preferredGameLanguage(from: ["ko-KR"]) == "ko")
        #expect(GameLauncher.preferredGameLanguage(from: ["lt-LT"]) == "lt")
        #expect(GameLauncher.preferredGameLanguage(from: ["ka-GE"]) == "ka")
        #expect(GameLauncher.preferredGameLanguage(from: ["lo-LA"]) == "lo")
        #expect(GameLauncher.preferredGameLanguage(from: ["nds-DE"]) == "nds")
        #expect(GameLauncher.preferredGameLanguage(from: ["la"]) == "la")
    }

    @Test
    func skipsUnsupportedLanguagesAndFallsBackToEnglish() {
        #expect(GameLauncher.preferredGameLanguage(from: ["zh-Hant-TW", "de-DE"]) == "de")
        #expect(GameLauncher.preferredGameLanguage(from: ["ja-JP", "fr-CA"]) == "fr")
        #expect(GameLauncher.preferredGameLanguage(from: ["ja-JP"]) == "en")
        #expect(GameLauncher.preferredGameLanguage(from: []) == "en")
    }

    @Test
    func appBundleProvidesGameLocalizations() {
        let localizations = Set(Bundle.main.localizations)
        let expected = [
            "en", "en-GB", "de", "fr", "es", "it", "pt", "pt-BR", "nl", "pl",
            "cs", "sk", "sl", "hu", "fi", "sv", "nb", "et", "ru", "tr",
            "he", "zh-Hans", "ko", "lt", "ka", "lo", "nds", "la",
        ]
        for code in expected {
            #expect(localizations.contains(code), "Missing localization \(code) in app bundle")
        }

        // Verify a translated importer string resolves via the compiled string catalog
        let germanBundle = Bundle.main.path(forResource: "de", ofType: "lproj").flatMap(Bundle.init(path:))
        let localized = germanBundle?.localizedString(
            forKey: "GOG Installer or ZIP Archive",
            value: nil,
            table: "Localizable"
        )
        #expect(localized == "GOG-Installer oder ZIP-Archiv")
    }
}
