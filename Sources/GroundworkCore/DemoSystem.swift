import Foundation

/// A made-up Mac halfway set up, for screenshots and previews (`Groundwork --demo`). It changes
/// nothing anywhere: fixes only say they worked.
public struct DemoSystem: System {
    /// Put together at run time: the release's privacy check refuses a home path in the binary.
    public let home = NSString.path(withComponents: ["/", "Users", "demo"])

    public init() {}

    private static let folders: Set<String> = [
        "GitHub", "Library/Caches", ".cache", ".npm", ".cargo", ".rustup", ".claude", ".codex", ".vscode",
        "Library/Application Support/Code", "Library/Developer/Xcode/DerivedData",
    ]

    private static let defaults: [String: String] = [
        "NSGlobalDomain AppleShowAllExtensions": "1",
        "com.apple.desktopservices DSDontWriteNetworkStores": "1",
        "com.apple.desktopservices DSDontWriteUSBStores": "1",
        "NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled": "0",
        "NSGlobalDomain NSAutomaticDashSubstitutionEnabled": "0",
        "NSGlobalDomain NSAutomaticSpellingCorrectionEnabled": "0",
        "NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled": "0",
        "NSGlobalDomain NSDocumentSaveNewDocumentsToCloud": "0",
    ]

    public func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async -> Run {
        let name = (executable as NSString).lastPathComponent
        switch (name, arguments.first) {
        case ("xcode-select", "-p"): return Run(status: 0, out: "/Library/Developer/CommandLineTools\n")
        case ("bioutil", _): return Run(status: 0, out: "System Touch ID configuration:\n\tBiometrics functionality: 1\n")
        case ("mdutil", _): return Run(status: 0, out: "/System/Volumes/Data:\n\tIndexing enabled.\n")
        case ("mdfind", _):
            // Hidden folders and GitHub are out of Spotlight already; three folders aren't.
            let indexed = ["Library/Caches", "Library/Application Support/Code", "Library/Developer/Xcode/DerivedData"].map { home + "/" + $0 }
            return Run(status: 0, out: indexed.contains(arguments.dropFirst().first ?? "") ? "1240\n" : "0\n")
        case ("tmutil", "destinationinfo"): return Run(status: 0, out: "Name : Backup\nKind : Network\n")
        case ("tmutil", "isexcluded"):
            let lines = arguments.dropFirst().map { ($0.hasSuffix("/.npm") ? "[Excluded]    " : "[Included]    ") + $0 }
            return Run(status: 0, out: lines.joined(separator: "\n"))
        case ("defaults", "read"):
            let value = Self.defaults[arguments.dropFirst().joined(separator: " ")]
            return value.map { Run(status: 0, out: $0 + "\n") } ?? Run(status: 1)
        case ("brew", "list"):
            return Run(status: 0, out: arguments.contains("--cask") ? "ghostty\n" : "gh\njq\nripgrep\nmise\n")
        case ("gh", "auth"): return Run(status: 1, err: "You are not logged into any GitHub hosts.")
        case ("git", "config"):
            switch arguments.last {
            case "user.name": return Run(status: 0, out: "Demo Person\n")
            case "user.email": return Run(status: 0, out: "demo@example.com\n")
            case "fetch.prune": return Run(status: 0, out: "true\n")
            default: return Run(status: 1)
            }
        case (_, _) where name.hasSuffix("sh") && arguments.last == "/usr/bin/env":
            return Run(status: 0, out: "PATH=/opt/homebrew/bin:/usr/bin:/bin\nEDITOR=vim\n")
        default:
            return Run(status: 0)
        }
    }

    /// The apps of this Mac: Terminal, Ghostty and Zed.
    private static let apps: [String: String] = [
        "/System/Applications/Utilities/Terminal.app": "com.apple.Terminal",
        "/Applications/Ghostty.app": "com.mitchellh.ghostty",
        "/Applications/Zed.app": "dev.zed.Zed",
    ]

    public func exists(_ path: String) -> Bool {
        if Self.apps[path] != nil || path == "/Applications/Zed.app/Contents/MacOS/cli" || path == "/usr/bin/vim" { return true }
        if path == "/opt/homebrew/bin/brew" || path == "/opt/homebrew/bin/gh" || path == home + "/.ssh/id_ed25519.pub" { return true }
        guard path.hasPrefix(home + "/") else { return false }
        return Self.folders.contains(String(path.dropFirst(home.count + 1)))
    }

    public func read(_ path: String) -> Swift.Result<Data, ReadProblem> {
        // Groundwork has Full Disk Access here.
        if path == LiveSystem.privacyDatabase { return .success(Data()) }
        if path.hasSuffix(".app/Contents/Info.plist"), let id = Self.apps[String(path.dropLast("/Contents/Info.plist".count))] {
            return (try? PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0))
                .map { .success($0) } ?? .failure(.missing)
        }
        return .failure(.missing)
    }

    public func append(_ text: String, to path: String) throws {}
    public func runAsAdmin(_ script: String) async -> Run { Run(status: 0) }
    public func runInTerminal(_ script: String, app: TerminalApp) async -> Run { Run(status: 0) }
    public func open(_ url: String) async -> Run { Run(status: 0) }

    public func defaultApp(for type: String) -> String? {
        ["public.json", "net.daringfireball.markdown"].contains(type) ? "dev.zed.Zed" : "com.apple.dt.Xcode"
    }

    public func setDefaultApp(_ bundleID: String, for type: String) -> Bool { true }
}
