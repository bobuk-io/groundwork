import BobukCore
import CoreServices
import Foundation

/// What a program said when it ended.
public struct Run: Equatable, Sendable {
    public var status: Int32
    public var out: String
    public var err: String

    public init(status: Int32, out: String = "", err: String = "") {
        self.status = status
        self.out = out
        self.err = err
    }

    public var ok: Bool { status == 0 }
    public var text: String { out.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The program could not start, or ran out of time.
    public static let failed = Run(status: -1)
}

/// Why a file could not be read.
public enum ReadProblem: Error, Equatable, Sendable {
    case missing
    /// File permissions or privacy protection keep it closed.
    case denied
    case other(String)
}

/// Everything the checks touch on the Mac. `LiveSystem` is the real one; tests pass a fake.
public protocol System: Sendable {
    var home: String { get }
    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async -> Run
    func exists(_ path: String) -> Bool
    /// The path as the disk spells it: `~/code` is `~/Code` on a case-insensitive volume, and a
    /// link leads to where it points.
    func realPath(_ path: String) -> String
    func read(_ path: String) -> Result<Data, ReadProblem>
    /// Adds text at the end of a file, making the file and its folders when there are none.
    func append(_ text: String, to path: String) throws
    /// A shell script run once as root, after the administrator's password.
    func runAsAdmin(_ script: String) async -> Run
    /// A shell script in a new window of the person's terminal, for steps that ask questions
    /// (passwords, logins).
    func runInTerminal(_ script: String, app: TerminalApp) async -> Run
    func open(_ url: String) async -> Run
    /// The bundle id of the app Finder opens this kind of file (a uniform type identifier) in.
    func defaultApp(for type: String) -> String?
    func setDefaultApp(_ bundleID: String, for type: String) -> Bool
}

public extension System {
    func realPath(_ path: String) -> String { path }

    func run(_ executable: String, _ arguments: [String]) async -> Run {
        await run(executable, arguments, timeout: 30)
    }

    /// `~/x` → the full path.
    func expand(_ path: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + path.dropFirst(1) }
        return path
    }

    /// A path under the home folder written back with `~`, for people to read.
    func tilde(_ path: String) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}

