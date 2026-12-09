import Foundation

/// A made-up Mac halfway set up, for screenshots and previews (`Groundwork --demo`). It changes
/// nothing anywhere: fixes only say they worked.
public struct DemoSystem: System {
    public let home = "/Users/demo"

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
        case ("mdutil", _): return Run(status: 0, out: "/System/Volumes/Data:\n\tIndexing enabled.\n")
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
        case (_, _) where name.hasSuffix("sh") && arguments.last == "printenv PATH":
            return Run(status: 0, out: "/opt/homebrew/bin:/usr/bin:/bin\n")
        default:
            return Run(status: 0)
        }
    }

    public func exists(_ path: String) -> Bool {
        if path == "/opt/homebrew/bin/brew" || path == "/opt/homebrew/bin/gh" || path == home + "/.ssh/id_ed25519.pub" { return true }
        guard path.hasPrefix(home + "/") else { return false }
        return Self.folders.contains(String(path.dropFirst(home.count + 1)))
    }

    public func read(_ path: String) -> Swift.Result<Data, ReadProblem> {
        if path == SpotlightCheck.volumeConfiguration {
            let plist = ["Exclusions": [home + "/GitHub"]]
            return (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)).map { .success($0) }
                ?? .failure(.missing)
        }
        return .failure(.missing)
    }

    public func append(_ text: String, to path: String) throws {}
    public func runAsAdmin(_ script: String) async -> Run { Run(status: 0) }
    public func runInTerminal(_ script: String) async -> Run { Run(status: 0) }
    public func open(_ url: String) async -> Run { Run(status: 0) }
}
