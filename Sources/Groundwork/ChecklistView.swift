import BobukCore
import BobukUI
import GroundworkCore
import SwiftUI

/// The one window: every check by group, what it found, and a key to fix it.
struct ChecklistView: View {
    @Bindable var model: ChecklistModel
    @Bindable var theme: ThemeStore

    private var tokens: ThemeTokens { theme.tokens }
    private var palette: PickerPalette { theme.pickerPalette }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let problem = model.configProblem {
                Text("Settings can't be read, so nothing is saved: \(problem)")
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.dangerColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
            }
            Rectangle().fill(tokens.lineColor).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(CheckGroup.allCases, id: \.self) { group in
                        let results = model.results(in: group)
                        if !results.isEmpty {
                            ThemedSection(group.title, tokens: tokens) {
                                VStack(spacing: 0) {
                                    ForEach(Array(results.enumerated()), id: \.element.check.id) { index, result in
                                        if index > 0 { Rectangle().fill(tokens.lineColor).frame(height: 1) }
                                        CheckRow(result: result, model: model, tokens: tokens, palette: palette)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }
            if !model.report.isEmpty { reportView }
        }
        .frame(minWidth: 620, minHeight: 520)
        .themedSurface(theme)
        .task { await model.refresh() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(summary).font(.system(size: 17, weight: .semibold))
                Text("Each fix says what it changes before you press it. Nothing changes until you do.")
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedColor)
            }
            Spacer(minLength: 12)
            if model.busy { ProgressView().controlSize(.small) }
            Button("Check again") { Task { await model.refresh() } }
                .buttonStyle(QuietButtonStyle(palette: palette))
                .disabled(model.busy)
                .keyboardShortcut("r", modifiers: .command)
            Button(model.needed.isEmpty ? "Fix all" : "Fix all (\(model.needed.count))") { Task { await model.fixAll() } }
                .buttonStyle(QuietButtonStyle(palette: palette, prominent: true))
                .disabled(model.busy || model.needed.isEmpty)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var summary: String {
        if model.results.isEmpty { return "Looking at this Mac…" }
        let count = model.needed.count
        return count == 0 ? "This Mac is ready for code" : count == 1 ? "1 thing to fix" : "\(count) things to fix"
    }

    private var reportView: some View {
        VStack(alignment: .leading, spacing: 2) {
            MonoLabel(model.reportFailed ? "Last fix: something failed" : "Last fix", size: 10, tracking: 1.4)
                .foregroundStyle(model.reportFailed ? tokens.dangerColor : tokens.mutedColor)
                .padding(.bottom, 4)
            ForEach(Array(model.report.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(line.hasPrefix("✗") ? tokens.dangerColor : tokens.inkColor)
                    .textSelection(.enabled)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 140, alignment: .topLeading)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(tokens.elevatedColor)
        .overlay(alignment: .top) { Rectangle().fill(tokens.lineColor).frame(height: 1) }
    }
}

/// One check: a mark, what it found, and what can be done about it.
struct CheckRow: View {
    let result: CheckResult
    @Bindable var model: ChecklistModel
    let tokens: ThemeTokens
    let palette: PickerPalette

    private var id: String { result.check.id }
    private var state: CheckState { result.finding.state }
    private var fixing: Bool { model.fixing.contains(id) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            mark.frame(width: 18, height: 18).padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(result.check.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(result.skipped ? tokens.mutedColor : tokens.inkColor)
                    .help(result.check.why)
                Text(result.skipped ? "Skipped: Fix all leaves it alone." : state.text)
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if !result.skipped && !result.check.fields.isEmpty && !state.isOK {
                    HStack(spacing: 8) {
                        ForEach(result.check.fields, id: \.key) { field in
                            TextField(field.label, text: Binding(get: { model.value(field.key) },
                                                                 set: { model.setValue(field.key, $0, for: id) }),
                                      prompt: Text(field.placeholder))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 8)
            actions
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder private var mark: some View {
        if result.skipped {
            GlyphImage(.minus, size: 12).foregroundStyle(tokens.mutedColor)
        } else {
            switch state {
            case .ok: GlyphImage(.check, size: 13, weight: 2).foregroundStyle(tokens.successColor)
            case .needed: Circle().fill(tokens.accentColor).frame(width: 9, height: 9)
            case .manual: RoundedRectangle(cornerRadius: 3).stroke(tokens.accentColor, lineWidth: 1.5).frame(width: 11, height: 11)
            case .blocked: GlyphImage(.more, size: 12).foregroundStyle(tokens.mutedColor)
            case .off: GlyphImage(.minus, size: 12).foregroundStyle(tokens.mutedColor)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 6) {
            if fixing {
                ProgressView().controlSize(.small)
            } else if !result.skipped {
                switch state {
                case .needed where !result.finding.steps.isEmpty:
                    Button("Fix") { Task { await model.fix([id]) } }
                        .buttonStyle(QuietButtonStyle(palette: palette, prominent: true, height: 24))
                        .disabled(model.busy)
                        .help(Self.describe(result.finding.steps))
                case .manual:
                    Button("Open") { Task { await model.open(id) } }
                        .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                    Button("Mark done") { model.setAcknowledged(id, true) }
                        .buttonStyle(QuietButtonStyle(palette: palette, prominent: true, height: 24))
                case .blocked where !result.finding.steps.isEmpty:
                    Button("Open Settings") { Task { await model.open(id) } }
                        .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                case .ok where model.config.acknowledged.contains(id):
                    Button("Not done") { model.setAcknowledged(id, false) }
                        .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                default:
                    EmptyView()
                }
            }
            if !state.isOK || result.skipped {
                Button(result.skipped ? "Include" : "Skip") { model.setSkipped(id, !result.skipped) }
                    .buttonStyle(QuietButtonStyle(palette: palette, height: 24))
                    .help(result.skipped ? "Fix all takes care of it again." : "Fix all leaves it alone.")
            }
        }
    }

    /// What a fix does, shown before it runs.
    static func describe(_ steps: [Step]) -> String {
        steps.map { step in
            switch step {
            case .run(let executable, let arguments): Shell.command((executable as NSString).lastPathComponent, arguments)
            case .append(let text, let path): "Add \(text.trimmingCharacters(in: .newlines)) to \(path)"
            case .root(let script): "With administrator rights:\n" + script
            case .terminal(let script): "In Terminal:\n" + script
            case .open(let url): "Open \(url)"
            case .restart(let name): "Restart \(name)"
            }
        }.joined(separator: "\n")
    }
}
