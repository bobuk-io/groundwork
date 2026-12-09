import Foundation
@testable import GroundworkCore

/// A Mac in memory: answers by command line, files by path, and a record of what was done.
final class FakeSystem: System, @unchecked Sendable {
    let home: String
    private let lock = NSLock()
    private var answers: [String: Run] = [:]
    private var files: [String: Data] = [:]
    private var denied: Set<String> = []
    private var folders: Set<String> = []
    private(set) var ran: [String] = []
    private(set) var adminScripts: [String] = []
    private(set) var terminalScripts: [String] = []
    private(set) var opened: [String] = []
    private(set) var terminalApps: [String] = []
    /// Finder's app (bundle id) for each kind of file.
    private var handlers: [String: String] = [:]
    var adminAnswer = Run(status: 0)

    init(home: String = "/Users/ada") {
        self.home = home
    }

    static func line(_ executable: String, _ arguments: [String]) -> String {
        ([executable] + arguments).joined(separator: " ")
    }

    func answer(_ executable: String, _ arguments: [String], _ run: Run) {
        lock.withLock { answers[Self.line(executable, arguments)] = run }
    }

    func file(_ path: String, _ text: String) {
        lock.withLock { files[path] = Data(text.utf8) }
    }

    func file(_ path: String, data: Data) {
        lock.withLock { files[path] = data }
    }

    func folder(_ path: String) {
        lock.withLock { _ = folders.insert(path) }
    }

    func deny(_ path: String) {
        lock.withLock { _ = denied.insert(path) }
    }

    func text(_ path: String) -> String? {
        lock.withLock { files[path].map { String(decoding: $0, as: UTF8.self) } }
    }

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async -> Run {
        let line = Self.line(executable, arguments)
        return lock.withLock {
            ran.append(line)
            return answers[line] ?? Run(status: 1)
        }
    }

    func exists(_ path: String) -> Bool {
        lock.withLock { files[path] != nil || folders.contains(path) || denied.contains(path) }
    }

    func read(_ path: String) -> Swift.Result<Data, ReadProblem> {
        lock.withLock {
            if denied.contains(path) { return .failure(.denied) }
            return files[path].map { .success($0) } ?? .failure(.missing)
        }
    }

    func append(_ text: String, to path: String) throws {
        lock.withLock { files[path, default: Data()].append(Data(text.utf8)) }
    }

    func runAsAdmin(_ script: String) async -> Run {
        lock.withLock {
            adminScripts.append(script)
            return adminAnswer
        }
    }

    func runInTerminal(_ script: String, app: TerminalApp) async -> Run {
        lock.withLock {
            terminalScripts.append(script)
            terminalApps.append(app.id)
        }
        return Run(status: 0)
    }

    func handler(_ type: String, _ bundleID: String) {
        lock.withLock { handlers[type] = bundleID }
    }

    func defaultApp(for type: String) -> String? {
        lock.withLock { handlers[type] }
    }

    func setDefaultApp(_ bundleID: String, for type: String) -> Bool {
        lock.withLock { handlers[type] = bundleID }
        return true
    }

    func open(_ url: String) async -> Run {
        lock.withLock { opened.append(url) }
        return Run(status: 0)
    }
}

extension Context {
    static func fake(_ system: FakeSystem, config: Config = Config(), tools: Bool = true, brew: String? = "/opt/homebrew/bin/brew",
                     path: [String] = [], shell: String = "/bin/zsh", editorVariable: String = "",
                     apps: InstalledApps = InstalledApps(), groundwork: String? = nil) -> Context {
        Context(system: system, config: config, facts: Facts(developerTools: tools, brew: brew, path: path, shell: shell,
                                                             editorVariable: editorVariable, apps: apps,
                                                             groundwork: groundwork))
    }
}
