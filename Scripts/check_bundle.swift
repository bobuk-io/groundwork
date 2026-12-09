#!/usr/bin/env swift
import Foundation

// Read-only release validation. It never launches Groundwork.
func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fputs("Bundle check failed: \(message)\n", stderr); exit(1) }
}
guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift Scripts/check_bundle.swift /path/to/Groundwork.app\n", stderr)
    exit(1)
}
let appURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
guard let app = Bundle(url: appURL), let resources = app.resourceURL else {
    fputs("Bundle check failed: not an app\n", stderr)
    exit(1)
}
require(app.bundleIdentifier == "io.bobuk.groundwork", "unexpected bundle identifier")
require(app.object(forInfoDictionaryKey: "LSUIElement") as? Bool != true, "Groundwork is a Dock app, not a menu-bar one")
require(app.object(forInfoDictionaryKey: "CFBundleIconFile") as? String == "Icon", "unexpected app icon reference")
let icon = (try? Data(contentsOf: resources.appendingPathComponent("Icon.icns"))) ?? Data()
require(icon.count > 8 && icon.prefix(4) == Data("icns".utf8), "invalid ICNS icon")
require(Set(app.localizations) == Set(["en", "ru", "uk"]), "unexpected app localizations")
require(app.developmentLocalization == "en", "English fallback missing")
guard let module = Bundle(url: resources.appendingPathComponent("Groundwork_GroundworkCore.bundle")) else {
    fputs("Bundle check failed: the localization bundle is missing\n", stderr)
    exit(1)
}
let expected = ["en": "Check again", "ru": "Проверить снова", "uk": "Перевірити знову"]
for language in ["en", "ru", "uk"] {
    guard let path = module.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else {
        fputs("Bundle check failed: no \(language).lproj\n", stderr)
        exit(1)
    }
    let title = String(localized: "Check again", bundle: bundle, locale: Locale(identifier: language))
    require(title == expected[language], "translation lookup failed for \(language)")
    print("\(language): \(title)")
}
for file in ["LICENSE", "THIRD_PARTY_NOTICES.md"] {
    require(FileManager.default.fileExists(atPath: resources.appendingPathComponent(file).path), "\(file) missing")
}
print("BUNDLE_CHECK_PASSED")
