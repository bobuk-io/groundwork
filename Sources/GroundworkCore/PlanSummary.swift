import Foundation

public extension CheckResult {
    /// All set, or nothing to do by the person's settings. Everything else remains: to fix, by
    /// hand, waiting for something, and skipped.
    var isReady: Bool {
        switch finding.state {
        case .ok, .off: true
        case .needed, .manual, .blocked: false
        }
    }

    /// The checks a plan of these ids changes, in the order of the checklist. The plan sheet, its
    /// summary and the run all take their checks from here.
    static func selected(_ ids: [String], in results: [CheckResult]) -> [CheckResult] {
        let wanted = Set(ids)
        return results.filter { wanted.contains($0.check.id) && $0.fixable }
    }
}

public extension Step {
    /// macOS answers this command with an installer of its own, in a window the person clicks through.
    var startsInstaller: Bool {
        guard case .run(let executable, let arguments) = self else { return false }
        return (executable as NSString).lastPathComponent == "xcode-select" && arguments.contains("--install")
    }
}

/// Where a step runs, in the order `Fixer` gets to it: the parts of a `Batch`.
public enum Place: CaseIterable, Hashable, Sendable {
    /// By Groundwork, with the person's own account.
    case you
    /// As root: `sudo` in Groundwork's own terminal, once for all of them.
    case admin
    /// In a window of the chosen terminal.
    case terminal
    /// Once the rest is done: a process restarts, a page or a pane of System Settings opens.
    case after

    public init(_ step: Step) {
        switch step {
        case .run, .append, .handler: self = .you
        case .root: self = .admin
        case .terminal: self = .terminal
        case .open, .restart: self = .after
        }
    }

    public static func of(_ steps: [Step]) -> [Place] {
        let found = Set(steps.map(Place.init))
        return allCases.filter(found.contains)
    }
}

/// A plan in a few lines, before anything runs: how many checks, where their steps run, and what
/// the person has to do. Only counts and words; it runs nothing.
public struct PlanSummary: Equatable, Sendable {
    public struct Group: Equatable, Sendable {
        public let place: Place
        /// Checks with at least one step here, each counted once.
        public let checks: Int
    }

    /// Where the steps that ask questions open.
    public let terminal: TerminalApp
    /// Every check of the list that isn't ready: selected or not, skipped, by hand, waiting.
    public let remaining: Int
    /// The checks of the plan, each counted once.
    public let selected: Int
    /// The places with steps, in running order. A check with steps in two places is in both.
    public let groups: [Group]

    /// `sudo` runs: Touch ID or the password, once.
    public let needsAdministrator: Bool
    public let asksInTerminal: Bool
    public let startsInstaller: Bool
    /// A page or a pane of System Settings opens for the person to finish in.
    public let opensPlaces: Bool
    public let restarts: Bool

    public init(_ ids: [String], in results: [CheckResult], terminal: TerminalApp) {
        let chosen = CheckResult.selected(ids, in: results)
        let steps = chosen.flatMap(\.finding.steps)
        self.terminal = terminal
        remaining = Set(results.filter { !$0.isReady }.map(\.check.id)).count
        selected = Set(chosen.map(\.check.id)).count
        groups = Place.of(steps).map { place in
            Group(place: place, checks: Set(chosen.filter { $0.finding.steps.contains { Place($0) == place } }.map(\.check.id)).count)
        }
        needsAdministrator = steps.contains { Place($0) == .admin }
        asksInTerminal = steps.contains { Place($0) == .terminal }
        startsInstaller = steps.contains(where: \.startsInstaller)
        opensPlaces = steps.contains { if case .open = $0 { true } else { false } }
        restarts = steps.contains { if case .restart = $0 { true } else { false } }
    }

    /// The person has something to do after Run.
    public var needsPerson: Bool { needsAdministrator || asksInTerminal || startsInstaller || opensPlaces }

    // MARK: Words

    public var title: String { L("Selected: \(selected) of \(remaining) remaining") }

    /// Said only when the numbers of the groups can add up to more than the plan has.
    public var overlap: String? {
        groups.count < 2 ? nil : L("One check can have steps in several places, so these numbers overlap.")
    }

    /// What asks for more rights. An installer in the terminal may do so by itself.
    public var administrator: String {
        if needsAdministrator { return L("Administrator rights: needed. sudo asks for them once, in Groundwork's own terminal.") }
        if asksInTerminal || startsInstaller {
            return L("Administrator rights: Groundwork doesn't need them here, but an installer may ask for your password itself.")
        }
        return L("Administrator rights: not needed.")
    }

    public var participation: String {
        needsPerson ? L("Your part: needed after you press Run.") : L("Your part: nothing after you press Run.")
    }

    /// What the person does, in running order.
    public var tasks: [String] {
        var lines: [String] = []
        if startsInstaller { lines.append(L("Go through the macOS installer in its own window. It may ask for your password.")) }
        if needsAdministrator { lines.append(L("Confirm the administrator steps with Touch ID or your password.")) }
        if asksInTerminal { lines.append(L("Answer the questions in \(terminal.name). An installer there may ask for your password too.")) }
        if opensPlaces { lines.append(L("Finish by hand in the pages or settings that open at the end.")) }
        return lines
    }

    /// What happens by itself, so nobody waits for a question about it.
    public var automatic: String? {
        restarts ? L("Automatic: Finder and the like restart by themselves.") : nil
    }
}
