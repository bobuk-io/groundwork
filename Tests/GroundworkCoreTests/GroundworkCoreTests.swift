import Foundation
@testable import GroundworkCore
import Testing

@Suite struct ShellAndBatchTests {
    @Test func quotesOnlyWhatNeedsIt() {
        #expect(Shell.quote("/usr/bin/git") == "/usr/bin/git")
        #expect(Shell.quote("Application Support") == "'Application Support'")
        #expect(Shell.quote("it's") == "'it'\\''s'")
        #expect(Shell.quote("") == "''")
        #expect(Shell.appleScript("say \"hi\" \\ there") == "\"say \\\"hi\\\" \\\\ there\"")
    }

    @Test func aBatchRunsTheOwnStepsThenOnePasswordThenTerminal() {
        let batch = Batch([.run("/a", []), .restart("Finder"), .root("one"), .terminal("t1"), .root("two"),
                           .open("x-apple:pane"), .restart("Finder"), .append(".DS_Store\n", to: "/f"), .terminal("t2")])
        #expect(batch.own == [.run("/a", []), .append(".DS_Store\n", to: "/f")])
        #expect(batch.rootScript == "set -e\none\ntwo")
        #expect(batch.restarts == ["Finder"])
        #expect(batch.opens == ["x-apple:pane"])
        let terminal = batch.terminalScript ?? ""
        #expect(terminal.hasPrefix("#!/bin/zsh -l"))
        #expect(terminal.contains("(\nt1\n) || failed=1"))
        #expect(terminal.contains("(\nt2\n) || failed=1"))
        #expect(Batch([]).isEmpty && Batch([]).rootScript == nil && Batch([]).terminalScript == nil)
    }

    @Test func theFixerAsksForThePasswordOnceAndSaysWhatFailed() async {
        let system = FakeSystem()
        system.answer("/usr/bin/defaults", ["write", "d", "k", "-bool", "true"], Run(status: 0))
        let report = await Fixer.perform(Batch([.run("/usr/bin/defaults", ["write", "d", "k", "-bool", "true"]),
                                                .run("/bin/false", []), .root("a"), .root("b"), .restart("Finder"),
                                                .terminal("brew install jq"), .open("https://example.com")]), on: system)
        #expect(system.adminScripts == ["set -e\na\nb"])
        #expect(system.terminalScripts.count == 1)
        #expect(system.opened == ["https://example.com"])
        #expect(system.ran.contains("/usr/bin/killall Finder"))
        #expect(report.failed)
        #expect(report.lines.first == "✓ defaults write d k -bool true")
        #expect(report.lines.contains { $0.hasPrefix("✗ false") })

        let cancelled = FakeSystem()
        cancelled.adminAnswer = Run(status: 1, err: "execution error: User canceled. (-128)")
        let refused = await Fixer.perform(Batch([.root("a")]), on: cancelled)
        #expect(refused.lines == ["✗ the steps with administrator rights: cancelled"])
    }
}

