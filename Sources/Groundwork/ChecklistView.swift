import BobukCore
import BobukUI
import GroundworkCore
import SwiftUI

/// The one window: a readiness strip on top, then the punch list by course. Nothing changes on
/// the Mac until the person has seen the plan and pressed Run.
struct ChecklistView: View {
    @Bindable var model: ChecklistModel
    @Bindable var theme: ThemeStore
    @State private var showAll: Bool
    @State private var expanded: Set<String>
    /// `--demo --show plan`: the plan of every fix opens once the checks are done, for screenshots.
    private let opensPlan: Bool

    private var tokens: ThemeTokens { theme.tokens }
    private var palette: PickerPalette { theme.pickerPalette }

    init(model: ChecklistModel, theme: ThemeStore, showAll: Bool = false, expanded: Set<String> = [], opensPlan: Bool = false) {
        self.model = model
        self.theme = theme
        self.opensPlan = opensPlan
        _showAll = State(initialValue: showAll)
        _expanded = State(initialValue: expanded)
    }

    var body: some View {
        ScrollViewReader { scroller in
            VStack(spacing: 0) {
                header(scroller)
                if let problem = model.configProblem {
                    Text(L("Settings can't be read, so nothing is saved: \(problem)"))
                        .font(.system(size: 12))
                        .foregroundStyle(tokens.dangerColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }
                Rectangle().fill(tokens.lineColor).frame(height: 1)
                list
                if !model.report.isEmpty { ReportView(model: model, tokens: tokens) }
            }
            // Apart from the plan's sheet, which is closing as this one opens.
            .sheet(item: Binding(get: { model.adminTerminal }, set: { model.adminTerminal = $0 })) { session in
                MiniTerminalSheet(session: session, tokens: tokens, palette: palette) { model.adminTerminal = nil }
                    .interactiveDismissDisabled(session.running)
            }
        }
        .frame(minWidth: 620, minHeight: 520)
        .themedSurface(theme)
        .task {
            await model.refresh()
            if opensPlan { model.showPlan(model.needed.map(\.check.id)) }
        }
        .sheet(item: $model.shownPlan) { plan in
            PlanSheet(plan: plan, model: model, tokens: tokens, palette: palette) { model.shownPlan = nil }
        }
    }

    // MARK: Header

    private func header(_ scroller: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    summary
                    Spacer(minLength: 16)
                    BrickWall(model: model, tokens: tokens) { id in
                        if let result = model.results.first(where: { $0.check.id == id }), result.isReady { showAll = true }
                        expanded.insert(id)
                        DispatchQueue.main.async { scroller.scrollTo(id, anchor: .top) }
                    }
                }
                summary.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                Picker(L("Show"), selection: $showAll) {
                    Text(L("To do · \(model.toDo.count)")).tag(false)
                    Text(L("All · \(model.results.count)")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 10)
                if model.busy { ProgressView().controlSize(.small) }
                Button(L("Check again")) { Task { await model.refresh() } }
                    .buttonStyle(QuietButtonStyle(palette: palette))
                    .disabled(model.busy)
                    .keyboardShortcut("r", modifiers: .command)
                    .help(L("Look at the whole Mac again · ⌘R"))
                Button(L("View plan")) { model.showPlan(model.needed.map(\.check.id)) }
                    .buttonStyle(QuietButtonStyle(palette: palette, prominent: true))
                    .disabled(model.busy || model.needed.isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help(L("Shows every change of the selected checks: nothing runs until you press Run · ⌘↩"))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(headline).font(.system(size: 20, weight: .semibold))
            Text(subline).font(.system(size: 12)).foregroundStyle(tokens.mutedColor)
        }
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        if model.results.isEmpty { return L("Looking at this Mac…") }
        let left = model.toDoCount
        return left == 0 ? L("Ready for code") : L("\(left) to go")
    }

    private var subline: String {
        if model.results.isEmpty { return L("Nothing changes until you press Run.") }
        let skipped = model.results.filter(\.skipped).filter { !$0.isReady }.count
        let chosen = model.needed.count
        return ([L("\(model.readyCount) of \(model.results.count) ready")]
            + (chosen == 0 ? [] : [L("\(chosen) selected")])
            + (skipped == 0 ? [] : [L("\(skipped) skipped")])).joined(separator: " · ")
    }

    // MARK: List

    @ViewBuilder private var list: some View {
        if model.results.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text(L("Looking at this Mac…")).font(.system(size: 13)).foregroundStyle(tokens.mutedColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !showAll && model.toDo.isEmpty {
            VStack(spacing: 8) {
                Text(L("Nothing left to do")).font(.system(size: 15, weight: .semibold))
                Text(L("Every check passes, or is off by your choice."))
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedColor)
                Button(L("Show all checks")) { showAll = true }
                    .buttonStyle(QuietButtonStyle(palette: palette))
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(CheckGroup.allCases, id: \.self) { group in
                        let all = model.results(in: group)
                        let shown = showAll ? all : all.filter { !$0.isReady }
                        if !shown.isEmpty {
                            GroupSection(group: group, all: all, tokens: tokens) {
                                ForEach(Array(shown.enumerated()), id: \.element.check.id) { index, result in
                                    if index > 0 { Rectangle().fill(tokens.lineColor).frame(height: 1) }
                                    CheckRow(result: result, model: model, tokens: tokens, palette: palette,
                                             expanded: Binding(get: { expanded.contains(result.check.id) },
                                                               set: { if $0 { expanded.insert(result.check.id) } else { expanded.remove(result.check.id) } }),
                                             onPlan: { model.showPlan([result.check.id]) })
                                        .id(result.check.id)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 860)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

/// The checks of a plan: what View plan shows and Run changes.
struct Plan: Identifiable {
    let id = UUID()
    let ids: [String]
}

// MARK: Bricks

/// One brick of the wall: laid (ready), waiting, or set aside (skipped).
struct Brick: View {
    let result: CheckResult
    let tokens: ThemeTokens
    var width: CGFloat = 16
    var height: CGFloat = 7

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 1.5)
        Group {
            if result.isReady {
                shape.fill(tokens.accentColor)
            } else if result.skipped {
                shape.fill(tokens.lineColor)
            } else {
                shape.strokeBorder(tokens.mutedColor.opacity(0.7), lineWidth: 1)
            }
        }
        .frame(width: width, height: height)
    }
}

/// The readiness meter: a course of bricks for each group, laid in running bond. A brick shows
/// its check.
struct BrickWall: View {
    let model: ChecklistModel
    let tokens: ThemeTokens
    let show: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(CheckGroup.allCases.enumerated()), id: \.element) { index, group in
                HStack(spacing: 2) {
                    ForEach(model.results(in: group), id: \.check.id) { result in
                        Button { show(result.check.id) } label: { Brick(result: result, tokens: tokens) }
                            .buttonStyle(.plain)
                            .help(result.check.title)
                            .accessibilityLabel(result.check.title)
                            .accessibilityValue(result.isReady ? L("ready") : result.skipped ? L("skipped") : L("to do"))
                    }
                }
                .padding(.leading, index.isMultiple(of: 2) ? 0 : 9)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Checks"))
    }
}

/// A group's title, its own course of bricks, and its checks on one surface.
struct GroupSection<Content: View>: View {
    let group: CheckGroup
    let all: [CheckResult]
    let tokens: ThemeTokens
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MonoLabel(group.title, size: 10, tracking: 1.4)
                    .foregroundStyle(tokens.mutedColor)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(all, id: \.check.id) { Brick(result: $0, tokens: tokens, width: 9, height: 5) }
                }
                .accessibilityHidden(true)
                Text(L("\(all.filter(\.isReady).count) of \(all.count)"))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(tokens.mutedColor)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tokens.elevatedColor, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tokens.strokeColor, lineWidth: 1))
        }
    }
}

