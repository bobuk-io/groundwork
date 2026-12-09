import Foundation

/// How Groundwork puts an app on the Mac.
public enum Install: Equatable, Sendable {
    case cask(String)
    case formula(String)
    /// The Mac App Store's page of the app.
    case appStore(String)

    /// What the fix does: Homebrew in the terminal (a cask may ask for the password), or the App Store.
    var step: Step {
        switch self {
        case .cask(let name): .terminal("brew install --cask \(Shell.quote(name))")
        case .formula(let name): .terminal("brew install \(Shell.quote(name))")
        case .appStore(let url): .open(url)
        }
    }

    var needsBrew: Bool {
        if case .appStore = self { false } else { true }
    }
}

/// The terminal the person works in: the steps that ask questions open there.
public struct TerminalApp: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The app as it is named in /Applications.
    public var bundle: String
    /// `open` arguments that run a script in a new window of it; `{script}` is the script's path.
    public var open: [String]
    public var install: Install?
    /// A program inside the app that starts a session running a command once the app is up
    /// (agterm's `agtermctl`): used in place of `open`'s arguments.
    public var control: Control?

    public struct Control: Equatable, Sendable {
        /// The program's path inside the app.
        public var tool: String
        /// Its arguments; `{command}` is the shell command line that runs the script.
        public var arguments: [String]

        public func arguments(script: String) -> [String] {
            arguments.map { $0 == "{command}" ? "/bin/zsh -l " + Shell.quote(script) : $0 }
        }
    }

    init(id: String, name: String, bundle: String, open: [String], install: Install?, control: Control? = nil) {
        self.id = id
        self.name = name
        self.bundle = bundle
        self.open = open
        self.install = install
        self.control = control
    }

    public static let all: [TerminalApp] = [
        TerminalApp(id: "terminal", name: "Terminal", bundle: "Terminal.app", open: ["-a", "Terminal", "{script}"], install: nil),
        TerminalApp(id: "iterm", name: "iTerm2", bundle: "iTerm.app", open: ["-a", "iTerm", "{script}"], install: .cask("iterm2")),
        TerminalApp(id: "ghostty", name: "Ghostty", bundle: "Ghostty.app",
                    open: ["-na", "Ghostty", "--args", "-e", "/bin/zsh", "-l", "{script}"], install: .cask("ghostty")),
        TerminalApp(id: "wezterm", name: "WezTerm", bundle: "WezTerm.app",
                    open: ["-na", "WezTerm", "--args", "start", "--", "/bin/zsh", "-l", "{script}"], install: .cask("wezterm")),
        TerminalApp(id: "kitty", name: "kitty", bundle: "kitty.app",
                    open: ["-na", "kitty", "--args", "/bin/zsh", "-l", "{script}"], install: .cask("kitty")),
        TerminalApp(id: "alacritty", name: "Alacritty", bundle: "Alacritty.app",
                    open: ["-na", "Alacritty", "--args", "-e", "/bin/zsh", "-l", "{script}"], install: .cask("alacritty")),
        TerminalApp(id: "agterm", name: "agterm", bundle: "agterm.app", open: ["-a", "agterm"], install: .cask("agterm"),
                    control: Control(tool: "Contents/MacOS/agtermctl",
                                     arguments: ["session", "new", "--command", "{command}", "--name", "Groundwork"])),
    ]

    public static let appleTerminal = all[0]

    public static func with(id: String) -> TerminalApp {
        all.first { $0.id == id } ?? appleTerminal
    }

    public func openArguments(script: String) -> [String] {
        open.map { $0 == "{script}" ? script : $0 }
    }

    /// Where the app is on a Mac with this home folder.
    public func place(home: String, exists: (String) -> Bool) -> String? {
        InstalledApps.places(bundle, home: home).first(where: exists)
    }
}