@Suite struct SpeedTests {
    static func plist(_ exclusions: [String]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: ["Exclusions": exclusions], format: .binary, options: 0)
    }

    @Test func spotlightAsksSpotlightWhenItsListIsRootsAlone() async throws {
        let system = FakeSystem()
        for folder in ["GitHub", ".cache", "Library/Caches"] { system.folder("/Users/ada/\(folder)") }
        system.deny(SpotlightCheck.volumeConfiguration)
        // GitHub is indexed, ~/.cache isn't (hidden), Library/Caches is on the copy the fix left.
        system.answer("/usr/bin/mdfind", ["-onlyin", "/Users/ada/GitHub", "-count", SpotlightCheck.everything], Run(status: 0, out: "812\n"))
        system.answer("/usr/bin/mdfind", ["-onlyin", "/Users/ada/.cache", "-count", SpotlightCheck.everything], Run(status: 0, out: "0\n"))
        system.answer("/usr/bin/mdfind", ["-onlyin", "/Users/ada/Library/Caches", "-count", SpotlightCheck.everything], Run(status: 0, out: "40\n"))
        system.file(SpotlightCheck.snapshot(home: "/Users/ada"),
                    data: try PropertyListSerialization.data(fromPropertyList: ["/System/Volumes/Data/Users/ada/Library/Caches"], format: .xml, options: 0))
        let finding = await SpotlightCheck().inspect(.fake(system))
        #expect(finding.state == .needed("Not on Spotlight's Privacy list: ~/GitHub."))
        guard case .root(let script) = finding.steps.first else { Issue.record("no root step"); return }
        #expect(script.contains("Add :Exclusions:0 string /Users/ada/GitHub"))
        // The fix leaves the person a copy of the list, in a folder of theirs.
        #expect(script.contains("[ -d /Users/ada/.config ] || { mkdir /Users/ada/.config && chown \"$owner\" /Users/ada/.config; }"))
        #expect(script.hasSuffix("/usr/libexec/PlistBuddy -x -c 'Print :Exclusions' \(Shell.quote(SpotlightCheck.volumeConfiguration)) > /Users/ada/.config/groundwork/spotlight-privacy.plist && chown \"$owner\" /Users/ada/.config/groundwork/spotlight-privacy.plist"))
        // Nothing indexed anywhere: ready.
        system.answer("/usr/bin/mdfind", ["-onlyin", "/Users/ada/GitHub", "-count", SpotlightCheck.everything], Run(status: 0, out: "0\n"))
        #expect(await SpotlightCheck().inspect(.fake(system)).state.isOK)
    }

    @Test func developerToolsOffersTheTerminalAndTheEditorAppToDrag() async {
        let system = FakeSystem()
        var config = Config()
        config.values = ["terminal": "ghostty", "editor": "zed"]
        let apps = InstalledApps(terminals: ["terminal": "/System/Applications/Utilities/Terminal.app", "ghostty": "/Applications/Ghostty.app"],
                                 editors: ["zed": "/Applications/Zed.app", "vim": "/usr/bin/vim"])
        #expect(await DeveloperToolsCheck().inspect(.fake(system, config: config, apps: apps)).apps == ["/Applications/Ghostty.app", "/Applications/Zed.app"])
        // A terminal editor is no app; a terminal not installed falls back to Terminal.
        config.values = ["terminal": "kitty", "editor": "vim"]
        #expect(await DeveloperToolsCheck().inspect(.fake(system, config: config, apps: apps)).apps == ["/System/Applications/Utilities/Terminal.app"])
    }

    @Test func spotlightAddsOnlyTheFoldersMissingFromItsList() async throws {
        let system = FakeSystem()
        for folder in ["GitHub", ".cache", ".cargo", "Library/Application Support/Code", "Library/Caches", "notes"] {
            system.folder("/Users/ada/\(folder)")
            // Spotlight holds files in each; the list decides first.
            system.answer("/usr/bin/mdfind", ["-onlyin", "/Users/ada/\(folder)", "-count", SpotlightCheck.everything], Run(status: 0, out: "5\n"))
        }
        system.folder("/Users/ada/GitHub/inner")
        // The list may hold the data volume's own path of a folder.
        system.file(SpotlightCheck.volumeConfiguration,
                    data: try Self.plist(["/System/Volumes/Data/Users/ada/GitHub", "/Users/ada/.cache"]))
        let config = Config(extraFolders: ["~/notes", "~/GitHub/inner", "~/gone"])
        let finding = await SpotlightCheck().inspect(.fake(system, config: config))
        guard case .needed(let text) = finding.state else { Issue.record("\(finding.state)"); return }
        #expect(text.contains("~/.cargo") && text.contains("~/notes") && !text.contains("GitHub") && !text.contains("~/gone"))
        guard case .root(let script) = finding.steps.first else { Issue.record("no root step"); return }
        #expect(script.contains("/usr/libexec/PlistBuddy -c 'Add :Exclusions:0 string /Users/ada/Library/Application Support/Code'"))
        #expect(script.contains("cp -p "))
        #expect(script.contains("kickstart -k system/com.apple.metadata.mds"))
        #expect(!script.contains("/Users/ada/GitHub/inner"))
    }

    @Test func spotlightThatIndexesNothingIsFine() async {
        let system = FakeSystem()
        system.answer("/usr/bin/mdutil", ["-s", "/System/Volumes/Data"], Run(status: 0, out: "/System/Volumes/Data:\n\tIndexing disabled."))
        #expect(await SpotlightCheck().inspect(.fake(system)).state.isOK)
    }

    @Test func timeMachineLeavesOutTheIncludedCaches() async {
        let system = FakeSystem()
        system.folder("/Users/ada/.npm")
        system.folder("/Users/ada/.cargo")
        system.folder("/Users/ada/GitHub")
        system.answer("/usr/bin/tmutil", ["destinationinfo"], Run(status: 0, out: "Name : Backup\nKind : Local"))
        system.answer("/usr/bin/tmutil", ["isexcluded", "/Users/ada/.npm", "/Users/ada/.cargo"],
                      Run(status: 0, out: "[Excluded]    /Users/ada/.npm\n[Included]    /Users/ada/.cargo\n"))
        let finding = await TimeMachineCheck().inspect(.fake(system))
        #expect(finding.state == .needed("Backed up though they come back by themselves: ~/.cargo."))
        #expect(finding.steps == [.run("/usr/bin/tmutil", ["addexclusion", "/Users/ada/.cargo"])])

        let none = FakeSystem()
        none.answer("/usr/bin/tmutil", ["destinationinfo"], Run(status: 0, err: "tmutil: No destinations configured."))
        #expect(await TimeMachineCheck().inspect(.fake(none)).state == .off("Time Machine isn't set up on this Mac."))
    }

    @Test func aHandMadeCheckIsDoneOnceMarked() async {
        let system = FakeSystem()
        guard case .manual = await DeveloperToolsCheck().inspect(.fake(system)).state else { Issue.record("not manual"); return }
        #expect(await DeveloperToolsCheck().inspect(.fake(system, config: Config(acknowledged: ["speed.devtools"]))).state.isOK)
    }
}

