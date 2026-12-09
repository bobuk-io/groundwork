import BobukCore
import Foundation

/// Groundwork's words in English, Russian and Ukrainian. Resources are found next to the running
/// app, `swift run` or the test bundle (BobukKit's `AppBundle`); never `Bundle.module`, which
/// keeps the builder's checkout path inside the app.
public enum L10n {
    public static let supportedLanguages = ["en", "ru", "uk"]

    public static let bundle: Bundle = {
        let name = "Groundwork_GroundworkCore.bundle"
        // Swift Testing loads the test bundle without telling `Bundle.allBundles`: the bundle this
        // code was loaded from knows where it is.
        let beside = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent().appendingPathComponent(name)
        guard let bundle = AppBundle.resourceBundle(named: name) ?? Bundle(url: beside) else {
            fatalError("Groundwork's localization resources are missing from the application.")
        }
        return bundle
    }()

    private final class Marker {}

    public static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }
}
