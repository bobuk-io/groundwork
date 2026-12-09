import BobukUI
import GroundworkCore
import SwiftUI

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
                editor($formulae, height: 110)
            } header: {
                Text("Homebrew formulae")
            } footer: {
                Text("One a line. A tool installed another way (mise, cargo, uv) counts as installed.")
            }
            Section {
                editor($casks, height: 70)
            } header: {
                Text("Homebrew casks (apps)")
            }
            Section {
                editor($folders, height: 70)
            } header: {
                Text("More folders to keep out of Spotlight")
            } footer: {
                Text("One a line, like ~/Recordings. Groundwork already knows code folders, caches, agents, editors and browsers.")
            }
            Section("Appearance") {
                ThemeSettingsFormRows(theme: theme)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .frame(minHeight: 560)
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
