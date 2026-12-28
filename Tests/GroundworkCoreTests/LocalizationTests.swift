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
}
