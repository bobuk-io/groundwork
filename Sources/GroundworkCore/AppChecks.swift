import Foundation

private func installStep(_ install: Install?, _ name: String, _ context: Context) -> Finding {
    guard let install else { return Finding(.blocked(L("\(name) isn't here, and Groundwork doesn't know how to install it."))) }
    if install.needsBrew && context.facts.brew == nil { return Finding(.blocked(L("Install Homebrew first: \(name) comes from it."))) }
    let how = install.needsBrew ? L("Homebrew installs it in the terminal.") : L("The App Store opens on its page.")
    return Finding(.needed(L("\(name) isn't installed. \(how)")), steps: [install.step])
}

/// The terminal Groundwork opens for the steps that ask questions.
public struct TerminalCheck: Check {
    public let id = "apps.terminal"
    public let group = CheckGroup.apps
    public let title = L("Your terminal")
    public let why = L("The steps that ask questions (passwords, sign-ins) open in a window of it.")
    public let fields = [Field(key: Config.terminalKey, label: L("Terminal"),
                               options: TerminalApp.all.map { Field.Option(id: $0.id, name: $0.name) })]

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        let terminal = context.config.terminal
        if let place = context.facts.apps.terminals[terminal.id] {
            return Finding(.ok(L("\(terminal.name), \(context.system.tilde(place)).")))
        }
        return installStep(terminal.install, terminal.name, context)
    }
}

/// The editor itself: chosen, and on the Mac.
public struct EditorCheck: Check {
    public let id = "apps.editor"
    public let group = CheckGroup.apps
    public let title = L("Your editor")
    public let why = L("Git, the shell and Finder open it for you once it is chosen here.")
    public let fields = [Field(key: Config.editorKey, label: L("Editor"),
                               options: EditorApp.all.map { Field.Option(id: $0.id, name: $0.name) })]

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        guard let editor = context.config.editor else {
            if let guess = EditorApp.all.first(where: { $0.means(context.facts.editorVariable) }) {
                return Finding(.needed(L("Choose your editor here: $EDITOR says \(guess.name).")))
            }
            return Finding(.needed(L("Choose your editor here.")))
        }
        if let place = context.facts.apps.editors[editor.id] {
            return Finding(.ok(L("\(editor.name), \(context.system.tilde(place)).")))
        }
        return installStep(editor.install, editor.name, context)
    }
}

/// git's `core.editor` and the shell's `$EDITOR`: a commit message, `git rebase -i`, `crontab -e`.
public struct EditorShellCheck: Check {
    public let id = "apps.editor.shell"
    public let group = CheckGroup.apps
    public let title = L("Git and the shell open your editor")
    public let why = L("A commit message, git rebase -i, crontab -e and the like open in it, and wait until you close the file.")

    public init() {}

    /// Where the login shell takes `$EDITOR` from, and the line that sets it there.
    static func profile(_ shell: String, command: String, home: String) -> (path: String, line: String)? {
        switch (shell as NSString).lastPathComponent {
        case "zsh": (home + "/.zshenv", "export EDITOR=\(Shell.quote(command))")
        case "bash": (home + "/.bash_profile", "export EDITOR=\(Shell.quote(command))")
        case "fish": (home + "/.config/fish/conf.d/editor.fish", "set -gx EDITOR \(Shell.quote(command))")
        default: nil
        }
    }

    public func inspect(_ context: Context) async -> Finding {
        guard let editor = context.config.editor else { return Finding(.blocked(L("Choose your editor first."))) }
        guard context.facts.apps.editors[editor.id] != nil else { return Finding(.blocked(L("Install \(editor.name) first."))) }
        guard let command = context.editorCommand(editor) else {
            return Finding(.off(L("\(editor.name) has no command that waits for a file: git and the shell keep theirs.")))
        }
        guard context.facts.developerTools else { return Finding(.blocked(L("Install the Command Line Tools first."))) }
        let system = context.system
        let current = await system.run("/usr/bin/git", ["config", "--global", "--get", "core.editor"]).text
        let variable = context.facts.editorVariable
        var steps: [Step] = []
        var off: [String] = []
        if !editor.means(current) {
            steps.append(.run("/usr/bin/git", ["config", "--global", "core.editor", command]))
            off.append(current.isEmpty ? L("git has no editor of its own") : L("git opens \(current)"))
        }
        if !editor.means(variable), let profile = Self.profile(context.facts.shell, command: command, home: system.home) {
            let text = (try? system.read(profile.path).get()).map { String(decoding: $0, as: UTF8.self) } ?? ""
            let start = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
            steps.append(.append(start + "# Groundwork: the editor git and other tools open.\n" + profile.line + "\n", to: profile.path))
            off.append(variable.isEmpty ? L("$EDITOR isn't set") : L("$EDITOR is \(variable)"))
        }
        guard !steps.isEmpty else { return Finding(.ok(L("git and $EDITOR open \(editor.name)."))) }
        return Finding(.needed(L("\(off.joined(separator: ", ")). Both will open \(command).")), steps: steps)
    }
}

/// Finder's app for code files: a double-click opens the editor, not Xcode or TextEdit.
public struct CodeFilesCheck: Check {
    public let id = "apps.editor.files"
    public let group = CheckGroup.apps
    public let title = L("Code files open in your editor")
    public let why = L("Double-click a .json, .py or .md and it opens where you write code, not in Xcode or TextEdit.")

    /// Uniform type identifiers and the extension people know each by.
    public static let types: [(type: String, ext: String)] = [
        ("public.json", "json"), ("public.yaml", "yaml"), ("net.daringfireball.markdown", "md"),
        ("public.python-script", "py"), ("public.shell-script", "sh"), ("public.swift-source", "swift"),
        ("com.netscape.javascript-source", "js"), ("public.xml", "xml"), ("public.css", "css"),
        ("public.c-source", "c"), ("public.c-header", "h"), ("public.c-plus-plus-source", "cpp"),
        ("public.ruby-script", "rb"),
    ]

    public init() {}

    static func bundleID(_ app: String, _ system: System) -> String? {
        guard let data = try? system.read(app + "/Contents/Info.plist").get(),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return plist["CFBundleIdentifier"] as? String
    }

    public func inspect(_ context: Context) async -> Finding {
        guard let editor = context.config.editor else { return Finding(.blocked(L("Choose your editor first."))) }
        if editor.inTerminal { return Finding(.off(L("\(editor.name) runs in the terminal: Finder keeps its apps."))) }
        guard let place = context.facts.apps.editors[editor.id] else { return Finding(.blocked(L("Install \(editor.name) first."))) }
        guard let bundleID = Self.bundleID(place, context.system) else {
            return Finding(.blocked(L("Can't read \(context.system.tilde(place))/Contents/Info.plist.")))
        }
        let elsewhere = Self.types.filter { context.system.defaultApp(for: $0.type)?.lowercased() != bundleID.lowercased() }
        guard !elsewhere.isEmpty else { return Finding(.ok(L("\(Self.types.count) kinds of code files open in \(editor.name)."))) }
        let names = elsewhere.map { "." + $0.ext }.joined(separator: " ")
        return Finding(.needed(L("These open in other apps: \(names).")),
                       steps: [.handler(bundleID, name: editor.name, types: elsewhere.map(\.type))])
    }
}
