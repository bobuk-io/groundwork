import BobukCore
import Foundation

/// Groundwork's words in English, Russian and Ukrainian. Resources are found next to the running
/// app, `swift run` or the test bundle (BobukKit's `AppBundle`); never `Bundle.module`, which
/// keeps the builder's checkout path inside the app.
public enum L10n {
    public static let supportedLanguages = ["en", "ru", "uk"]

    /// `Groundwork_GroundworkCore.bundle`, with every language.
    public static let resources: Bundle = {
        let name = "Groundwork_GroundworkCore.bundle"
        // Swift Testing loads the test bundle without telling `Bundle.allBundles`: the bundle this
        // code was loaded from knows where it is.
        let beside = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent().appendingPathComponent(name)
        guard let bundle = AppBundle.resourceBundle(named: name) ?? Bundle(url: beside) else {
            fatalError("Groundwork's localization resources are missing from the application.")
        }
        return bundle
    }()

    /// The `.lproj` of the language Groundwork speaks.
    public static let bundle: Bundle = {
        // The language is chosen here, not by Foundation: it matches a bundle's languages against
        // the main bundle's, and the `groundwork` command of the Homebrew cask is a symlink whose
        // main bundle is not the app, so every lookup fell back to English.
        // GROUNDWORK_LANGUAGE=ru draws previews and screenshots in one language, whatever the Mac's;
        // `swift run` and the tests speak English unless it is set.
        let chosen = L10n.language(environment: ProcessInfo.processInfo.environment["GROUNDWORK_LANGUAGE"],
                                   preferred: AppBundle.isPackaged ? Locale.preferredLanguages : ["en"])
        if let path = resources.path(forResource: chosen, ofType: "lproj"), let only = Bundle(path: path) {
            return only
        }
        return resources
    }()

    /// The language Groundwork speaks: `GROUNDWORK_LANGUAGE` when it names one of ours, otherwise
    /// the first of the person's languages that we have, otherwise English.
    public static func language(environment: String?, preferred: [String]) -> String {
        if let environment, supportedLanguages.contains(environment) { return environment }
        return Bundle.preferredLocalizations(from: supportedLanguages, forPreferences: preferred).first ?? "en"
    }

    private final class Marker {}

    public static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }
}