// MARK: Rows

/// The badge and the words of a place: in a row, its details and the plan.
extension Place {
    var symbol: String {
        switch self {
        case .you: "person"
        case .admin: "lock"
        case .terminal: "terminal"
        case .after: "arrow.clockwise"
        }
    }

    func title(_ terminal: TerminalApp) -> String {
        switch self {
        case .you: L("As you")
        case .admin: L("As administrator")
        case .terminal: L("In \(terminal.name)")
        case .after: L("Afterwards")
        }
    }

    func note(_ terminal: TerminalApp) -> String {
        switch self {
        case .you: L("Groundwork runs these itself, with your account.")
        case .admin: L("With sudo in Groundwork's own terminal: Touch ID or your password, once.")
        case .terminal: L("A \(terminal.name) window opens: it may ask you questions, or for your password.")
        case .after: L("Restarts happen by themselves. In a page or settings that open, you finish by hand.")
        }
    }

    /// Only the steps as administrator carry a risk of their own; the lock and the words say it too.
    var role: CommandRole { self == .admin ? .warning : .normal }
}

/// A step in words a person can check before it runs.
func describe(_ step: Step) -> String {
    let home = NSHomeDirectory()
    func tilde(_ path: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }
    switch step {
    case .run(let executable, let arguments): return Shell.command((executable as NSString).lastPathComponent, arguments)
    case .append(let text, let path):
        return L("add to \(tilde(path)):") + "\n" + text.trimmingCharacters(in: .newlines)
    case .handler(_, let name, let types):
        let names = types.compactMap { type in CodeFilesCheck.types.first { $0.type == type }.map { "." + $0.ext } }
        return L("open \(names.joined(separator: " ")) in \(name)")
    case .root(let script), .terminal(let script): return script
    case .open(let url): return L("open \(url)")
    case .restart(let name): return L("restart \(name)")
    }
}

