import Foundation
@testable import GroundworkCore
import Testing

@Suite struct LocalizationTests {
    func table(_ language: String) throws -> [String: String] {
        let path = try #require(L10n.resources.path(forResource: language, ofType: "lproj"))
        let url = URL(fileURLWithPath: path).appendingPathComponent("Localizable.strings")
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    @Test func everyLanguageHasEveryStringWithItsPlaceholders() throws {
        let english = try table("en")
        #expect(english.count > 150)
        let placeholder = try Regex("%(?:lld|@)")
        for language in ["ru", "uk"] {
            let translated = try table(language)
            #expect(Set(translated.keys) == Set(english.keys), "\(language) has other keys")
            for (key, value) in translated {
                #expect(key.matches(of: placeholder).map { String(key[$0.range]) }.sorted() == value.matches(of: placeholder).map { String(value[$0.range]) }.sorted(),
                        "\(language): \(key)")
            }
        }
    }

    @Test func aTranslationIsFoundWithItsNumbers() throws {
        let path = try #require(L10n.resources.path(forResource: "ru", ofType: "lproj"))
        let russian = try #require(Bundle(path: path))
        let ready = 11, all = 26
        #expect(String(localized: "\(ready) of \(all) ready", bundle: russian, locale: Locale(identifier: "ru")) == "Готово 11 из 26")
    }

    @Test func theLanguageIsTheFirstOfThePersonsThatWeHave() {
        #expect(L10n.language(environment: nil, preferred: ["uk-UA", "en-US"]) == "uk")
        #expect(L10n.language(environment: nil, preferred: ["de-DE", "ru-RU"]) == "ru")
        #expect(L10n.language(environment: nil, preferred: ["de-DE"]) == "en")
        #expect(L10n.language(environment: "ru", preferred: ["en-US"]) == "ru")
        #expect(L10n.language(environment: "de", preferred: ["uk"]) == "uk")
    }
}
