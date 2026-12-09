import Foundation

/// Without the Command Line Tools `/usr/bin/git` asks macOS to install them: git checks wait for them.
private func git(_ context: Context, _ arguments: [String]) async -> Run? {
    guard context.facts.developerTools else { return nil }
    return await context.system.run("/usr/bin/git", arguments)
}

private let needsTools = Finding(.blocked(L10n.string("Install the Command Line Tools first.")))

public struct GitIdentityCheck: Check {
    public let id = "git.identity"
    public let group = CheckGroup.git
    public let title = L10n.string("Your name and email in git")
    public let why = L10n.string("Every commit carries them; without them git refuses to commit.")
    public let fields = [Field(key: "git.name", label: L10n.string("Name"), placeholder: "Ada Lovelace"),
                         Field(key: "git.email", label: L10n.string("Email"), placeholder: "ada@example.com")]

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        guard let name = await git(context, ["config", "--global", "user.name"]),
              let email = await git(context, ["config", "--global", "user.email"]) else { return needsTools }
        if !name.text.isEmpty && !email.text.isEmpty { return Finding(.ok(L10n.string("\(name.text) <\(email.text)>"))) }
        let typedName = context.config.value("git.name"), typedEmail = context.config.value("git.email")
        guard !typedName.isEmpty, typedEmail.contains("@") else {
            return Finding(.needed(L10n.string("Not set. Type your name and email here.")))
        }
        return Finding(.needed(L10n.string("Not set: it will be \(typedName) <\(typedEmail)>.")),
                       steps: [.run("/usr/bin/git", ["config", "--global", "user.name", typedName]),
                               .run("/usr/bin/git", ["config", "--global", "user.email", typedEmail])])
    }
}

public struct GitDefaultsCheck: Check {
    public let id = "git.defaults"
    public let group = CheckGroup.git
    public let title = L10n.string("Sensible git defaults")
    public let why = L10n.string("New repositories start on main, the first push of a branch sets its upstream, fetch drops branches deleted on the server.")

    public static let wanted: [(String, String)] = [("init.defaultBranch", "main"), ("push.autoSetupRemote", "true"), ("fetch.prune", "true")]

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        guard context.facts.developerTools else { return needsTools }
        var off: [(String, String)] = []
        for (key, value) in Self.wanted {
            let current = await git(context, ["config", "--global", "--get", key])
            if current?.text != value { off.append((key, value)) }
        }
        guard !off.isEmpty else { return Finding(.ok(L10n.string("Set."))) }
        return Finding(.needed(L10n.string("Not set: \(off.map { "\($0.0) = \($0.1)" }.joined(separator: ", ")).")),
                       steps: off.map { .run("/usr/bin/git", ["config", "--global", $0.0, $0.1]) })
    }
}

/// .DS_Store never goes into a commit, in any repository.
public struct GitIgnoreCheck: Check {
    public let id = "git.ignore"
    public let group = CheckGroup.git
    public let title = L10n.string("Git ignores .DS_Store everywhere")
    public let why = L10n.string("Finder's files stay out of every repository, without a line in each .gitignore.")

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        guard let configured = await git(context, ["config", "--global", "--get", "core.excludesfile"]) else { return needsTools }
        let system = context.system
        // Without core.excludesfile git reads ~/.config/git/ignore.
        let path = configured.text.isEmpty ? system.home + "/.config/git/ignore" : system.expand(configured.text)
        let text = (try? system.read(path).get()).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let lines = Set(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        if lines.contains(".DS_Store") || lines.contains("**/.DS_Store") { return Finding(.ok(L10n.string("In \(system.tilde(path))."))) }
        let start = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
        return Finding(.needed(L10n.string("Not in \(system.tilde(path)).")), steps: [.append(start + ".DS_Store\n", to: path)])
    }
}