@Suite struct DefaultsTests {
    @Test func writesOnlyTheValuesThatAreOffAndRestartsFinder() async {
        let system = FakeSystem()
        system.answer("/usr/bin/defaults", ["read", "com.apple.finder", "ShowPathbar"], Run(status: 0, out: "1\n"))
        system.answer("/usr/bin/defaults", ["read", "com.apple.finder", "ShowStatusBar"], Run(status: 0, out: "0\n"))
        let check = MacDefaults.all.first { $0.id == "macos.finderbars" }!
        let finding = await check.inspect(.fake(system))
        #expect(finding.state == .needed("1 of 2 values aren't set."))
        #expect(finding.steps == [.run("/usr/bin/defaults", ["write", "com.apple.finder", "ShowStatusBar", "-bool", "true"]), .restart("Finder")])

        system.answer("/usr/bin/defaults", ["read", "com.apple.finder", "ShowStatusBar"], Run(status: 0, out: "1\n"))
        #expect(await check.inspect(.fake(system)).state == .ok("Set."))
    }

    @Test func aPlaceInTheHomeFolderIsWrittenInFullAfterItsFolderIsMade() async {
        let system = FakeSystem()
        let check = MacDefaults.all.first { $0.id == "macos.screenshots" }!
        let finding = await check.inspect(.fake(system))
        #expect(finding.steps == [.run("/bin/mkdir", ["-p", "/Users/ada/Pictures/Screenshots"]),
                                  .run("/usr/bin/defaults", ["write", "com.apple.screencapture", "location", "-string", "/Users/ada/Pictures/Screenshots"]),
                                  .restart("SystemUIServer")])
        system.answer("/usr/bin/defaults", ["read", "com.apple.screencapture", "location"], Run(status: 0, out: "/Users/ada/Pictures/Screenshots\n"))
        #expect(await check.inspect(.fake(system)).state.isOK)
    }

    @Test func intsAndBoolsReadAsDefaultsPrintsThem() {
        #expect(DefaultsValue("d", "k", .int(15)).printed == "15")
        #expect(DefaultsValue("d", "k", .bool(false)).printed == "0")
        #expect(DefaultsValue("d", "k", .int(2)).writeArguments == ["write", "d", "k", "-int", "2"])
    }
}