/// The editor the person writes code in: git and the shell open it for a commit message, Finder
/// opens code files in it.
public struct EditorApp: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The app's names in /Applications, newest first (Cursor is Grok Build now); none for an editor
    /// that runs in the terminal.
    public var bundles: [String]
    /// The command that opens a file and waits until it is closed: paths inside the app, newest
    /// first, or the program's name for a terminal editor. None when the editor has no such command.
    public var tools: [String]
    /// The name of that command when it is on the PATH (`code`, `zed`): shorter, and it outlives the
    /// app's moves.
    public var shortName: String?
    public var arguments: [String]
    public var install: Install?

    public var inTerminal: Bool { bundles.isEmpty }

    init(_ id: String, _ name: String, app bundles: [String], tools: [String], shortName: String? = nil,
         arguments: [String] = ["--wait"], install: Install?) {
        self.id = id
        self.name = name
        self.bundles = bundles
        self.tools = tools
        self.shortName = shortName
        self.arguments = arguments
        self.install = install
    }

    init(terminal id: String, _ name: String, program: String, arguments: [String] = [], install: Install?) {
        self.init(id, name, app: [], tools: [program], shortName: program, arguments: arguments, install: install)
    }

    static let electron = "Contents/Resources/app/bin/"

    public static let all: [EditorApp] = [
        EditorApp("vscode", "Visual Studio Code", app: ["Visual Studio Code.app"], tools: [electron + "code"], shortName: "code",
                  install: .cask("visual-studio-code")),
        EditorApp("cursor", "Cursor (Grok Build)", app: ["Grok Build.app", "Cursor.app"],
                  tools: [electron + "grok-build", electron + "cursor"], shortName: "cursor", install: .cask("grok-build-app")),
        EditorApp("windsurf", "Windsurf (Devin Desktop)", app: ["Devin.app", "Windsurf.app"],
                  tools: [electron + "devin-desktop", electron + "windsurf"], shortName: "windsurf", install: .cask("devin-desktop")),
        EditorApp("zed", "Zed", app: ["Zed.app"], tools: ["Contents/MacOS/cli"], shortName: "zed", install: .cask("zed")),
        EditorApp("zed-preview", "Zed Preview", app: ["Zed Preview.app"], tools: ["Contents/MacOS/cli"], install: .cask("zed@preview")),
        EditorApp("sublime", "Sublime Text", app: ["Sublime Text.app"], tools: ["Contents/SharedSupport/bin/subl"], shortName: "subl",
                  install: .cask("sublime-text")),
        EditorApp("bbedit", "BBEdit", app: ["BBEdit.app"], tools: ["Contents/Helpers/bbedit_tool"], shortName: "bbedit",
                  arguments: ["--wait", "--resume"], install: .cask("bbedit")),
        EditorApp("nova", "Nova", app: ["Nova.app"], tools: [], install: .cask("nova")),
        EditorApp("xcode", "Xcode", app: ["Xcode.app"], tools: ["/usr/bin/xed"], shortName: "xed",
                  install: .appStore("macappstore://apps.apple.com/app/id497799835")),
        EditorApp("emacs-app", "Emacs", app: ["Emacs.app"], tools: ["Contents/MacOS/bin/emacsclient"], shortName: "emacsclient",
                  arguments: ["--alternate-editor=", "--create-frame"], install: .cask("emacs-app")),
        EditorApp(terminal: "nvim", "Neovim", program: "nvim", install: .formula("neovim")),
        EditorApp(terminal: "vim", "Vim", program: "vim", install: .formula("vim")),
        EditorApp(terminal: "helix", "Helix", program: "hx", install: .formula("helix")),
        EditorApp(terminal: "micro", "micro", program: "micro", install: .formula("micro")),
        EditorApp(terminal: "emacs", "Emacs in the terminal", program: "emacs", arguments: ["-nw"], install: .formula("emacs")),
        EditorApp(terminal: "nano", "nano", program: "nano", install: .formula("nano")),
    ]

    public static func with(id: String) -> EditorApp? {
        all.first { $0.id == id }
    }

    /// Program names that mean this editor in someone's settings: `code -w` is VS Code too.
    var programs: Set<String> {
        Set(tools.map { ($0 as NSString).lastPathComponent } + [shortName].compactMap { $0 })
    }

    /// The program a command line starts with, without quotes or folders.
    static func program(of command: String) -> String? {
        let text = command.trimmingCharacters(in: .whitespaces)
        guard let first = text.first else { return nil }
        let word: Substring
        if first == "'" || first == "\"" {
            word = text.dropFirst().prefix { $0 != first }
        } else {
            word = text.prefix { $0 != " " }
        }
        return word.isEmpty ? nil : (String(word) as NSString).lastPathComponent
    }

    public func means(_ command: String) -> Bool {
        Self.program(of: command).map(programs.contains) ?? false
    }
}

/// The terminals and editors this Mac has.
public struct InstalledApps: Equatable, Sendable {
    /// Terminal id → the app's path.
    public var terminals: [String: String]
    /// Editor id → the app's path, or the program's path for a terminal editor.
    public var editors: [String: String]

    public init(terminals: [String: String] = ["terminal": "/System/Applications/Utilities/Terminal.app"], editors: [String: String] = [:]) {
        self.terminals = terminals
        self.editors = editors
    }

    static func places(_ bundle: String, home: String) -> [String] {
        ["/Applications/\(bundle)", "\(home)/Applications/\(bundle)", "/System/Applications/Utilities/\(bundle)",
         "/Applications/Utilities/\(bundle)", "/Applications/Setapp/\(bundle)"]
    }

    static func find(_ system: System, path: [String]) -> InstalledApps {
        var found = InstalledApps(terminals: [:])
        func app(_ bundles: [String]) -> String? {
            bundles.lazy.flatMap { places($0, home: system.home) }.first(where: system.exists)
        }
        for terminal in TerminalApp.all {
            found.terminals[terminal.id] = app([terminal.bundle])
        }
        for editor in EditorApp.all {
            if editor.inTerminal {
                found.editors[editor.id] = editor.tools.first.flatMap { program in
                    path.lazy.map { "\($0)/\(program)" }.first(where: system.exists)
                }
            } else {
                found.editors[editor.id] = app(editor.bundles)
            }
        }
        return found
    }
}

public extension Config {
    static let terminalKey = "terminal"
    static let editorKey = "editor"

    /// The chosen terminal; Apple's Terminal until another is chosen.
    var terminal: TerminalApp { TerminalApp.with(id: value(Config.terminalKey)) }
    var editor: EditorApp? { EditorApp.with(id: value(Config.editorKey)) }
}

public extension Context {
    /// Where the steps that ask questions go: the chosen terminal when it is here, Terminal if not.
    var terminal: TerminalApp {
        facts.apps.terminals[config.terminal.id] != nil ? config.terminal : .appleTerminal
    }

    /// The command line that opens the chosen editor and waits: what git and `$EDITOR` run. Nil
    /// when the editor isn't here or has no such command.
    func editorCommand(_ editor: EditorApp) -> String? {
        guard let place = facts.apps.editors[editor.id] else { return nil }
        let program: String
        if let short = editor.shortName, facts.command(short, system) != nil {
            program = short
        } else if editor.inTerminal {
            program = place
        } else if let tool = editor.tools.map({ $0.hasPrefix("/") ? $0 : place + "/" + $0 }).first(where: system.exists) {
            program = tool
        } else {
            return nil
        }
        return ([Shell.quote(program)] + editor.arguments.map(Shell.quote)).joined(separator: " ")
    }
}