/// A key to push with, or an agent that has one (1Password, Secretive).
public struct SSHKeyCheck: Check {
    public let id = "git.ssh"
    public let group = CheckGroup.git
    public let title = L10n.string("An SSH key")
    public let why = L10n.string("To push to GitHub and to reach servers without typing passwords.")

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        let system = context.system
        let ssh = system.home + "/.ssh"
        let config = (try? system.read(ssh + "/config").get()).map { String(decoding: $0, as: UTF8.self) } ?? ""
        if config.split(whereSeparator: \.isNewline).contains(where: { $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("identityagent") }) {
            return Finding(.ok(L10n.string("An SSH agent holds your keys (IdentityAgent in ~/.ssh/config).")))
        }
        for name in ["id_ed25519", "id_ecdsa", "id_rsa"] where system.exists("\(ssh)/\(name).pub") {
            return Finding(.ok(L10n.string("~/.ssh/\(name)")))
        }
        let email = context.config.value("git.email")
        let comment = email.isEmpty ? "" : " -C \(Shell.quote(email))"
        let script = """
        mkdir -p ~/.ssh && chmod 700 ~/.ssh
        echo 'A new key: choose a passphrase; the Keychain remembers it.'
        ssh-keygen -t ed25519\(comment) -f ~/.ssh/id_ed25519
        ssh-add --apple-use-keychain ~/.ssh/id_ed25519
        grep -qs 'UseKeychain' ~/.ssh/config || printf 'Host *\\n  AddKeysToAgent yes\\n  UseKeychain yes\\n  IdentityFile ~/.ssh/id_ed25519\\n' >> ~/.ssh/config
        pbcopy < ~/.ssh/id_ed25519.pub
        echo 'The public key is on the clipboard: paste it on GitHub.'
        open https://github.com/settings/ssh/new
        """
        return Finding(.needed(L10n.string("No key in ~/.ssh and no SSH agent. A new one is made in the terminal: it asks for a passphrase.")),
                       steps: [.terminal(script)])
    }
}

public struct GitHubCLICheck: Check {
    public let id = "git.gh"
    public let group = CheckGroup.git
    public let title = L10n.string("Signed in to GitHub CLI")
    public let why = L10n.string("gh opens pull requests and clones private repositories; git can use it to sign in over HTTPS.")

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        guard let gh = context.facts.tool("gh", context.system) else {
            return Finding(.blocked(L10n.string("gh isn't installed: add gh to your Homebrew packages.")))
        }
        let status = await context.system.run(gh, ["auth", "status"])
        if status.ok {
            let account = (status.out + status.err).split(whereSeparator: \.isNewline)
                .first { $0.contains("Logged in to") }.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "✓ ", with: "") }
            return Finding(.ok(account ?? "Signed in."))
        }
        return Finding(.needed(L10n.string("Not signed in. gh asks in the terminal; a browser finishes it.")),
                       steps: [.terminal("gh auth login --git-protocol ssh --web && gh auth setup-git")])
    }
}

/// The person's own dotfiles repository, cloned to ~/.dotfiles and installed by its own script.
public struct DotfilesCheck: Check {
    public let id = "git.dotfiles"
    public let group = CheckGroup.git
    public let title = L10n.string("Your dotfiles")
    public let why = L10n.string("Your shell, editor and tool settings, as you keep them in a repository.")
    public let fields = [Field(key: "dotfiles.repo", label: L10n.string("Repository"), placeholder: "git@github.com:you/dotfiles.git")]

    /// What a dotfiles repository runs to install itself, the first one found.
    public static let installers = ["install.sh", "install", "bootstrap.sh", "script/bootstrap", "setup.sh"]

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        let repository = context.config.value("dotfiles.repo")
        guard !repository.isEmpty else { return Finding(.off(L10n.string("No repository: type it here if you keep dotfiles."))) }
        guard context.facts.developerTools else { return needsTools }
        let folder = context.system.home + "/.dotfiles"
        if context.system.exists(folder + "/.git") { return Finding(.ok(L10n.string("Cloned to ~/.dotfiles."))) }
        if context.system.exists(folder) { return Finding(.blocked(L10n.string("~/.dotfiles is there but isn't a git clone: move it away first."))) }
        let installers = Self.installers.map { "[ -x \($0) ] && { ./\($0); exit; }" }.joined(separator: "\n")
        let script = """
        git clone \(Shell.quote(repository)) ~/.dotfiles && cd ~/.dotfiles && (
        \(installers)
        echo 'No install script in the repository: link what you need by hand.'
        )
        """
        return Finding(.needed(L10n.string("Not cloned. It is cloned to ~/.dotfiles in the terminal, and its install script runs.")),
                       steps: [.terminal(script)])
    }
}