/// Single quotes for a POSIX shell.
public enum Shell {
    public static func quote(_ text: String) -> String {
        if !text.isEmpty, text.allSatisfy({ $0.isLetter || $0.isNumber || "/._-+=:@%,".contains($0) }), text.unicodeScalars.allSatisfy(\.isASCII) {
            return text
        }
        return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func command(_ executable: String, _ arguments: [String]) -> String {
        ([executable] + arguments).map(quote).joined(separator: " ")
    }

    /// A string literal for AppleScript.
    public static func appleScript(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

/// The Mac itself.
public struct LiveSystem: System {
    /// Readable only with Full Disk Access.
    public static let privacyDatabase = "/Library/Application Support/com.apple.TCC/TCC.db"

    public let home: String
    /// Where Terminal scripts are written.
    public let scratch: URL
    /// Runs a root script in the app's own terminal (`sudo`, a child of the app, so with its Full
    /// Disk Access). Without it, macOS's administrator prompt (`osascript`) runs it: enough for
    /// most things, not for Spotlight's settings.
    public var administrator: (@Sendable (String) async -> Run)?

    public init(home: String = FileManager.default.homeDirectoryForCurrentUser.path,
                scratch: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Groundwork", isDirectory: true)) {
        self.home = home
        self.scratch = scratch
    }

    public func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async -> Run {
        var environment = ProcessInfo.processInfo.environment
        // An app started from the Dock has a bare PATH; Homebrew's tools need theirs.
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        let outcome = await ChildProcess.run(ChildProcessRequest(executable: executable, arguments: arguments,
                                                                 environment: environment, workingDirectory: home,
                                                                 timeLimit: timeout))
        guard case .exited(let status) = outcome.end else { return Run(status: -1, out: outcome.stdoutText, err: outcome.stderrText) }
        return Run(status: status, out: outcome.stdoutText, err: outcome.stderrText)
    }

    public func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    public func realPath(_ path: String) -> String {
        let file = Darwin.open(path, O_RDONLY)
        guard file >= 0 else { return path }
        defer { close(file) }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(file, F_GETPATH, &buffer) != -1 else { return path }
        let real = String(cString: buffer)
        // The data volume's own name of a path in the home folder.
        return real.hasPrefix("/System/Volumes/Data/") ? String(real.dropFirst("/System/Volumes/Data".count)) : real
    }

    public func read(_ path: String) -> Result<Data, ReadProblem> {
        do {
            return .success(try Data(contentsOf: URL(fileURLWithPath: path)))
        } catch let error as NSError {
            let posix = (error.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == NSPOSIXErrorDomain ? $0.code : nil }
            if error.code == NSFileReadNoSuchFileError || posix == Int(ENOENT) { return .failure(.missing) }
            if error.code == NSFileReadNoPermissionError || posix == Int(EPERM) || posix == Int(EACCES) { return .failure(.denied) }
            return .failure(.other(error.localizedDescription))
        }
    }

    public func append(_ text: String, to path: String) throws {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: path) {
            try SafeFile.write(Data(text.utf8), to: url)
            return
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    public func runAsAdmin(_ script: String) async -> Run {
        if let administrator { return await administrator(script) }
        let source = "do shell script \(Shell.appleScript(script)) with administrator privileges"
        return await run("/usr/bin/osascript", ["-e", source], timeout: 900)
    }

    public func runInTerminal(_ script: String, app: TerminalApp) async -> Run {
        do {
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            let file = scratch.appendingPathComponent("groundwork-\(UUID().uuidString.prefix(8)).command")
            try SafeFile.write(Data(script.utf8), to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            guard let control = app.control else { return await run("/usr/bin/open", app.openArguments(script: file.path)) }
            // The app answers its control program only once it is up: open it, then ask for a while.
            guard let place = app.place(home: home, exists: exists) else { return Run(status: -1, err: "\(app.name) isn't installed.") }
            let opened = await run("/usr/bin/open", app.openArguments(script: file.path))
            guard opened.ok else { return opened }
            var last = Run.failed
            for _ in 0..<20 {
                last = await run(place + "/" + control.tool, control.arguments(script: file.path), timeout: 10)
                if last.ok { return last }
                try? await Task.sleep(for: .milliseconds(500))
            }
            return last
        } catch {
            return Run(status: -1, err: error.localizedDescription)
        }
    }

    public func open(_ url: String) async -> Run {
        await run("/usr/bin/open", [url])
    }

    public func defaultApp(for type: String) -> String? {
        LaunchServices.handler(type)
    }

    public func setDefaultApp(_ bundleID: String, for type: String) -> Bool {
        LaunchServices.setHandler(bundleID, type)
    }
}

/// Launch Services' own calls: deprecated since macOS 12 in favour of NSWorkspace, which is AppKit
/// and asks the person about each type; these still work and stay quiet. The protocol keeps the
/// deprecation warnings at this one place.
private protocol HandlerCalls {
    func handler(_ type: String) -> String?
    func setHandler(_ bundleID: String, _ type: String) -> Bool
}

private struct LaunchServicesCalls: HandlerCalls {
    @available(macOS, deprecated: 12)
    func handler(_ type: String) -> String? {
        LSCopyDefaultRoleHandlerForContentType(type as CFString, .all)?.takeRetainedValue() as String?
    }

    @available(macOS, deprecated: 12)
    func setHandler(_ bundleID: String, _ type: String) -> Bool {
        LSSetDefaultRoleHandlerForContentType(type as CFString, .all, bundleID as CFString) == noErr
    }
}

private let LaunchServices: any HandlerCalls = LaunchServicesCalls()
