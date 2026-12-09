import BobukUI
import GroundworkCore
import SwiftUI

private func t(_ key: String.LocalizationValue) -> String { L10n.string(key) }

/// The lists the checks work from, and the appearance.
struct SettingsView: View {
    @Bindable var model: ChecklistModel
    @Bindable var theme: ThemeStore
    @State private var formulae: String
    @State private var casks: String
    @State private var folders: String

    init(model: ChecklistModel, theme: ThemeStore) {
        self.model = model
        self.theme = theme
        _formulae = State(initialValue: model.config.formulae.joined(separator: "\n"))
        _casks = State(initialValue: model.config.casks.joined(separator: "\n"))
        _folders = State(initialValue: model.config.extraFolders.joined(separator: "\n"))
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(t("Terminal")) { ChoicePicker(field: TerminalCheck().fields[0], model: model, checkID: TerminalCheck().id) }
                LabeledContent(t("Editor")) { ChoicePicker(field: EditorCheck().fields[0], model: model, checkID: EditorCheck().id) }
            } header: {
                Text(t("Terminal and editor"))
            } footer: {
                Text(t("Steps that ask questions open in your terminal. Git, $EDITOR and Finder open your editor."))
            }
            Section {
                editor($formulae, height: 110)
            } header: {
                Text(t("Homebrew formulae"))
            } footer: {
                Text(t("One a line. A tool installed another way (mise, cargo, uv) counts as installed."))
            }
            Section {
                editor($casks, height: 70)
            } header: {
                Text(t("Homebrew casks (apps)"))
            }
            Section {
                editor($folders, height: 70)
            } header: {
                Text(t("More folders to keep out of Spotlight"))
            } footer: {
                Text(t("One a line, like ~/Recordings. Groundwork already knows code folders, caches, agents, editors and browsers."))
            }
            Section(t("Appearance")) {
                ThemeSettingsFormRows(theme: theme)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .frame(minHeight: 640)
        .themedSurface(theme)
        .onDisappear(perform: save)
        .onChange(of: formulae) { save() }
        .onChange(of: casks) { save() }
        .onChange(of: folders) { save() }
    }

    private func editor(_ text: Binding<String>, height: CGFloat) -> some View {
        TextEditor(text: text)
            .font(.system(size: 12, design: .monospaced))
            .frame(height: height)
    }

    private func save() {
        let next = (ListText.items(formulae), ListText.items(casks), ListText.lines(folders))
        let config = model.config
        guard next.0 != config.formulae || next.1 != config.casks || next.2 != config.extraFolders else { return }
        model.setLists(formulae: next.0, casks: next.1, folders: next.2)
    }
}
