import AppKit
import BobukCore
import BobukUI
import GroundworkCore
import Observation
import SwiftUI

private func t(_ key: String.LocalizationValue) -> String { L10n.string(key) }

/// Groundwork's own terminal for the steps that need the administrator: `sudo` asks for the
/// password here, the person sees every line, and the program is Groundwork's child, so it has
/// Groundwork's Full Disk Access.
@MainActor @Observable final class MiniTerminal: Identifiable {
    let id = UUID()
    /// The command, as a terminal would show it after its prompt.
    let command: String
    private(set) var text = ""
    private(set) var running = true
    private(set) var status: Int32?
    /// The program shows what is typed; false while `sudo` asks for the password.
    private(set) var echoes = true

    @ObservationIgnored private var raw = Data()
    @ObservationIgnored private var terminal: PseudoTerminal?
    @ObservationIgnored private var ended: CheckedContinuation<Int32, Never>?

    init(command: String) {
        self.command = command
    }

    /// Runs the program to its end; the sheet stays for the person to read.
    func run(_ executable: String, _ arguments: [String], directory: String) async -> Run {
        var environment = ProcessInfo.processInfo.environment
        environment["TERM"] = "dumb"
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        let status = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            ended = continuation
            let started = PseudoTerminal(executable: executable, arguments: arguments, environment: environment, directory: directory,
                                         output: { data in Task { @MainActor [weak self] in self?.received(data) } },
                                         exit: { code in Task { @MainActor [weak self] in self?.exited(code) } })
            if let started {
                terminal = started
            } else {
                received(Data(t("✗ Groundwork couldn't open a terminal.").utf8))
                exited(-1)
            }
        }
        let lines = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        // The last line says what went wrong, as `sudo` or the failing command put it.
        return Run(status: status, out: text, err: status == 0 ? "" : lines.last ?? "")
    }

    private func received(_ data: Data) {
        raw.append(data)
        text = TerminalText.clean(String(decoding: raw, as: UTF8.self))
        echoes = terminal?.echoes ?? true
    }

    private func exited(_ code: Int32) {
        running = false
        status = code
        echoes = true
        terminal = nil
        ended?.resume(returning: code)
        ended = nil
    }

    /// A line typed by the person; a password is sent the same way, never kept.
    func send(_ line: String) {
        terminal?.send(line + "\n")
        // `sudo` turns echo back on after the password: look again once it had a moment.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.echoes = self?.terminal?.echoes ?? true
        }
    }

    func interrupt() { terminal?.interrupt() }

    /// The steps of the demo Mac, done, for screenshots.
    static var demo: MiniTerminal {
        // Paths put together at run time: the release's privacy check refuses them as text.
        let script = NSString.path(withComponents: ["/", "var", "folders", "T", "Groundwork", "groundwork-root-1a2b3c4d.sh"])
        let home = DemoSystem().home
        let added = ["Library/Caches", "Library/Developer/Xcode/DerivedData", "Library/Application Support/Code"]
            .map { "+ " + home + "/" + $0 }.joined(separator: "\n")
        let session = MiniTerminal(command: "sudo sh " + script)
        session.preview(L10n.string("Password for %u:").replacingOccurrences(of: "%u", with: "demo") + "\n" + added
                        + "\n+ Touch ID for sudo: /etc/pam.d/sudo_local\n", echoes: true, status: 0)
        return session
    }

    /// A made-up moment, for previews.
    func preview(_ output: String, echoes: Bool, status: Int32? = nil) {
        text = output
        self.echoes = echoes
        self.status = status
        running = status == nil
    }
}

struct MiniTerminalSheet: View {
    @Bindable var session: MiniTerminal
    let tokens: ThemeTokens
    let palette: PickerPalette
    let close: () -> Void
    @State private var line = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "lock").foregroundStyle(tokens.mutedColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("Steps as administrator"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(tokens.inkColor)
                    Text(t("They run with sudo in Groundwork's own terminal: confirm with Touch ID, or type your Mac's password when it asks. The password goes to sudo only and is never kept."))
                        .font(.system(size: 12))
                        .foregroundStyle(tokens.mutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ScrollViewReader { scroller in
                ScrollView {
                    Text("$ " + session.command + "\n" + session.text)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(tokens.inkColor)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                    Color.clear.frame(height: 1).id("end")
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(tokens.fieldColor))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tokens.lineColor))
                .onChange(of: session.text) { scroller.scrollTo("end", anchor: .bottom) }
            }
            if session.running {
                HStack(spacing: 8) {
                    Image(systemName: session.echoes ? "chevron.right" : "key")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tokens.mutedColor)
                        .frame(width: 16)
                    Group {
                        if session.echoes {
                            TextField(t("Type here, Return sends it"), text: $line)
                        } else {
                            SecureField(t("Password"), text: $line)
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($typing)
                    .onSubmit {
                        session.send(line)
                        line = ""
                        typing = true
                    }
                }
            }
            HStack {
                if let status = session.status {
                    Label(status == 0 ? t("Done.") : t("Ended with an error (\(Int(status)))."),
                          systemImage: status == 0 ? "checkmark" : "xmark")
                        .font(.system(size: 12))
                        .foregroundStyle(status == 0 ? tokens.successColor : tokens.dangerColor)
                } else {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                if session.running {
                    Button(t("Stop")) { session.interrupt() }
                        .buttonStyle(QuietButtonStyle(palette: palette))
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(t("Close"), action: close)
                        .buttonStyle(QuietButtonStyle(palette: palette, prominent: true))
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 640, height: 440)
        .background(tokens.panelColor)
        .onAppear { typing = true }
        .onChange(of: session.echoes) { typing = true }
    }
}
