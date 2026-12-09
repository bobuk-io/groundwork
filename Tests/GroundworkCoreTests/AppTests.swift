import BobukTestSupport
import Foundation
@testable import GroundworkCore
import Testing

@Suite struct TerminalAndEditorTests {
    let zed = "/Applications/Zed.app"

    func plist(_ id: String) -> Data {
        try! PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
    }

    @Test func appsAreFoundInApplicationsAndTerminalEditorsOnThePath() {
        let system = FakeSystem()
        system.folder("/Applications/Ghostty.app")
        system.folder("/Users/ada/Applications/Grok Build.app")
        system.file("/opt/homebrew/bin/nvim", "")
        let apps = InstalledApps.find(system, path: ["/opt/homebrew/bin", "/usr/bin"])
        #expect(apps.terminals == ["ghostty": "/Applications/Ghostty.app"])
        #expect(apps.editors == ["cursor": "/Users/ada/Applications/Grok Build.app", "nvim": "/opt/homebrew/bin/nvim"])
    }

    @Test func theChosenTerminalRunsTheStepsThatAskQuestions() async {
        let system = FakeSystem()
        _ = await Fixer.perform(Batch([.terminal("gh auth login")]), on: system, terminal: TerminalApp.with(id: "ghostty"))
        #expect(system.terminalApps == ["ghostty"])
        #expect(TerminalApp.with(id: "ghostty").openArguments(script: "/tmp/s.command") == ["-na", "Ghostty", "--args", "-e", "/bin/zsh", "-l", "/tmp/s.command"])
        // A terminal that isn't here leaves the steps to Terminal, and its check installs it.
        let config = Config(values: [Config.terminalKey: "kitty"])
        let context = Context.fake(system, config: config)
        #expect(context.terminal == .appleTerminal)
        let finding = await TerminalCheck().inspect(context)
        #expect(finding.state.needsWork && finding.steps == [.terminal("brew install --cask kitty")])
        let noBrew = await TerminalCheck().inspect(Context.fake(system, config: config, brew: nil))
        #expect(noBrew.state == .blocked("Install Homebrew first: kitty comes from it."))
    }

