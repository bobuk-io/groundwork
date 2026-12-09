import Foundation

/// The steps of one or many fixes, put in the order they run: the person's own steps first, then
/// one root script (one password), then one window of the chosen terminal, then restarts, then places to open.
public struct Batch: Equatable, Sendable {
    public var own: [Step] = []
    public var root: [String] = []
    public var terminal: [String] = []
    public var restarts: [String] = []
    public var opens: [String] = []

    public init(_ steps: [Step]) {
        for step in steps {
            switch step {
            case .run, .append, .handler: own.append(step)
            case .root(let lines): root.append(lines)
            case .terminal(let lines): terminal.append(lines)
            case .restart(let name): if !restarts.contains(name) { restarts.append(name) }
            case .open(let url): if !opens.contains(url) { opens.append(url) }
            }
        }
    }

    public var isEmpty: Bool { own.isEmpty && root.isEmpty && terminal.isEmpty && restarts.isEmpty && opens.isEmpty }

    /// Stops at the first failing line, says each part as it starts.
    public var rootScript: String? {
        root.isEmpty ? nil : (["set -e"] + root).joined(separator: "\n")
    }

    /// A login shell, so Homebrew's PATH is there; the window stays with what happened.
    public var terminalScript: String? {
        guard !terminal.isEmpty else { return nil }
        let parts = terminal.map { "(\n\($0)\n) || failed=1" }
        return (["#!/bin/zsh -l", "failed=0", "clear", "echo " + Shell.quote(L10n.string("Groundwork: the steps that need you.")), "echo"] + parts + [
            "echo",
            "if [ $failed = 0 ]; then echo " + Shell.quote(L10n.string("Done. Back in Groundwork, press Check again.")) + "; else echo "
                + Shell.quote(L10n.string("Something failed: see above. Back in Groundwork, press Check again.")) + "; fi",
            // Ghostty, kitty and the like close the window when the script ends.
            "read -k 1 -s " + Shell.quote("?" + L10n.string("Press any key to close this window.")),
        ]).joined(separator: "\n")
    }
}

/// What running a batch did, a line a part.
public struct FixReport: Equatable, Sendable {
    public var lines: [String] = []
    public var failed = false

    mutating func say(_ line: String, failed: Bool = false) {
        lines.append(line)
        if failed { self.failed = true }
    }
}

public enum Fixer {
    public static func perform(_ batch: Batch, on system: System, terminal: TerminalApp = .appleTerminal) async -> FixReport {
        var report = FixReport()
        for step in batch.own {
            switch step {
            case .run(let executable, let arguments):
                let result = await system.run(executable, arguments, timeout: 120)
                let command = Shell.command((executable as NSString).lastPathComponent, arguments)
                if result.ok {
                    report.say("✓ \(command)")
                } else {
                    report.say("✗ \(command): \(firstLine(result.err) ?? "exit \(result.status)")", failed: true)
                }
            case .append(let text, let path):
                do {
                    try system.append(text, to: path)
                    report.say(L10n.string("✓ added to \(system.tilde(path))"))
                } catch {
                    report.say("✗ \(system.tilde(path)): \(error.localizedDescription)", failed: true)
                }
            case .handler(let bundleID, let name, let types):
                let refused = types.filter { !system.setDefaultApp(bundleID, for: $0) }
                if refused.isEmpty {
                    report.say(L10n.string("✓ code files open in \(name)"))
                } else {
                    report.say(L10n.string("✗ \(name) for \(refused.joined(separator: ", "))"), failed: true)
                }
            default:
                break
            }
        }
        if let script = batch.rootScript {
            let result = await system.runAsAdmin(script)
            if result.ok {
                report.say(L10n.string("✓ the steps with administrator rights"))
            } else if result.err.contains("-128") {
                report.say(L10n.string("✗ the steps with administrator rights: cancelled"), failed: true)
            } else {
                report.say(L10n.string("✗ the steps with administrator rights: \(firstLine(result.err) ?? "exit \(result.status)")"), failed: true)
            }
        }
        if let script = batch.terminalScript {
            let result = await system.runInTerminal(script, app: terminal)
            report.say(result.ok ? L10n.string("→ \(terminal.name) has the steps that need you") : L10n.string("✗ \(terminal.name) didn't open: \(firstLine(result.err) ?? "")"),
                       failed: !result.ok)
        }
        for name in batch.restarts {
            _ = await system.run("/usr/bin/killall", [name])
            report.say("↻ \(name)")
        }
        for url in batch.opens {
            _ = await system.open(url)
        }
        return report
    }

    static func firstLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