/// One check: a checkbox (in or out of the plan), what it found, where a fix runs, and its details.
struct CheckRow: View {
    let result: CheckResult
    @Bindable var model: ChecklistModel
    let tokens: ThemeTokens
    let palette: PickerPalette
    @Binding var expanded: Bool
    /// Shows the plan of this check alone.
    let onPlan: () -> Void

    private var id: String { result.check.id }
    private var state: CheckState { result.finding.state }
    private var fixing: Bool { model.fixing.contains(id) }
    private var ready: Bool { result.isReady }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            lead.frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(result.check.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(result.skipped ? tokens.mutedColor : tokens.inkColor)
                Text(result.skipped ? L("Skipped: it stays out of the plan.") : state.text)
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                fields
                if !ready && !result.skipped && !result.finding.items.isEmpty {
                    AppTiles(paths: result.finding.items, tokens: tokens).padding(.top, 4)
                }
                if expanded { details }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .contextMenu {
            if result.fixable { Button(L("View plan"), action: onPlan) }
            if !ready { Button(result.skipped ? L("Include") : L("Skip")) { model.setSkipped(id, !result.skipped) } }
            Button(expanded ? L("Hide details") : L("Show details")) { expanded.toggle() }
        }
    }

    /// Opens the place in System Settings; when an app goes on a list there, the guide beside it
    /// shows how and has the icons to drag. Back in Groundwork, the check runs again.
    private func openSettings() {
        let finding = result.finding
        Task {
            await model.open(id)
            guard !finding.items.isEmpty else { return }
            DragGuide.shared.show(items: finding.items, steps: finding.steps, theme: .groundwork) { [model, id] in
                Task { await model.refresh(id) }
            }
        }
    }

