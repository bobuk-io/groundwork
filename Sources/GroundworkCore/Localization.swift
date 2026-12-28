import BobukCore

/// The words of Groundwork: English in the code, ru and uk in `Resources`. BobukKit chooses the language,
/// also for the `groundwork` command of the Homebrew cask, a symlink into the app.
/// `Scripts/release/localize.py` finds every `L("…")` in the code.
public enum L10n {
    static let bundle = "Groundwork_GroundworkCore.bundle"
    public static let speech = Speech(bundle: bundle)
}

public func L(_ phrase: Phrase) -> String { L10n.speech.say(phrase) }
/// A number with its word: `L(3, "%@ file|%@ files")`.
public func L(_ count: Int, _ phrase: Phrase) -> String { L10n.speech.say(count, phrase) }
