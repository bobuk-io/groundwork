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

/// `sudo` asks for a finger, in Groundwork's terminal and in every other: the line of
/// `/etc/pam.d/sudo_local`, the file macOS keeps through its updates.
public struct TouchIDSudoCheck: Check {
    public let id = "tools.touchid"
    public let group = CheckGroup.tools
    public let title = L10n.string("Touch ID for sudo")
    public let why = L10n.string("sudo asks for your finger instead of the password, in Groundwork and in every terminal. The password still works when Touch ID can't be used.")

    public static let local = "/etc/pam.d/sudo_local"
    public static let template = "/etc/pam.d/sudo_local.template"

    public init() {}

    /// A line that turns Touch ID on: `auth … pam_tid.so`, not commented out.
    static func enabled(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            return words.first == "auth" && words.contains { $0.hasSuffix("pam_tid.so") }
        }
    }

    public func inspect(_ context: Context) async -> Finding {
        let system = context.system
        let text = (try? system.read(Self.local).get()).map { String(decoding: $0, as: UTF8.self) } ?? ""
        if Self.enabled(text) { return Finding(.ok(L10n.string("sudo asks for Touch ID first."))) }
        let biometrics = await system.run("/usr/bin/bioutil", ["-r", "-s"])
        guard biometrics.out.contains("Biometrics functionality: 1") else {
            return Finding(.off(L10n.string("This Mac has no Touch ID.")))
        }
        return Finding(.needed(L10n.string("sudo asks for the password; a line in /etc/pam.d/sudo_local makes it ask for Touch ID.")),
                       steps: [.root(Self.script)])
    }

    /// A copy of the old file, then the line: uncommented where the template has it, added on top
    /// otherwise. The file stays root's and read-only, as macOS makes it.
    public static let script = [
        "f=\(local)",
        "if [ -f \"$f\" ]; then cp -p \"$f\" \"$f.groundwork-$(date +%Y%m%d-%H%M%S)\"; "
            + "elif [ -f \(template) ]; then cp \(template) \"$f\"; else : > \"$f\"; fi",
        "if ! grep -Eq '^[[:space:]]*auth[[:space:]].*pam_tid\\.so' \"$f\"; then "
            + "if grep -Eq '^#[[:space:]]*auth[[:space:]].*pam_tid\\.so' \"$f\"; then "
            + "sed -E 's/^#[[:space:]]*(auth[[:space:]].*pam_tid\\.so)/\\1/' \"$f\" > \"$f.new\"; "
            + "else { printf 'auth       sufficient     pam_tid.so\\n'; cat \"$f\"; } > \"$f.new\"; fi; "
            + "mv \"$f.new\" \"$f\"; fi",
        "chown root:wheel \"$f\" && chmod 444 \"$f\"",
        "echo \"+ Touch ID for sudo: $f\"",
    ].joined(separator: "\n")
}
