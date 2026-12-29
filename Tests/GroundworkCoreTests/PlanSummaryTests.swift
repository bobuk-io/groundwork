import Foundation
@testable import GroundworkCore
import Testing

private struct StubCheck: Check {
    let id: String
    let group = CheckGroup.tools
    var title: String { "Title of \(id)" }
    let why = ""
    func inspect(_ context: Context) async -> Finding { Finding(.ok("")) }
}

private func result(_ id: String, _ steps: [Step], state: CheckState = .needed("to do"), skipped: Bool = false) -> CheckResult {
    CheckResult(check: StubCheck(id: id), finding: Finding(state, steps: steps), skipped: skipped)
}

private let run = Step.run("/usr/bin/defaults", ["write", "d", "k", "1"])
private let append = Step.append("x\n", to: "/Users/ada/.zshrc")
private let handler = Step.handler("dev.zed.Zed", name: "Zed", types: ["public.json"])
private let root = Step.root("echo root")
private let terminal = Step.terminal("brew install jq")
private let open = Step.open("https://example.com")
private let restart = Step.restart("Finder")

@Suite struct PlanSummaryTests {
    private let ghostty = TerminalApp.with(id: "ghostty")

    private func summary(_ results: [CheckResult], ids: [String]? = nil) -> PlanSummary {
        PlanSummary(ids ?? results.map(\.check.id), in: results, terminal: ghostty)
    }

    private func counts(_ summary: PlanSummary) -> [Place: Int] {
        Dictionary(uniqueKeysWithValues: summary.groups.map { ($0.place, $0.checks) })
    }

    /// No `default`: a new kind of step doesn't compile here until its place is decided.
    private func expected(_ step: Step) -> Place {
        switch step {
        case .run, .append, .handler: .you
        case .root: .admin
        case .terminal: .terminal
        case .open, .restart: .after
        }
    }

    @Test(arguments: [run, append, handler, root, terminal, open, restart])
    func everyStepHasThePlaceItRunsIn(_ step: Step) {
        #expect(Place(step) == expected(step))
        let one = summary([result("a", [step])])
        #expect(one.selected == 1 && one.groups == [.init(place: expected(step), checks: 1)])
        #expect(one.needsAdministrator == (step == root) && one.asksInTerminal == (step == terminal))
        #expect(one.opensPlaces == (step == open) && one.restarts == (step == restart))
        #expect(one.needsPerson == [root, terminal, open].contains(step))
        #expect((one.automatic != nil) == (step == restart) && one.overlap == nil && !one.startsInstaller)
        // The part of the batch the fixer takes it from.
        let batch = Batch([step])
        #expect(!batch.own.isEmpty == (Place(step) == .you))
        #expect(!batch.root.isEmpty == (Place(step) == .admin))
        #expect(!batch.terminal.isEmpty == (Place(step) == .terminal))
        #expect((!batch.restarts.isEmpty || !batch.opens.isEmpty) == (Place(step) == .after))
    }

    /// The summary's order is the order in which a run touches the Mac.
    @Test func theGroupsStandInTheOrderOfTheRun() async {
        let mixed = [result("a", [restart, terminal]), result("b", [open, root, run])]
        #expect(summary(mixed).groups.map(\.place) == [.you, .admin, .terminal, .after])
        let system = FakeSystem()
        let report = await Fixer.perform(Batch(mixed.flatMap(\.finding.steps)), on: system, terminal: ghostty)
        #expect(system.ran == ["/usr/bin/defaults write d k 1", "/usr/bin/killall Finder"])
        #expect(system.adminScripts.count == 1 && system.terminalApps == ["ghostty"] && system.opened == ["https://example.com"])
        let order = ["defaults", "administrator", "Ghostty", "Finder"].map { word in report.lines.firstIndex { $0.contains(word) } ?? -1 }
        #expect(order == [0, 1, 2, 3], "\(report.lines)")
    }

    @Test func repeatedAndMixedStepsCountACheckOnceInEachPlace() {
        let plan = summary([result("a", [run, run, append, handler]), result("b", [run, root, root, terminal]),
                            result("c", [terminal, terminal, open, restart, restart])])
        #expect(plan.selected == 3)
        #expect(counts(plan) == [.you: 2, .admin: 1, .terminal: 2, .after: 1])
        #expect(plan.overlap != nil)
    }

