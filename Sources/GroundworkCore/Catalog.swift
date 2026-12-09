import Foundation

/// Every check, in the order the window shows them.
public enum Catalog {
    public static let all: [any Check] = [
        SpotlightCheck(), TimeMachineCheck(), DeveloperToolsCheck(),
    ] + MacDefaults.all + [
        CommandLineToolsCheck(), HomebrewCheck(), BrewPackagesCheck(), TouchIDSudoCheck(),
        TerminalCheck(), EditorCheck(), EditorShellCheck(), CodeFilesCheck(),
        GitIdentityCheck(), GitDefaultsCheck(), GitIgnoreCheck(), SSHKeyCheck(), GitHubCLICheck(), DotfilesCheck(),
    ]

    public static func check(_ id: String) -> (any Check)? {
        all.first { $0.id == id }
    }
}

/// A check and what it found.
public struct CheckResult: Sendable {
    public var check: any Check
    public var finding: Finding
    public var skipped: Bool

    public init(check: any Check, finding: Finding, skipped: Bool) {
        self.check = check
        self.finding = finding
        self.skipped = skipped
    }

    /// The fix can run from here: needed, with steps, and not skipped.
    public var fixable: Bool { !skipped && finding.state.needsWork && !finding.steps.isEmpty }
}

public enum Inspection {
    /// Every check, side by side.
    public static func run(_ context: Context, checks: [any Check] = Catalog.all) async -> [CheckResult] {
        await withTaskGroup(of: (Int, Finding).self) { group in
            for (index, check) in checks.enumerated() {
                group.addTask { (index, await check.inspect(context)) }
            }
            var findings = [Finding?](repeating: nil, count: checks.count)
            for await (index, finding) in group { findings[index] = finding }
            return checks.enumerated().map { index, check in
                CheckResult(check: check, finding: findings[index]!, skipped: context.config.skipped.contains(check.id))
            }
        }
    }

    /// A report for a terminal: `Groundwork --check`.
    public static func text(_ results: [CheckResult]) -> String {
        var lines: [String] = []
        for group in CheckGroup.allCases {
            let mine = results.filter { $0.check.group == group }
            guard !mine.isEmpty else { continue }
            lines.append(group.title)
            for result in mine {
                let mark: String
                switch result.finding.state {
                case _ where result.skipped: mark = "–"
                case .ok: mark = "✓"
                case .needed: mark = "✗"
                case .manual: mark = "☐"
                case .blocked: mark = "…"
                case .off: mark = "–"
                }
                lines.append("  \(mark) \(result.check.title): \(result.skipped ? L10n.string("skipped") : result.finding.state.text)")
            }
        }
        let needed = results.filter(\.fixable).count
        lines.append("")
        lines.append(needed == 0 ? L10n.string("Nothing to fix.") : L10n.string("\(needed) to fix: open Groundwork and press Fix."))
        return lines.joined(separator: "\n")
    }
}
