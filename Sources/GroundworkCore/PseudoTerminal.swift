import Darwin
import Foundation

/// A program in a terminal of its own (a pty), started by Groundwork: `sudo` asks for the password
/// there, and macOS counts it as Groundwork's, with Groundwork's Full Disk Access. (The
/// administrator prompt of `osascript` runs its shell apart from the app, without that access:
/// Spotlight's settings answer it "Operation not permitted".) Groundwork's mini terminal shows what
/// the program writes and sends what the person types.
public final class PseudoTerminal: @unchecked Sendable {
    public let pid: pid_t
    private let master: Int32
    private let queue = DispatchQueue(label: "io.bobuk.groundwork.pty")
    private var reader: DispatchSourceRead?
    private var watcher: DispatchSourceProcess?
    private var closed = false
    private var reaped = false
    private let output: @Sendable (Data) -> Void
    private let exit: @Sendable (Int32) -> Void

    /// Starts `executable` in a new terminal of 100 × 30; nil when none could be made.
    /// `output` gets what it writes, `exit` its status once it ended and everything was read.
    public init?(executable: String, arguments: [String], environment: [String: String], directory: String,
                 output: @escaping @Sendable (Data) -> Void, exit: @escaping @Sendable (Int32) -> Void) {
        // Everything the child needs is made before fork: between fork and exec it only calls exec.
        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        let path = strdup(executable)
        let folder = strdup(directory)
        defer { (argv + envp + [path, folder]).forEach { free($0) } }
        var master: Int32 = -1
        var size = winsize(ws_row: 30, ws_col: 100, ws_xpixel: 0, ws_ypixel: 0)
        let pid = forkpty(&master, nil, nil, &size)
        if pid == 0 {
            _ = chdir(folder)
            execve(path, argv, envp)
            _exit(127)
        }
        guard pid > 0 else { return nil }
        self.pid = pid
        self.master = master
        self.output = output
        self.exit = exit
        _ = fcntl(master, F_SETFL, fcntl(master, F_GETFL) | O_NONBLOCK)

        let reader = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
        // The handlers hold the terminal until the program ended and everything was read;
        // `finish` cancels them, which lets go.
        reader.setEventHandler { [self] in
            guard let data = drain() else {
                // The program's side closed: it ended, or is about to.
                reader.cancel()
                poll()
                return
            }
            if !data.isEmpty { output(data) }
        }
        let watcher = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        watcher.setEventHandler { [self] in reap(waiting: true) }
        self.reader = reader
        self.watcher = watcher
        reader.resume()
        watcher.resume()
        // A program that ended before the watcher was set up never tells it.
        queue.async { [self] in reap(waiting: false) }
    }

    private func poll() {
        reap(waiting: false)
        if !reaped { queue.asyncAfter(deadline: .now() + .milliseconds(100)) { [self] in poll() } }
    }

    /// Once the program ended: what it wrote last, then its status.
    private func reap(waiting: Bool) {
        guard !reaped else { return }
        var status: Int32 = 0
        guard waitpid(pid, &status, waiting ? 0 : WNOHANG) == pid else { return }
        reaped = true
        if let data = drain(), !data.isEmpty { output(data) }
        finish()
        let signal = status & 0x7f
        exit(signal == 0 ? (status >> 8) & 0xff : 128 + signal)
    }

    deinit {
        if !closed { close(master) }
    }

    /// What can be read now; nil once the program's side is closed.
    private func drain() -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = read(master, &buffer, buffer.count)
            if count > 0 { data.append(contentsOf: buffer[0..<count]); continue }
            if count < 0 && (errno == EAGAIN || errno == EINTR) { return data }
            return data.isEmpty ? nil : data
        }
    }

    private func finish() {
        reader?.cancel()
        watcher?.cancel()
        if !closed { close(master); closed = true }
    }

    /// Text as if typed: a line ends with "\n".
    public func send(_ text: String) {
        let bytes = Array(text.utf8)
        queue.async { [self] in
            guard !closed else { return }
            var offset = 0
            while offset < bytes.count {
                let written = bytes[offset...].withUnsafeBufferPointer { write(master, $0.baseAddress, $0.count) }
                if written > 0 { offset += written } else if errno != EAGAIN && errno != EINTR { return }
            }
        }
    }

    /// The program shows what is typed: false while it asks for a password.
    public var echoes: Bool {
        queue.sync {
            guard !closed else { return true }
            var settings = termios()
            return tcgetattr(master, &settings) != 0 || settings.c_lflag & tcflag_t(ECHO) != 0
        }
    }

    /// ⌃C, as from the keyboard; if the program is still there a moment later (`sudo` waiting for
    /// Touch ID, a root program no signal of ours reaches), the terminal hangs up on it.
    public func interrupt() {
        send("\u{03}")
        queue.asyncAfter(deadline: .now() + .milliseconds(1500)) { [self] in
            guard !reaped, !closed else { return }
            reader?.cancel()
            close(master)
            closed = true
            poll()
        }
    }
}

/// What a terminal shows of a program's output: escape sequences dropped, a line rewritten after
/// a carriage return, a character erased by a backspace.
public enum TerminalText {
    public static func clean(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\u{1B}\\][^\u{07}]*\u{07}", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            var shown = ""
            for character in line {
                switch character {
                case "\r": shown = ""
                case "\u{08}": if !shown.isEmpty { shown.removeLast() }
                case "\u{07}": continue
                default: shown.append(character)
                }
            }
            lines.append(shown)
        }
        return lines.joined(separator: "\n")
    }
}