@Suite struct ToolTests {
    @Test func packagesFromATapOrFromElsewhereCount() async {
        let system = FakeSystem()
        let brew = "/opt/homebrew/bin/brew"
        system.answer(brew, ["list", "--formula", "-1"], Run(status: 0, out: "bun\ngh\n"))
        system.answer(brew, ["list", "--cask", "-1"], Run(status: 0, out: "ghostty\n"))
        system.file("/Users/ada/.cargo/bin/rg", "")
        let config = Config(formulae: ["oven-sh/bun/bun", "gh", "ripgrep", "jq"], casks: ["ghostty", "zed"])
        let finding = await BrewPackagesCheck().inspect(.fake(system, config: config, path: ["/Users/ada/.cargo/bin", "/usr/bin"]))
        #expect(finding.state.needsWork)
        #expect(finding.state.text.hasPrefix("Not installed: jq, zed."))
        #expect(finding.steps == [.terminal("brew install jq && brew install --cask zed")])
    }

    @Test func packagesWaitForHomebrewAndAnEmptyListIsOff() async {
        let system = FakeSystem()
        #expect(await BrewPackagesCheck().inspect(.fake(system, brew: nil)).state == .blocked("Install Homebrew first."))
        #expect(await BrewPackagesCheck().inspect(.fake(system, config: Config(formulae: []))).state == .off("No packages listed in Settings."))
    }

    @Test func missingToolsAndHomebrewAreInstalled() async {
        let system = FakeSystem()
        #expect(await CommandLineToolsCheck().inspect(.fake(system, tools: false)).steps == [.run("/usr/bin/xcode-select", ["--install"])])
        let brew = await HomebrewCheck().inspect(.fake(system, brew: nil))
        guard case .terminal(let script) = brew.steps.first else { Issue.record("no terminal step"); return }
        #expect(script.contains(HomebrewCheck.installer))
        #expect(script.contains("echo \"eval \\\"\\$($brew shellenv)\\\"\" >> ~/.zprofile"))
    }
}

@Suite struct GitTests {
    let git = "/usr/bin/git"

    @Test func gitWaitsForTheCommandLineTools() async {
        let system = FakeSystem()
        #expect(await GitIdentityCheck().inspect(.fake(system, tools: false)).state == .blocked("Install the Command Line Tools first."))
        #expect(!system.ran.contains { $0.hasPrefix(git) })
    }