    @Test func aDuplicateIDCountsOnceWithThePlacesOfBoth() {
        let twice = [result("a", [run]), result("a", [run, root]), result("b", [run])]
        let plan = summary(twice, ids: ["a", "a", "b", "b"])
        #expect(plan.selected == 2 && plan.remaining == 2)
        #expect(counts(plan) == [.you: 2, .admin: 1])
    }

    @Test func onlyFixableChecksAreSelectedAndEveryUnreadyOneRemains() {
        let all = [result("ok", [run], state: .ok("")), result("off", [run], state: .off("")), result("needed", [run]),
                   result("skipped", [root], skipped: true), result("manual", [open], state: .manual("")),
                   result("blocked", [open], state: .blocked("")), result("no steps", []), result("last", [terminal]),
                   result("skipped ready", [], state: .ok(""), skipped: true)]
        #expect(all.filter(\.isReady).map(\.check.id) == ["ok", "off", "skipped ready"])
        let plan = summary(all)
        #expect(plan.selected == 2 && plan.remaining == 6)
        #expect(counts(plan) == [.you: 1, .terminal: 1])
        #expect(!plan.needsAdministrator && !plan.opensPlaces)
        // The checklist's order, whatever the order of the request; an unknown id is nobody.
        #expect(CheckResult.selected(["last", "manual", "needed", "?"], in: all).map(\.check.id) == ["needed", "last"])
    }

    @Test func anEmptyAndASingleSelection() {
        let all = [result("a", [root]), result("b", [run])]
        let none = summary(all, ids: [])
        #expect(none.selected == 0 && none.remaining == 2 && none.groups.isEmpty && !none.needsPerson && none.tasks.isEmpty)
        #expect(none.title == "Selected: 0 of 2 remaining")
        let one = summary(all, ids: ["b"])
        #expect(one.title == "Selected: 1 of 2 remaining" && counts(one) == [.you: 1])
        #expect(one.administrator == "Administrator rights: not needed.")
        #expect(one.participation == "Your part: nothing after you press Run." && one.tasks.isEmpty)
    }

    @Test func theWordsSayWhoIsAskedAndWhere() {
        let everything = summary([result("a", [root, terminal, open, restart])])
        #expect(everything.administrator.hasPrefix("Administrator rights: needed.") && everything.administrator.contains("Groundwork's own terminal"))
        #expect(everything.participation == "Your part: needed after you press Run.")
        #expect(everything.tasks.count == 3)
        #expect(everything.tasks[1].contains("in Ghostty") && everything.tasks[1].contains("may ask for your password"))
        #expect(everything.tasks[2].contains("by hand") && everything.automatic?.contains("by themselves") == true)
        // A restart is nobody's work.
        #expect(!summary([result("a", [run, restart])]).needsPerson)
    }

    /// Homebrew's installer runs sudo itself: the summary never says no password will be asked.
    @Test func anInstallerMayAskForRights() async throws {
        let homebrew = await HomebrewCheck().inspect(.fake(FakeSystem(), brew: nil))
        let tools = await CommandLineToolsCheck().inspect(.fake(FakeSystem(), tools: false))
        #expect(tools.steps.map(\.startsInstaller) == [true])
        for finding in [homebrew, tools] {
            let plan = summary([CheckResult(check: StubCheck(id: "a"), finding: finding, skipped: false)])
            #expect(plan.selected == 1 && !plan.needsAdministrator && plan.needsPerson)
            #expect(plan.administrator.contains("may ask for your password"))
            #expect(plan.tasks.count == 1 && plan.tasks[0].contains("may ask for your password"))
        }
        #expect(!Step.run("/usr/bin/xcode-select", ["-p"]).startsInstaller && !Step.terminal("xcode-select --install").startsInstaller)
    }

    @Test(arguments: TerminalApp.all)
    func theChosenTerminalIsNamed(_ app: TerminalApp) {
        let plan = PlanSummary(["a"], in: [result("a", [terminal])], terminal: app)
        #expect(plan.terminal == app && plan.tasks.first?.contains("in \(app.name).") == true)
    }
}
