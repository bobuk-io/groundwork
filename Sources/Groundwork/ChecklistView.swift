import BobukCore
import BobukUI
import GroundworkCore
import SwiftUI

private func t(_ key: String.LocalizationValue) -> String { L10n.string(key) }

/// The one window: a readiness strip on top, then the punch list by course. Nothing changes on
/// the Mac until the person has seen the plan and pressed Run.
struct ChecklistView: View {
    @Bindable var model: ChecklistModel
    @Bindable var theme: ThemeStore
    @State private var showAll: Bool
    @State private var expanded: Set<String>
    @State private var plan: Plan?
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
                    Text(t("Settings can't be read, so nothing is saved: \(problem)"))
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
            if opensPlan { plan = Plan(ids: model.needed.map(\.check.id)) }
        }
        .sheet(item: $plan) { plan in
            PlanSheet(plan: plan, model: model, tokens: tokens, palette: palette) { self.plan = nil }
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
                        if let result = model.results.first(where: { $0.check.id == id }), ChecklistModel.isReady(result) { showAll = true }
                        expanded.insert(id)
                        DispatchQueue.main.async { scroller.scrollTo(id, anchor: .top) }
                    }
                }
                summary.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                Picker(t("Show"), selection: $showAll) {
                    Text(t("To do · \(model.toDo.count)")).tag(false)
                    Text(t("All · \(model.results.count)")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 10)
                if model.busy { ProgressView().controlSize(.small) }
                Button(t("Check again")) { Task { await model.refresh() } }
                    .buttonStyle(QuietButtonStyle(palette: palette))
                    .disabled(model.busy)
                    .keyboardShortcut("r", modifiers: .command)
                    .help(t("Look at the whole Mac again · ⌘R"))
                Button(model.needed.isEmpty ? t("Fix…") : t("Fix \(model.needed.count)…")) {
                    plan = Plan(ids: model.needed.map(\.check.id))
                }
                .buttonStyle(QuietButtonStyle(palette: palette, prominent: true))
                .disabled(model.busy || model.needed.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
                .help(t("Shows every change first: nothing runs until you press Run · ⌘↩"))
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
        if model.results.isEmpty { return t("Looking at this Mac…") }
        let left = model.toDoCount
        return left == 0 ? t("Ready for code") : t("\(left) to go")
    }

    private var subline: String {
        if model.results.isEmpty { return t("Nothing changes until you press Run.") }
        let skipped = model.results.filter(\.skipped).filter { !ChecklistModel.isReady($0) }.count
        let ready = t("\(model.readyCount) of \(model.results.count) ready")
        return skipped == 0 ? ready : ready + " · " + t("\(skipped) skipped")
    }

    // MARK: List

    @ViewBuilder private var list: some View {
        if model.results.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text(t("Looking at this Mac…")).font(.system(size: 13)).foregroundStyle(tokens.mutedColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !showAll && model.toDo.isEmpty {
            VStack(spacing: 8) {
                Text(t("Nothing left to do")).font(.system(size: 15, weight: .semibold))
                Text(t("Every check passes, or is off by your choice."))
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedColor)
                Button(t("Show all checks")) { showAll = true }
                    .buttonStyle(QuietButtonStyle(palette: palette))
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(CheckGroup.allCases, id: \.self) { group in
                        let all = model.results(in: group)
                        let shown = showAll ? all : all.filter { !ChecklistModel.isReady($0) }
                        if !shown.isEmpty {
                            GroupSection(group: group, all: all, tokens: tokens) {
                                ForEach(Array(shown.enumerated()), id: \.element.check.id) { index, result in
                                    if index > 0 { Rectangle().fill(tokens.lineColor).frame(height: 1) }
                                    CheckRow(result: result, model: model, tokens: tokens, palette: palette,
                                             expanded: Binding(get: { expanded.contains(result.check.id) },
                                                               set: { if $0 { expanded.insert(result.check.id) } else { expanded.remove(result.check.id) } }),
                                             onFix: { plan = Plan(ids: [result.check.id]) })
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

/// The checks a press of Fix would change.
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
            if ChecklistModel.isReady(result) {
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
                            .accessibilityValue(ChecklistModel.isReady(result) ? t("ready") : result.skipped ? t("skipped") : t("to do"))
                    }
                }
                .padding(.leading, index.isMultiple(of: 2) ? 0 : 9)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(t("Checks"))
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
                Text(t("\(all.filter(ChecklistModel.isReady).count) of \(all.count)"))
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

/// Where a step runs: the badge in a row, its details and the plan.
enum Place: CaseIterable {
    case you, admin, terminal, after

    init(_ step: Step) {
        switch step {
        case .run, .append, .handler: self = .you
        case .root: self = .admin
        case .terminal: self = .terminal
        case .open, .restart: self = .after
        }
    }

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
        case .you: t("As you")
        case .admin: t("As administrator")
        case .terminal: t("In \(terminal.name)")
        case .after: t("Then")
        }
    }

    func note(_ terminal: TerminalApp) -> String {
        switch self {
        case .you: t("Groundwork runs these itself.")
        case .admin: t("With sudo in Groundwork's own terminal: Touch ID or your password, once.")
        case .terminal: t("A \(terminal.name) window opens: it may ask you questions.")
        case .after: t("Finder and the like restart; pages open.")
        }
    }

    static func of(_ steps: [Step]) -> [Place] {
        let found = Set(steps.map(Place.init))
        return allCases.filter(found.contains)
    }
}

/// A step in words a person can check before it runs.
func describe(_ step: Step) -> String {
    let home = NSHomeDirectory()
    func tilde(_ path: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }
    switch step {
    case .run(let executable, let arguments): return Shell.command((executable as NSString).lastPathComponent, arguments)
    case .append(let text, let path):
        return t("add to \(tilde(path)):") + "\n" + text.trimmingCharacters(in: .newlines)
    case .handler(_, let name, let types):
        let names = types.compactMap { type in CodeFilesCheck.types.first { $0.type == type }.map { "." + $0.ext } }
        return t("open \(names.joined(separator: " ")) in \(name)")
    case .root(let script), .terminal(let script): return script
    case .open(let url): return t("open \(url)")
    case .restart(let name): return t("restart \(name)")
    }
}

/// One check: a checkbox (in or out of Fix), what it found, where a fix runs, and its details.
struct CheckRow: View {
    let result: CheckResult
    @Bindable var model: ChecklistModel
    let tokens: ThemeTokens
    let palette: PickerPalette
    @Binding var expanded: Bool
    let onFix: () -> Void

    private var id: String { result.check.id }
    private var state: CheckState { result.finding.state }
    private var fixing: Bool { model.fixing.contains(id) }
    private var ready: Bool { ChecklistModel.isReady(result) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            lead.frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(result.check.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(result.skipped ? tokens.mutedColor : tokens.inkColor)
                Text(result.skipped ? t("Skipped: Fix leaves it alone.") : state.text)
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
            if result.fixable { Button(t("Fix…"), action: onFix) }
            if !ready { Button(result.skipped ? t("Include") : t("Skip")) { model.setSkipped(id, !result.skipped) } }
            Button(expanded ? t("Hide details") : t("Show details")) { expanded.toggle() }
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

    /// In or out of the next Fix; a mark when there is nothing to choose.
    @ViewBuilder private var lead: some View {
        if !ready {
            Toggle(result.check.title, isOn: Binding(get: { !result.skipped }, set: { model.setSkipped(id, !$0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(result.skipped ? t("Skipped: Fix leaves it alone.") : t("Included in Fix."))
        } else if case .ok = state {
            GlyphImage(.check, size: 13, weight: 2).foregroundStyle(tokens.successColor)
                .accessibilityLabel(t("Ready"))
        } else {
            GlyphImage(.minus, size: 12).foregroundStyle(tokens.mutedColor)
                .accessibilityLabel(t("Off"))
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
                Button(result.skipped ? t("Include") : t("Skip")) { model.setSkipped(id, !result.skipped) }
                    .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                    .help(result.skipped ? t("Fix takes care of it again.") : t("Fix leaves it alone."))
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
                    Button(t("Fix…"), action: onFix)
                        .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                        .disabled(model.busy)
                } else {
                    switch state {
                    case .manual:
                        Button(t("Open")) { openSettings() }
                            .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                        if result.finding.marks {
                            Button(t("Mark done")) { model.setAcknowledged(id, true) }
                                .buttonStyle(QuietButtonStyle(palette: palette, prominent: true, height: 24))
                        }
                    case .blocked where !result.finding.steps.isEmpty:
                        Button(t("Open Settings")) { openSettings() }
                            .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                    case .ok where model.config.acknowledged.contains(id):
                        Button(t("Not done")) { model.setAcknowledged(id, false) }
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
            .accessibilityLabel(expanded ? t("Hide details") : t("Show details"))
            .help(expanded ? t("Hide details") : t("Why it matters, and what Fix runs"))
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
            Text(paths.count == 1 ? t("Drag it into the list in System Settings.") : t("Drag them into the list in System Settings."))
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
                Text(t("Choose…")).tag("")
            }
            if !here.isEmpty {
                Section(t("On this Mac")) { ForEach(here) { Text($0.name).tag($0.id) } }
            }
            if !elsewhere.isEmpty {
                Section(t("Not installed: Fix installs it")) { ForEach(elsewhere) { Text($0.name).tag($0.id) } }
            }
        }
        .pickerStyle(.menu)
        .font(.system(size: 12))
        .fixedSize()
    }
}

/// A command or a file's lines, as they will run: monospaced, selectable.
struct CommandText: View {
    let text: String
    let tokens: ThemeTokens

    var body: some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(tokens.inkColor)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.fieldColor, in: RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: Plan

/// Every change of a Fix, by where it runs, before anything runs.
struct PlanSheet: View {
    let plan: Plan
    @Bindable var model: ChecklistModel
    let tokens: ThemeTokens
    let palette: PickerPalette
    let close: () -> Void

    var body: some View {
        let checks = model.plan(plan.ids)
        let steps = checks.flatMap(\.finding.steps)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(checks.count == 1 ? t("Fix “\(checks[0].check.title)”") : t("Fix \(checks.count) checks"))
                    .font(.system(size: 17, weight: .semibold))
                Text(t("This is everything Groundwork will do. Nothing has run yet."))
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedColor)
            }
            .padding(20)
            Rectangle().fill(tokens.lineColor).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Place.of(steps), id: \.self) { place in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: place.symbol).font(.system(size: 12)).foregroundStyle(tokens.accentColor)
                                Text(place.title(model.terminal)).font(.system(size: 13, weight: .semibold))
                                Text(place.note(model.terminal)).font(.system(size: 12)).foregroundStyle(tokens.mutedColor)
                            }
                            ForEach(checks.filter { $0.finding.steps.contains { Place($0) == place } }, id: \.check.id) { result in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(result.check.title).font(.system(size: 12, weight: .medium))
                                    ForEach(Array(result.finding.steps.filter { Place($0) == place }.enumerated()), id: \.offset) { _, step in
                                        CommandText(text: describe(step), tokens: tokens)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .frame(maxHeight: 440)
            Rectangle().fill(tokens.lineColor).frame(height: 1)
            HStack {
                Spacer()
                Button(t("Cancel"), action: close)
                    .buttonStyle(QuietButtonStyle(palette: palette))
                    .keyboardShortcut(.cancelAction)
                Button(t("Run")) {
                    close()
                    Task { await model.fix(plan.ids) }
                }
                .buttonStyle(QuietButtonStyle(palette: palette, prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(checks.isEmpty || model.busy)
            }
            .padding(16)
        }
        .frame(width: 600)
        .background(tokens.panelColor)
        .foregroundStyle(tokens.inkColor)
    }
}

// MARK: Report

/// What the last Run did, a line a part.
struct ReportView: View {
    let model: ChecklistModel
    let tokens: ThemeTokens

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            MonoLabel(model.reportFailed ? t("Last run: something failed") : t("Last run"), size: 10, tracking: 1.4)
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
