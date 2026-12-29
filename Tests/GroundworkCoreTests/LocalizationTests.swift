import BobukCore
import Foundation
@testable import GroundworkCore
import Testing

/// Plural forms and the choice of the language are tested in BobukKit.
@Suite struct LocalizationTests {
    /// Every `L("…")` of the code, the same keys and values in every language.
    @Test func everyLanguageHasEveryStringWithItsPlaceholders() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let end = await ChildProcess.run(ChildProcessRequest(
            executable: "/usr/bin/python3", arguments: [root.path + "/Scripts/release/localize.py", "--check"],
            environment: ["PATH": "/usr/bin:/bin", "PYTHONDONTWRITEBYTECODE": "1"], workingDirectory: root.path, timeLimit: 30))
        #expect(end.end == .exited(0), "\(String(decoding: end.stdout, as: UTF8.self))")
    }

    @Test func aTranslationIsFoundWithItsNumbers() {
        let ready = 11, all = 26
        #expect(Speech("ru", bundle: L10n.bundle).say("\(ready) of \(all) ready") == "Готово 11 из 26")
        #expect(Speech("uk", bundle: L10n.bundle).table.count > 150)
        #expect(L10n.speech.code == AppLanguage.code)
    }

    /// The labels of the way from the checklist to a run, as a person reads them.
    @Test(arguments: [
        ("en", "View plan", "Run", "View plan: Homebrew"),
        ("ru", "Посмотреть план", "Запустить", "Посмотреть план: Homebrew"),
        ("uk", "Переглянути план", "Запустити", "Переглянути план: Homebrew"),
    ])
    func theActionsAreViewPlanAndRun(_ code: String, _ view: String, _ run: String, _ spoken: String) {
        let speech = Speech(code, bundle: L10n.bundle), name = "Homebrew"
        #expect(speech.say("View plan") == view && speech.say("Run") == run)
        #expect(speech.say("View plan: \(name)") == spoken)
        // Each hint of the plan names its button; the old Fix is in none of the texts.
        let bulk = speech.say("Shows every change of the selected checks: nothing runs until you press Run · ⌘↩")
        let single = speech.say("Shows what this check changes: nothing runs until you press Run.")
        #expect(bulk.contains(run) && bulk.hasSuffix("⌘↩") && single.contains(run))
        let count = 3
        #expect(speech.say("\(count) to fix: open Groundwork and press View plan.").contains(view))
        for text in speech.table.values {
            #expect(!["press Fix", "Fix…", "«Исправить»", "«Виправити»", "Исправить…", "Виправити…"].contains(where: text.contains), "\(text)")
        }
    }

    @Test func theHintsOfSkippingAndSelectionSpeakOfThePlan() {
        let hints: [(Phrase, String, String)] = [
            ("Selected: it is in the plan.", "Выбрано: это входит в план.", "Вибрано: це входить до плану."),
            ("Skipped: it stays out of the plan.", "Пропущено: в план это не входит.", "Пропущено: до плану це не входить."),
            ("Leaves it out of the plan.", "Не включает это в план.", "Не включає це до плану."),
            ("Why it matters, and what its plan runs", "Зачем это нужно и что запустит план", "Навіщо це потрібно і що запустить план"),
        ]
        for (phrase, russian, ukrainian) in hints {
            #expect(Speech("ru", bundle: L10n.bundle).say(phrase) == russian)
            #expect(Speech("uk", bundle: L10n.bundle).say(phrase) == ukrainian)
        }
        let one = 1, few = 3, many = 11
        #expect([one, few, many].map { Speech("ru", bundle: L10n.bundle).say($0, "%@ check|%@ checks") } == ["1 проверка", "3 проверки", "11 проверок"])
        #expect([one, few, many].map { Speech("uk", bundle: L10n.bundle).say($0, "%@ check|%@ checks") } == ["1 перевірка", "3 перевірки", "11 перевірок"])
    }

    /// The README tells the same way: View plan, the summary and every change, then Run.
    @Test func theReadmeFollowsTheButtons() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        let intro = try #require(readme.components(separatedBy: "## What it checks").first)
        let places = ["**View plan**", "summary", "Every change", "**Cancel**", "**Run**"].map { intro.range(of: $0)?.lowerBound }
        #expect(places.allSatisfy { $0 != nil } && places.compactMap { $0 } == places.compactMap { $0 }.sorted())
        #expect(!readme.contains("**Fix**"))
    }
}