    @Test func agtermStartsASessionThroughItsControlProgram() {
        let agterm = TerminalApp.with(id: "agterm")
        #expect(agterm.control?.arguments(script: "/tmp/a b.command")
            == ["session", "new", "--command", "/bin/zsh -l '/tmp/a b.command'", "--name", "Groundwork"])
        #expect(agterm.place(home: "/Users/ada") { $0 == "/Users/ada/Applications/agterm.app" } == "/Users/ada/Applications/agterm.app")
        let system = FakeSystem()
        system.folder("/Applications/agterm.app")
        #expect(InstalledApps.find(system, path: []).terminals["agterm"] == "/Applications/agterm.app")
    }

    @Test func anEditorIsChosenThenInstalled() async {
        let system = FakeSystem()
        let none = await EditorCheck().inspect(Context.fake(system, editorVariable: "nvim"))
        #expect(none.state == .needed("Choose your editor here: $EDITOR says Neovim.") && none.steps.isEmpty)
        let config = Config(values: [Config.editorKey: "zed"])
        let missing = await EditorCheck().inspect(Context.fake(system, config: config))
        #expect(missing.steps == [.terminal("brew install --cask zed")])
        let here = await EditorCheck().inspect(Context.fake(system, config: config, apps: InstalledApps(editors: ["zed": zed])))
        #expect(here.state.isOK)
    }

    @Test func gitAndTheShellGetTheEditorsWaitingCommand() async {
        let system = FakeSystem()
        system.file(zed + "/Contents/MacOS/cli", "")
        system.file("/Users/ada/.config/fish/conf.d/other.fish", "")
        system.answer("/usr/bin/git", ["config", "--global", "--get", "core.editor"], Run(status: 0, out: "vim\n"))
        let config = Config(values: [Config.editorKey: "zed"])
        let apps = InstalledApps(editors: ["zed": zed])
        // Not on the PATH: the full path, quoted for the shell.
        let fish = await EditorShellCheck().inspect(Context.fake(system, config: config, shell: "/opt/homebrew/bin/fish", apps: apps))
        let command = "/Applications/Zed.app/Contents/MacOS/cli --wait"
        #expect(fish.steps == [
            .run("/usr/bin/git", ["config", "--global", "core.editor", command]),
            .append("# Groundwork: the editor git and other tools open.\nset -gx EDITOR '\(command)'\n", to: "/Users/ada/.config/fish/conf.d/editor.fish"),
        ])
        // On the PATH, `zed` it is; `zed -n` set by hand counts as Zed.
        system.file("/opt/homebrew/bin/zed", "")
        system.answer("/usr/bin/git", ["config", "--global", "--get", "core.editor"], Run(status: 0, out: "zed -n\n"))
        let zsh = await EditorShellCheck().inspect(Context.fake(system, config: config, path: ["/opt/homebrew/bin"], apps: apps))
        #expect(zsh.steps == [.append("# Groundwork: the editor git and other tools open.\nexport EDITOR='zed --wait'\n", to: "/Users/ada/.zshenv")])
        let done = await EditorShellCheck().inspect(Context.fake(system, config: config, path: ["/opt/homebrew/bin"],
                                                                 editorVariable: "'/Applications/Zed.app/Contents/MacOS/cli' --wait", apps: apps))
        #expect(done.state.isOK)
        // Without a command that waits, git keeps its own.
        let nova = await EditorShellCheck().inspect(Context.fake(system, config: Config(values: [Config.editorKey: "nova"]),
                                                                 apps: InstalledApps(editors: ["nova": "/Applications/Nova.app"])))
        #expect(nova.state == .off("Nova has no command that waits for a file: git and the shell keep theirs."))
    }

    @Test func codeFilesGoToTheEditorOnlyWhereTheyDoNot() async {
        let system = FakeSystem()
        system.file(zed + "/Contents/Info.plist", data: plist("dev.zed.Zed"))
        for (type, _) in CodeFilesCheck.types { system.handler(type, "dev.zed.zed") }
        system.handler("public.python-script", "com.apple.dt.Xcode")
        let context = Context.fake(system, config: Config(values: [Config.editorKey: "zed"]), apps: InstalledApps(editors: ["zed": zed]))
        let finding = await CodeFilesCheck().inspect(context)
        #expect(finding.state == .needed("These open in other apps: .py."))
        #expect(finding.steps == [.handler("dev.zed.Zed", name: "Zed", types: ["public.python-script"])])
        let report = await Fixer.perform(Batch(finding.steps), on: system)
        #expect(report.lines == ["✓ code files open in Zed"])
        #expect(await CodeFilesCheck().inspect(context).state.isOK)
        let vim = await CodeFilesCheck().inspect(Context.fake(system, config: Config(values: [Config.editorKey: "vim"])))
        #expect(vim.state == .off("Vim runs in the terminal: Finder keeps its apps."))
    }

    @Test func aCommandLineIsKnownByItsProgram() {
        #expect(EditorApp.program(of: "'/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code' --wait") == "code")
        #expect(EditorApp.program(of: "nvim") == "nvim")
        #expect(EditorApp.with(id: "cursor")!.means("cursor -w"))
        #expect(!EditorApp.with(id: "vscode")!.means(""))
    }
}

@Suite struct RealPathTests {
    @Test func aFolderOfTwoNamesCountsOnceByTheDisksName() throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-realpath")
        defer { dir.remove() }
        let folder = dir.url.appendingPathComponent("Code").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let system = LiveSystem(home: dir.url.path)
        let lower = dir.url.appendingPathComponent("code").path
        // macOS volumes ignore case unless made otherwise.
        if FileManager.default.fileExists(atPath: lower) {
            #expect(system.realPath(lower).hasSuffix("/Code"))
        }
        #expect(system.realPath(dir.url.appendingPathComponent("nothing").path).hasSuffix("/nothing"))
    }
}
