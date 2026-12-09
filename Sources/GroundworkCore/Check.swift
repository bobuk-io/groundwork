import BobukCore
import Foundation

public enum CheckGroup: String, CaseIterable, Codable, Sendable {
    case speed, macos, tools, apps, git

    public var title: String {
        switch self {
        case .speed: L10n.string("Speed")
        case .macos: L10n.string("macOS for code")
        case .tools: L10n.string("Tools")
        case .apps: L10n.string("Terminal and editor")
        case .git: L10n.string("Git, SSH and dotfiles")
        }
    }
}

/// Where a check stands.
public enum CheckState: Equatable, Sendable {
    /// All set; the text says what was found.
    case ok(String)
    /// Something to change; the text says what.
    case needed(String)
    /// The person does it by hand (Groundwork can only open the place); they mark it done.
    case manual(String)
    /// It can't be checked or fixed yet: another check first, or a permission.
    case blocked(String)
    /// Nothing to do here, by the person's settings (no dotfiles repository, say).
    case off(String)

    public var text: String {
        switch self {
        case .ok(let text), .needed(let text), .manual(let text), .blocked(let text), .off(let text): text
        }
    }

    public var isOK: Bool { if case .ok = self { true } else { false } }
    public var needsWork: Bool { if case .needed = self { true } else { false } }
}

/// One thing a fix does.
public enum Step: Equatable, Sendable {
    /// A program run as the person, from the app.
    case run(String, [String])
    /// Text added at the end of a file (made with its folders when missing).
    case append(String, to: String)
    /// Shell lines run as root. All the root lines of one fix go together, so macOS asks for the
    /// password once.
    case root(String)
    /// Shell lines in a window of the chosen terminal: steps that ask questions (passwords, sign-ins, sudo).
    case terminal(String)
    /// Finder opens these kinds of files (uniform type identifiers) in the app with this bundle id.
    case handler(String, name: String, types: [String])
    /// A place to open: a pane of System Settings, a web page.
    case open(String)
    /// A process to restart once everything else is done, so a setting takes effect (Finder).
    case restart(String)
}

/// What an inspection found: the state and, when it can be fixed, how.
public struct Finding: Equatable, Sendable {
    public var state: CheckState
    public var steps: [Step]
    /// Apps or folders (paths) the person drags into the list of System Settings that an `.open`
    /// step shows: Developer Tools, Spotlight's Search Privacy. The window offers their icons.
    public var items: [String]
    /// A `.manual` finding the person marks done; false when Groundwork sees it done by itself.
    public var marks: Bool

    public init(_ state: CheckState, steps: [Step] = [], items: [String] = [], marks: Bool = true) {
        self.state = state
        self.steps = steps
        self.items = items
        self.marks = marks
    }
}

/// A text the person types for a check (their name for git, say), kept in `Config.values`.
public struct Field: Equatable, Sendable {
    public var key: String
    public var label: String
    public var placeholder: String
    /// A choice from a list (id, name) in place of a typed text.
    public var options: [Option]

    public struct Option: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public init(key: String, label: String, placeholder: String = "", options: [Option] = []) {
        self.key = key
        self.label = label
        self.placeholder = placeholder
        self.options = options
    }
}

/// One thing that makes a Mac good for code.
public protocol Check: Sendable {
    var id: String { get }
    var group: CheckGroup { get }
    var title: String { get }
    /// Why it matters, in a sentence.
    var why: String { get }
    var fields: [Field] { get }
    func inspect(_ context: Context) async -> Finding
}

public extension Check {
    var fields: [Field] { [] }
}

/// What every check may read: the Mac, the person's settings and a few facts gathered once.
public struct Context: Sendable {
    public var system: System
    public var config: Config
    public var facts: Facts

    public init(system: System, config: Config, facts: Facts) {
        self.system = system
        self.config = config
        self.facts = facts
    }

    public static func gather(_ system: System, config: Config) async -> Context {
        Context(system: system, config: config, facts: await Facts.gather(system))
    }

    public var home: String { system.home }
}

/// Facts many checks need, found once before they run.
public struct Facts: Equatable, Sendable {
    /// The Command Line Tools (or Xcode) are installed: `git` works without asking to install them.
    public var developerTools: Bool
    public var brew: String?
    /// Where the person's login shell finds programs: tools come from Homebrew, mise, cargo, uv…
    public var path: [String]
    /// The login shell: `/bin/zsh`, `/opt/homebrew/bin/fish`…
    public var shell: String
    /// What `$EDITOR` is in the login shell, empty when it isn't set.
    public var editorVariable: String
    public var apps: InstalledApps
    /// Groundwork.app itself; nil for `swift run` and the tests.
    public var groundwork: String?

    public init(developerTools: Bool, brew: String?, path: [String] = [], shell: String = "/bin/zsh", editorVariable: String = "",
                apps: InstalledApps = InstalledApps(), groundwork: String? = nil) {
        self.groundwork = groundwork
        self.developerTools = developerTools
        self.brew = brew
        self.path = path
        self.shell = shell
        self.editorVariable = editorVariable
        self.apps = apps
    }

    public static let brewPlaces = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]

    public static func gather(_ system: System) async -> Facts {
        let tools = await system.run("/usr/bin/xcode-select", ["-p"])
        let shell = loginShell
        let environment = await loginEnvironment(system, shell: shell)
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return Facts(developerTools: tools.ok && !tools.text.isEmpty, brew: brewPlaces.first(where: system.exists), path: path,
                     shell: shell, editorVariable: environment["EDITOR"] ?? "", apps: InstalledApps.find(system, path: path),
                     groundwork: AppBundle.applicationURL?.path)
    }

    static var loginShell: String {
        ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
    }

    /// `env` is a program: its answer reads the same in zsh, bash and fish. A profile may print its
    /// own lines first; the last line of a name wins.
    static func loginEnvironment(_ system: System, shell: String) async -> [String: String] {
        let answer = await system.run(shell, ["-l", "-c", "/usr/bin/env"], timeout: 10)
        var found: [String: String] = [:]
        for line in answer.out.split(whereSeparator: \.isNewline) {
            guard let equals = line.firstIndex(of: "=") else { continue }
            let name = String(line[..<equals])
            if name == "PATH" || name == "EDITOR" { found[name] = String(line[line.index(after: equals)...]) }
        }
        return found
    }

    /// A program the person's shell would run, wherever it came from.
    public func command(_ name: String, _ system: System) -> String? {
        path.lazy.map { "\($0)/\(name)" }.first(where: system.exists)
    }

    /// A program Homebrew installed, when it is there.
    public func tool(_ name: String, _ system: System) -> String? {
        guard let brew else { return nil }
        let path = (brew as NSString).deletingLastPathComponent + "/" + name
        return system.exists(path) ? path : nil
    }
}