    @Test func theIdentityIsWrittenAsTyped() async {
        let system = FakeSystem()
        #expect(await GitIdentityCheck().inspect(.fake(system)).steps.isEmpty)
        let typed = Config(values: ["git.name": " Ada Lovelace ", "git.email": "ada@example.com"])
        let finding = await GitIdentityCheck().inspect(.fake(system, config: typed))
        #expect(finding.steps == [.run(git, ["config", "--global", "user.name", "Ada Lovelace"]),
                                  .run(git, ["config", "--global", "user.email", "ada@example.com"])])
        system.answer(git, ["config", "--global", "user.name"], Run(status: 0, out: "Ada\n"))
        system.answer(git, ["config", "--global", "user.email"], Run(status: 0, out: "ada@example.com\n"))
        #expect(await GitIdentityCheck().inspect(.fake(system)).state == .ok("Ada <ada@example.com>"))
    }

    @Test func theDefaultsAreSetOneByOne() async {
        let system = FakeSystem()
        system.answer(git, ["config", "--global", "--get", "fetch.prune"], Run(status: 0, out: "true\n"))
        let finding = await GitDefaultsCheck().inspect(.fake(system))
        #expect(finding.steps == [.run(git, ["config", "--global", "init.defaultBranch", "main"]),
                                  .run(git, ["config", "--global", "push.autoSetupRemote", "true"])])
    }

    @Test func dsStoreGoesIntoTheIgnoreFileGitReads() async {
        let system = FakeSystem()
        let finding = await GitIgnoreCheck().inspect(.fake(system))
        #expect(finding.steps == [.append(".DS_Store\n", to: "/Users/ada/.config/git/ignore")])

        system.answer(git, ["config", "--global", "--get", "core.excludesfile"], Run(status: 0, out: "~/.gitignore_global\n"))
        system.file("/Users/ada/.gitignore_global", "node_modules")
        #expect(await GitIgnoreCheck().inspect(.fake(system)).steps == [.append("\n.DS_Store\n", to: "/Users/ada/.gitignore_global")])
        system.file("/Users/ada/.gitignore_global", "node_modules\n.DS_Store\n")
        #expect(await GitIgnoreCheck().inspect(.fake(system)).state.isOK)
    }

    @Test func anAgentOrAKeyIsEnoughAndANewKeyIsMadeInTerminal() async {
        let system = FakeSystem()
        let config = Config(values: ["git.email": "ada@example.com"])
        let finding = await SSHKeyCheck().inspect(.fake(system, config: config))
        guard case .terminal(let script) = finding.steps.first else { Issue.record("no terminal step"); return }
        #expect(script.contains("ssh-keygen -t ed25519 -C ada@example.com -f ~/.ssh/id_ed25519"))

        system.file("/Users/ada/.ssh/id_ed25519.pub", "ssh-ed25519 AAAA")
        #expect(await SSHKeyCheck().inspect(.fake(system)).state == .ok("~/.ssh/id_ed25519"))
        let agent = FakeSystem()
        agent.file("/Users/ada/.ssh/config", "Host *\n  IdentityAgent \"~/1password/agent.sock\"\n")
        #expect(await SSHKeyCheck().inspect(.fake(agent)).state.isOK)
    }

    @Test func githubCLIWaitsForGh() async {
        let system = FakeSystem()
        #expect(await GitHubCLICheck().inspect(.fake(system)).state == .blocked("gh isn't installed: add gh to your Homebrew packages."))
        system.file("/opt/homebrew/bin/gh", "")
        system.answer("/opt/homebrew/bin/gh", ["auth", "status"], Run(status: 0, err: "github.com\n  ✓ Logged in to github.com account ada (keyring)\n"))
        #expect(await GitHubCLICheck().inspect(.fake(system)).state == .ok("Logged in to github.com account ada (keyring)"))
    }

    @Test func dotfilesAreClonedOnlyIntoAFreePlace() async {
        let system = FakeSystem()
        guard case .off = await DotfilesCheck().inspect(.fake(system)).state else { Issue.record("not off"); return }
        let config = Config(values: ["dotfiles.repo": "git@github.com:ada/dot files.git"])
        let finding = await DotfilesCheck().inspect(.fake(system, config: config))
        guard case .terminal(let script) = finding.steps.first else { Issue.record("no terminal step"); return }
        #expect(script.hasPrefix("git clone 'git@github.com:ada/dot files.git' ~/.dotfiles"))
        #expect(script.contains("[ -x install.sh ] && { ./install.sh; exit; }"))

        system.folder("/Users/ada/.dotfiles")
        guard case .blocked = await DotfilesCheck().inspect(.fake(system, config: config)).state else { Issue.record("not blocked"); return }
        system.folder("/Users/ada/.dotfiles/.git")
        #expect(await DotfilesCheck().inspect(.fake(system, config: config)).state.isOK)
    }
}

@Suite struct ConfigAndInspectionTests {
    @Test func anOlderConfigKeepsItsValuesAndGetsTheDefaults() throws {
        let config = try JSONDecoder().decode(Config.self, from: Data(#"{"skipped": ["macos.hidden"], "casks": ["zed"]}"#.utf8))
        #expect(config.skipped == ["macos.hidden"])
        #expect(config.casks == ["zed"])
        #expect(config.formulae == Config.defaultFormulae)
    }

    @Test func listsAreTypedFreely() {
        #expect(ListText.items("git, gh\njq  jq\n") == ["git", "gh", "jq"])
        #expect(ListText.lines("~/My Notes\n\n  ~/work \n~/work") == ["~/My Notes", "~/work"])
    }

    @Test func checksRunSideBySideAndKeepTheirOrder() async {
        let system = FakeSystem()
        let config = Config(skipped: ["git.defaults"])
        let results = await Inspection.run(.fake(system, config: config), checks: [GitDefaultsCheck(), GitIgnoreCheck(), DeveloperToolsCheck()])
        #expect(results.map(\.check.id) == ["git.defaults", "git.ignore", "speed.devtools"])
        #expect(results[0].skipped && !results[0].fixable)
        #expect(results[1].fixable)
        #expect(!results[2].fixable)
        let text = Inspection.text(results)
        #expect(text.contains("– Sensible git defaults: skipped"))
        #expect(text.hasSuffix("1 to fix: open Groundwork and press Fix."))
    }

    @Test func everyCheckHasItsOwnID() {
        let ids = Catalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func foldersInsideOthersAreLeftToTheOuterOne() {
        #expect(Folders.outermost(["/a", "/a/b", "/ab", "/a"]) == ["/a", "/ab"])
    }
}
