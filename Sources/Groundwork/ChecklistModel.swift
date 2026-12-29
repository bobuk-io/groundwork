import BobukCore
import Foundation
import GroundworkCore
import Observation

/// The checklist: what every check found, the person's choices, and the fixes running.
@MainActor @Observable final class ChecklistModel {
    private(set) var results: [CheckResult] = []
    private(set) var config: Config
    private(set) var checking = false
    /// Checks being fixed now.
    private(set) var fixing: Set<String> = []
    /// What the last fix did, a line a part.
    private(set) var report: [String] = []
    private(set) var reportFailed = false
    /// The config file can't be read: nothing is saved until the person fixes it.
    private(set) var configProblem: String?
    /// The terminals and editors on this Mac, for the pickers.
    private(set) var apps = InstalledApps()
    /// Groundwork's own terminal while the steps as administrator run, and after, until closed.
    var adminTerminal: MiniTerminal?
    /// The plan being shown. Opening or closing it changes nothing: only its Run does.
    var shownPlan: Plan?

    @ObservationIgnored private var system: System
    @ObservationIgnored private let store: JSONFileStore<Config>
    @ObservationIgnored private var facts: Facts?
    @ObservationIgnored private var typing: Task<Void, Never>?

    init(system: System = LiveSystem(), store: JSONFileStore<Config> = Config.store()) {
        self.system = system
        self.store = store
        switch store.load() {
        case .unreadable(let problem):
            config = Config()
            configProblem = problem.localizedDescription
        case let loaded:
            config = loaded.value ?? Config()
        }
        // On the real Mac, root steps run as sudo in Groundwork's own terminal.
        if var live = system as? LiveSystem {
            live.administrator = { [weak self] script in
                guard let self else { return .failed }
                return await self.runAsAdministrator(script)
            }
            self.system = live
        }
    }

    /// The script in a file of the person's (0700), `sudo sh` on it in the mini terminal.
    func runAsAdministrator(_ script: String) async -> Run {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Groundwork", isDirectory: true)
        let file = folder.appendingPathComponent("groundwork-root-\(UUID().uuidString.prefix(8)).sh")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SafeFile.write(Data(script.utf8), to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch {
            return Run(status: -1, err: error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let prompt = L("Password for %u:") + " "
        let session = MiniTerminal(command: "sudo sh " + Shell.quote(file.path))
        adminTerminal = session
        return await session.run("/usr/bin/sudo", ["-p", prompt, "/bin/sh", file.path], directory: NSHomeDirectory())
    }

    /// A made-up Mac for screenshots (`--demo`), with a fresh config in `file`: Ghostty and Zed chosen.
    static func demo(file: URL) -> ChecklistModel {
        let store = JSONFileStore<Config>(url: file) { Config() }
        try? store.save(Config(values: [Config.terminalKey: "ghostty", Config.editorKey: "zed"]))
        return ChecklistModel(system: DemoSystem(), store: store)
    }

    var needed: [CheckResult] { results.filter(\.fixable) }
    var busy: Bool { checking || !fixing.isEmpty }

    var readyCount: Int { results.filter(\.isReady).count }
    /// What remains: not ready, also when it is skipped, done by hand or waiting for something.
    var toDo: [CheckResult] { results.filter { !$0.isReady } }
    var toDoCount: Int { toDo.count }

    /// Where the steps that ask questions go.
    var terminal: TerminalApp {
        guard let facts else { return .appleTerminal }
        return Context(system: system, config: config, facts: facts).terminal
    }

    /// The checks a fix of these changes, in the window's order: what the plan shows and Run does.
    func plan(_ ids: [String]) -> [CheckResult] {
        CheckResult.selected(ids, in: results)
    }

    func summary(_ ids: [String]) -> PlanSummary {
        PlanSummary(ids, in: results, terminal: terminal)
    }

    /// Shows what a fix of these would do. Nothing runs.
    func showPlan(_ ids: [String]) {
        shownPlan = Plan(ids: ids)
    }

    func results(in group: CheckGroup) -> [CheckResult] {
        results.filter { $0.check.group == group }
    }

    /// Every check again; the facts too (Homebrew may have just been installed).
    func refresh() async {
        guard !checking else { return }
        checking = true
        let context = await Context.gather(system, config: config)
        facts = context.facts
        apps = context.facts.apps
        results = await Inspection.run(context)
        checking = false
    }

    /// One check again, with the facts already known.
    func refresh(_ id: String) async {
        await refresh(ids: [id])
    }

    /// Some checks again, with the facts already known.
    func refresh(ids: [String]) async {
        let facts: Facts
        if let known = self.facts { facts = known } else { facts = await Facts.gather(system) }
        self.facts = facts
        apps = facts.apps
        let checks = ids.compactMap(Catalog.check)
        let found = await Inspection.run(Context(system: system, config: config, facts: facts), checks: checks)
        for result in found {
            guard let index = results.firstIndex(where: { $0.check.id == result.check.id }) else { continue }
            results[index] = result
        }
    }

    func fix(_ ids: [String]) async {
        let chosen = plan(ids)
        guard !chosen.isEmpty else { return }
        fixing.formUnion(chosen.map(\.check.id))
        let outcome = await Fixer.perform(Batch(chosen.flatMap(\.finding.steps)), on: system, terminal: terminal)
        report = outcome.lines
        reportFailed = outcome.failed
        fixing.subtract(chosen.map(\.check.id))
        await refresh()
    }

    func fixAll() async {
        await fix(needed.map(\.check.id))
    }

    /// The steps of a hand-made check: open the place it is done in.
    func open(_ id: String) async {
        guard let result = results.first(where: { $0.check.id == id }) else { return }
        _ = await Fixer.perform(Batch(result.finding.steps), on: system, terminal: terminal)
    }

    func setSkipped(_ id: String, _ skipped: Bool) {
        update { config in
            if skipped { config.skipped.insert(id) } else { config.skipped.remove(id) }
        }
        if let index = results.firstIndex(where: { $0.check.id == id }) { results[index].skipped = skipped }
    }

    func setAcknowledged(_ id: String, _ done: Bool) {
        update { config in
            if done { config.acknowledged.insert(id) } else { config.acknowledged.remove(id) }
        }
        Task { await refresh(id) }
    }

    func value(_ key: String) -> String { config.values[key] ?? "" }

    /// A text typed for a check: saved, and the check looks again once typing pauses.
    func setValue(_ key: String, _ value: String, for id: String) {
        update { $0.values[key] = value }
        typing?.cancel()
        typing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.refresh(id)
        }
    }

    /// A choice from a list (the terminal, the editor): the checks of its group depend on it.
    func choose(_ key: String, _ value: String, for id: String) {
        update { $0.values[key] = value }
        guard let group = Catalog.check(id)?.group else { return }
        let ids = Catalog.all.filter { $0.group == group }.map(\.id)
        Task { await refresh(ids: ids) }
    }

    func setLists(formulae: [String], casks: [String], folders: [String]) {
        update { config in
            config.formulae = formulae
            config.casks = casks
            config.extraFolders = folders
        }
        // Typed a letter at a time in Settings: the checks look again once typing pauses.
        typing?.cancel()
        typing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    private func update(_ change: (inout Config) -> Void) {
        var next = config
        change(&next)
        guard next != config else { return }
        config = next
        guard configProblem == nil else { return }
        do {
            try store.save(next)
        } catch {
            configProblem = error.localizedDescription
        }
    }
}