    /// In or out of the next plan; a mark when there is nothing to choose.
    @ViewBuilder private var lead: some View {
        if !ready {
            Toggle(result.check.title, isOn: Binding(get: { !result.skipped }, set: { model.setSkipped(id, !$0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(result.skipped ? L("Skipped: it stays out of the plan.")
                    : result.fixable ? L("Selected: it is in the plan.")
                    : L("Not in the plan: it is done by hand, or waits for something else."))
        } else if case .ok = state {
            GlyphImage(.check, size: 13, weight: 2).foregroundStyle(tokens.successColor)
                .accessibilityLabel(L("Ready"))
        } else {
            GlyphImage(.minus, size: 12).foregroundStyle(tokens.mutedColor)
                .accessibilityLabel(L("Off"))
        }
    }

    /// What the person types or picks for the check: shown while it matters, and always for a choice.
    @ViewBuilder private var fields: some View {
        let shown = result.check.fields.filter { !$0.options.isEmpty || (!state.isOK && !result.skipped) }
        if !shown.isEmpty {
            HStack(spacing: 8) {
                ForEach(shown, id: \.key) { field in
                    if field.options.isEmpty {
                        TextField(field.label, text: Binding(get: { model.value(field.key) },
                                                             set: { model.setValue(field.key, $0, for: id) }),
                                  prompt: Text(field.placeholder))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    } else {
                        ChoicePicker(field: field, model: model, checkID: id)
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(result.check.why)
                .font(.system(size: 12))
                .foregroundStyle(tokens.inkColor)
                .fixedSize(horizontal: false, vertical: true)
            if !result.finding.steps.isEmpty && !ready {
                ForEach(Place.of(result.finding.steps), id: \.self) { place in
                    VStack(alignment: .leading, spacing: 3) {
                        Label(place.title(model.terminal), systemImage: place.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(tokens.mutedColor)
                        ForEach(Array(result.finding.steps.filter { Place($0) == place }.enumerated()), id: \.offset) { _, step in
                            CommandText(text: describe(step), tokens: tokens)
                        }
                    }
                }
            }
            if !ready {
                Button(result.skipped ? L("Include") : L("Skip")) { model.setSkipped(id, !result.skipped) }
                    .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                    .help(result.skipped ? L("Takes it off the skipped list.") : L("Leaves it out of the plan."))
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder private var trailing: some View {
        HStack(spacing: 6) {
            if fixing {
                ProgressView().controlSize(.small)
            } else if !result.skipped {
                if result.fixable {
                    HStack(spacing: 4) {
                        ForEach(Place.of(result.finding.steps), id: \.self) { place in
                            Image(systemName: place.symbol)
                                .font(.system(size: 10))
                                .foregroundStyle(tokens.mutedColor)
                                .help(place.title(model.terminal))
                        }
                    }
                    .accessibilityHidden(true)
                    Button(L("View plan"), action: onPlan)
                        .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                        .disabled(model.busy)
                        .help(L("Shows what this check changes: nothing runs until you press Run."))
                        .accessibilityLabel(L("View plan: \(result.check.title)"))
                } else {
                    switch state {
                    case .manual:
                        Button(L("Open")) { openSettings() }
                            .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                        if result.finding.marks {
                            Button(L("Mark done")) { model.setAcknowledged(id, true) }
                                .buttonStyle(QuietButtonStyle(palette: palette, prominent: true, height: 24))
                        }
                    case .blocked where !result.finding.steps.isEmpty:
                        Button(L("Open Settings")) { openSettings() }
                            .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                    case .ok where model.config.acknowledged.contains(id):
                        Button(L("Not done")) { model.setAcknowledged(id, false) }
                            .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                    default:
                        EmptyView()
                    }
                }
            }
            Button { expanded.toggle() } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .foregroundStyle(tokens.mutedColor)
                    .frame(width: 20, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? L("Hide details") : L("Show details"))
            .help(expanded ? L("Hide details") : L("Why it matters, and what its plan runs"))
        }
    }
}

/// Apps to drag into a list of System Settings (Full Disk Access, Developer Tools): their icons,
/// dragged as files, as the lists' own + would pick them.
struct AppTiles: View {
    let paths: [String]
    let tokens: ThemeTokens

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FlowLayout(spacing: 8) {
                ForEach(paths, id: \.self) { AppTile(path: $0, tokens: tokens) }
            }
            Text(paths.count == 1 ? L("Drag it into the list in System Settings.") : L("Drag them into the list in System Settings."))
                .font(.system(size: 11))
                .foregroundStyle(tokens.mutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A list to choose from (the terminal, the editor): what is on this Mac first.
struct ChoicePicker: View {
    let field: Field
    @Bindable var model: ChecklistModel
    let checkID: String

    private var isTerminal: Bool { field.key == Config.terminalKey }

    private func installed(_ option: Field.Option) -> Bool {
        isTerminal ? model.apps.terminals[option.id] != nil : model.apps.editors[option.id] != nil
    }

    var body: some View {
        let here = field.options.filter(installed), elsewhere = field.options.filter { !installed($0) }
        let current = model.value(field.key)
        Picker(field.label, selection: Binding(get: { current.isEmpty && isTerminal ? TerminalApp.appleTerminal.id : current },
                                               set: { model.choose(field.key, $0, for: checkID) })) {
            if current.isEmpty && !isTerminal {
                Text(L("Choose…")).tag("")
            }
            if !here.isEmpty {
                Section(L("On this Mac")) { ForEach(here) { Text($0.name).tag($0.id) } }
            }
            if !elsewhere.isEmpty {
                Section(L("Not installed: the plan installs it")) { ForEach(elsewhere) { Text($0.name).tag($0.id) } }
            }
        }
        .pickerStyle(.menu)
        .font(.system(size: 12))
        .fixedSize()
    }
}

/// A command or a file's lines, as they will run: monospaced, selectable, never cut. `copy` adds a
/// button that takes the whole text.
struct CommandText: View {
    let text: String
    let tokens: ThemeTokens
    var palette: PickerPalette?
    var copy: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(text)
                .scaledFont(size: 11, design: .monospaced)
                .foregroundStyle(tokens.inkColor)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let copy, let palette {
                Button(L("Copy"), action: copy)
                    .buttonStyle(QuietButtonStyle(palette: palette, height: 20))
                    .fixedSize()
                    .padding(.vertical, 3)
                    .help(L("Copies the whole text. Nothing runs."))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, copy == nil ? 8 : 4)
        .background(tokens.fieldColor, in: RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: Plan

/// Every change of a plan, by where it runs, before anything runs: the summary, then each step.
struct PlanSheet: View {
    let plan: Plan
    @Bindable var model: ChecklistModel
    let tokens: ThemeTokens
    let palette: PickerPalette
    /// Where Copy puts a command; tests pass their own.
    var pasteboard: NSPasteboard = .general
    let close: () -> Void
    @Environment(\.panelTextScale) private var scale

    /// Wider for larger text, and still narrower than a small screen.
    static func width(_ scale: CGFloat) -> CGFloat { min(max(600 * scale, 600), 960) }

    var body: some View {
        let checks = model.plan(plan.ids)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(checks.isEmpty ? L("Nothing to run")
                    : checks.count == 1 ? L("Plan: \(checks[0].check.title)") : L(checks.count, "Plan for %@ check|Plan for %@ checks"))
                    .scaledFont(size: 17, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(checks.isEmpty ? L("No selected check needs a change now.") : L("This is everything Groundwork will do. Nothing has run yet."))
                    .scaledFont(size: 12)
                    .foregroundStyle(tokens.mutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            Rectangle().fill(tokens.lineColor).frame(height: 1)
            ScrollView {
                PlanContent(checks: checks, summary: model.summary(plan.ids), tokens: tokens, palette: palette) { text in
                    pasteboard.clearContents()
                    pasteboard.setString(text, forType: .string)
                }
            }
            .frame(maxHeight: 440)
            Rectangle().fill(tokens.lineColor).frame(height: 1)
            HStack {
                Spacer()
                Button(L("Cancel"), action: close)
                    .buttonStyle(QuietButtonStyle(palette: palette))
                    .keyboardShortcut(.cancelAction)
                    .help(L("Closes the plan. Nothing runs · Esc"))
                Button(L("Run")) {
                    close()
                    Task { await model.fix(plan.ids) }
                }
                .buttonStyle(QuietButtonStyle(palette: palette, prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(checks.isEmpty || model.busy)
                .help(L("Makes the changes of this plan · ↩"))
            }
            .padding(16)
        }
        .frame(width: Self.width(scale))
        .background(tokens.panelColor)
        .foregroundStyle(tokens.inkColor)
    }
}

/// What the plan's sheet scrolls: the summary first, then every step in full, none folded away.
struct PlanContent: View {
    let checks: [CheckResult]
    let summary: PlanSummary
    let tokens: ThemeTokens
    let palette: PickerPalette
    let copy: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PlanSummaryView(summary: summary, tokens: tokens, palette: palette)
            ForEach(summary.groups.map(\.place), id: \.self) { place in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: place.symbol)
                            .scaledFont(size: 12)
                            .foregroundStyle(palette.riskColor(for: place.role).map(Color.init(nsColor:)) ?? tokens.accentColor)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.title(summary.terminal)).scaledFont(size: 13, weight: .semibold)
                            Text(place.note(summary.terminal))
                                .scaledFont(size: 12)
                                .foregroundStyle(tokens.mutedColor)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    ForEach(checks.filter { $0.finding.steps.contains { Place($0) == place } }, id: \.check.id) { result in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.check.title)
                                .scaledFont(size: 12, weight: .medium)
                                .fixedSize(horizontal: false, vertical: true)
                            ForEach(Array(result.finding.steps.filter { Place($0) == place }.enumerated()), id: \.offset) { _, step in
                                let text = describe(step)
                                CommandText(text: text, tokens: tokens, palette: palette) { copy(text) }
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How many checks, where they run, and what they ask of the person.
struct PlanSummaryView: View {
    let summary: PlanSummary
    let tokens: ThemeTokens
    let palette: PickerPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(summary.title)
                .scaledFont(size: 13, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !summary.groups.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(summary.groups, id: \.place) { group in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            line(group.place.title(summary.terminal), symbol: group.place.symbol, role: group.place.role)
                            Spacer(minLength: 12)
                            Text(L(group.checks, "%@ check|%@ checks")).scaledFont(size: 12).fixedSize()
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if let overlap = summary.overlap { note(overlap) }
                }
                Rectangle().fill(tokens.lineColor).frame(height: 1)
                VStack(alignment: .leading, spacing: 4) {
                    line(summary.administrator, symbol: administratorRole.symbolName ?? "checkmark", role: administratorRole)
                    line(summary.participation, symbol: summary.needsPerson ? "hand.raised" : "checkmark")
                    ForEach(summary.tasks, id: \.self) { task in
                        line(task, symbol: nil).padding(.leading, 12)
                    }
                    if let automatic = summary.automatic { line(automatic, symbol: "arrow.clockwise") }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tokens.elevatedColor, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tokens.strokeColor, lineWidth: 1))
    }

    private var administratorRole: CommandRole { summary.needsAdministrator ? .warning : .normal }

    /// The color only repeats what the symbol and the words say.
    private func line(_ text: String, symbol: String?, role: CommandRole = .normal) -> some View {
        SymbolLine(text: text, symbol: symbol,
                   ink: palette.riskColor(for: role).map(Color.init(nsColor:)) ?? tokens.inkColor)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .scaledFont(size: 11)
            .foregroundStyle(tokens.mutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A symbol (or a bullet) in a column of its own and a text that wraps beside it.
struct SymbolLine: View {
    let text: String
    let symbol: String?
    let ink: Color
    @Environment(\.panelTextScale) private var scale

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Group {
                if let symbol { Image(systemName: symbol).scaledFont(size: 11) } else { Text(verbatim: "•").scaledFont(size: 12) }
            }
            .frame(width: 16 * scale)
            .accessibilityHidden(true)
            Text(text)
                .scaledFont(size: 12)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ink)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Report

/// What the last Run did, a line a part.
struct ReportView: View {
    let model: ChecklistModel
    let tokens: ThemeTokens

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            MonoLabel(model.reportFailed ? L("Last run: something failed") : L("Last run"), size: 10, tracking: 1.4)
                .foregroundStyle(model.reportFailed ? tokens.dangerColor : tokens.mutedColor)
                .padding(.bottom, 4)
            ForEach(Array(model.report.suffix(8).enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(line.hasPrefix("✗") ? tokens.dangerColor : tokens.inkColor)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(tokens.elevatedColor)
        .overlay(alignment: .top) { Rectangle().fill(tokens.lineColor).frame(height: 1) }
    }
}
