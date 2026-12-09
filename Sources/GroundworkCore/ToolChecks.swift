import Foundation

/// Apple's compilers, git and make, without the whole of Xcode.
public struct CommandLineToolsCheck: Check {
    public let id = "tools.clt"
    public let group = CheckGroup.tools
    public let title = L10n.string("Command Line Tools")
    public let why = L10n.string("git, clang, make and the SDK; Homebrew and most toolchains need them.")

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        if context.facts.developerTools {
            let path = await context.system.run("/usr/bin/xcode-select", ["-p"])
            return Finding(.ok(L10n.string("Installed at \(path.text).")))
        }
        return Finding(.needed(L10n.string("Not installed. macOS shows its installer; come back when it is done.")),
                       steps: [.run("/usr/bin/xcode-select", ["--install"])])
    }
}

public struct HomebrewCheck: Check {
    public let id = "tools.homebrew"
    public let group = CheckGroup.tools
    public let title = L10n.string("Homebrew")
    public let why = L10n.string("The package manager everything else here installs with.")

    public static let installer = "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        if let brew = context.facts.brew {
            return Finding(.ok(L10n.string("Installed at \(brew).")))
        }
        // The installer asks for the password and to press Return: it goes to Terminal. Then the
        // shell learns where brew is.
        let script = """
        /bin/bash -c "$(curl -fsSL \(Self.installer))"
        for brew in /opt/homebrew/bin/brew /usr/local/bin/brew; do
          if [ -x "$brew" ]; then
            grep -qs 'brew shellenv' ~/.zprofile || echo "eval \\"\\$($brew shellenv)\\"" >> ~/.zprofile
            break
          fi
        done
        """
        return Finding(.needed(L10n.string("Not installed. Its installer runs in the terminal: it asks for your password.")),
                       steps: [.terminal(script)])
    }
}

/// The formulae and casks of the person's list (Settings).
public struct BrewPackagesCheck: Check {
    public let id = "tools.packages"
    public let group = CheckGroup.tools
    public let title = L10n.string("Your Homebrew packages")
    public let why = L10n.string("The command-line tools and apps you use every day, as listed in Settings.")

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        let formulae = context.config.formulae, casks = context.config.casks
        guard !formulae.isEmpty || !casks.isEmpty else { return Finding(.off(L10n.string("No packages listed in Settings."))) }
        guard let brew = context.facts.brew else { return Finding(.blocked(L10n.string("Install Homebrew first."))) }
        let system = context.system
        let haveFormulae = Set(await system.run(brew, ["list", "--formula", "-1"]).out.split(whereSeparator: \.isNewline).map(String.init))
        let haveCasks = Set(await system.run(brew, ["list", "--cask", "-1"]).out.split(whereSeparator: \.isNewline).map(String.init))
        // A formula from a tap (oven-sh/bun/bun) is listed by its last name. A tool installed some
        // other way (uv by mise, rg by cargo) is there all the same.
        let missingFormulae = formulae.filter {
            !haveFormulae.contains(Self.shortName($0)) && context.facts.command(Self.command($0), system) == nil
        }
        let missingCasks = casks.filter { !haveCasks.contains(Self.shortName($0)) }
        let missing = missingFormulae + missingCasks
        guard !missing.isEmpty else { return Finding(.ok(L10n.string("All \(formulae.count + casks.count) installed."))) }
        var lines: [String] = []
        if !missingFormulae.isEmpty { lines.append(Shell.command("brew", ["install"] + missingFormulae)) }
        if !missingCasks.isEmpty { lines.append(Shell.command("brew", ["install", "--cask"] + missingCasks)) }
        return Finding(.needed(L10n.string("Not installed: \(missing.joined(separator: ", ")). They install in the terminal: some ask for your password.")),
                       steps: [.terminal(lines.joined(separator: " && "))])
    }

    /// The program a formula installs, when its name says otherwise.
    static let commands = ["ripgrep": "rg", "git-delta": "delta", "neovim": "nvim", "the_silver_searcher": "ag",
                           "coreutils": "gls", "findutils": "gfind", "gnu-sed": "gsed", "python@3": "python3",
                           "node@22": "node", "go-task": "task", "bottom": "btm", "tealdeer": "tldr"]

    static func command(_ name: String) -> String {
        let short = shortName(name)
        return commands[short] ?? short
    }

    static func shortName(_ name: String) -> String {
        name.split(separator: "/").last.map(String.init) ?? name
    }
}
