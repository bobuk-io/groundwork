import Foundation
@testable import GroundworkCore
import Testing

@Suite struct PseudoTerminalTests {
    final class Box: @unchecked Sendable {
        let lock = NSLock()
        var data = Data()
        var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
    }

    /// A shell asks like `sudo` does: echo off, a line read, echo back on.
    @Test func aProgramHasATerminalAndAHiddenPrompt() async throws {
        let box = Box()
        let script = "tty; printf 'Secret: '; stty -echo; read x; stty echo; echo; echo got=${#x}; exit 3"
        let status: Int32 = await withCheckedContinuation { done in
            let terminal = PseudoTerminal(executable: "/bin/sh", arguments: ["-c", script], environment: ["PATH": "/usr/bin:/bin"],
                                          directory: NSTemporaryDirectory(),
                                          output: { data in box.lock.withLock { box.data.append(data) } },
                                          exit: { done.resume(returning: $0) })
            guard let terminal else { done.resume(returning: -1); return }
            Task {
                for _ in 0..<100 where !box.text.contains("Secret: ") { try? await Task.sleep(for: .milliseconds(20)) }
                try? await Task.sleep(for: .milliseconds(50))
                #expect(!terminal.echoes)
                terminal.send("hunter2\n")
                _ = terminal
            }
        }
        #expect(status == 3)
        let shown = TerminalText.clean(box.text)
        #expect(shown.hasPrefix("/dev/ttys"))
        #expect(shown.contains("got=7"))
        #expect(!shown.contains("hunter2"))
    }

    @Test func escapesCarriageReturnsAndBackspacesAreShownAsATerminalWould() {
        #expect(TerminalText.clean("\u{1B}[1mbold\u{1B}[0m\r\n10%\r50%\r100%\nab\u{08}c") == "bold\n100%\nac")
    }
}
