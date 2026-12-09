import Foundation

/// Folders of a developer's Mac that churn all day and that nobody searches with Spotlight.
public enum FolderKind: String, Sendable {
    /// Code. Out of Spotlight, but kept in backups.
    case code
    /// Downloads and builds that come back by themselves. Out of Spotlight and out of Time Machine.
    case cache
    /// Apps' own data: agents' sessions, editors' and browsers' profiles. Out of Spotlight only.
    case data
}

public struct DevFolder: Equatable, Sendable {
    /// Under the home folder.
    public var path: String
    public var kind: FolderKind

    public init(_ path: String, _ kind: FolderKind) {
        self.path = path
        self.kind = kind
    }
}

public enum Folders {
    public static let known: [DevFolder] = [
        // Code
        "GitHub", "Developer", "Projects", "Code", "code", "src", "work", "repos", "git",
    ].map { DevFolder($0, .code) } + [
        // Package managers, toolchains, build output, simulators, local models, VMs
        "Library/Caches", "Library/pnpm", "Library/Developer/Xcode/DerivedData", "Library/Developer/Xcode/iOS DeviceSupport",
        "Library/Developer/CoreSimulator", "Library/Containers/com.docker.docker", "Library/Group Containers/HUAQ24HBR6.dev.orbstack",
        ".orbstack", ".cache", ".npm", ".pnpm-store", ".yarn", ".bun", ".deno", ".cargo", ".rustup", "go/pkg", ".gradle", ".m2",
        ".nuget", ".dotnet", ".android", ".pub-cache", ".gem", ".cocoapods", ".pyenv", ".rbenv", ".nvm", ".volta", ".conda",
        "miniconda3", "anaconda3", ".local/share/mise", ".local/share/uv", ".local/share/pnpm", ".swiftpm", ".espressif",
        ".platformio", ".ollama", ".lmstudio", "Library/Application Support/LM Studio",
    ].map { DevFolder($0, .cache) } + [
        // Agents and editors
        ".claude", ".codex", ".cursor", ".gemini", ".grok", ".aider", ".codeium", ".copilot", ".kiro", ".qwen", ".windsurf",
        ".continue", ".factory", ".vscode", ".vscode-insiders",
        "Library/Application Support/Claude", "Library/Application Support/Codex", "Library/Application Support/Cursor",
        "Library/Application Support/Antigravity", "Library/Application Support/Code",
        "Library/Application Support/Code - Insiders", "Library/Application Support/Zed",
        "Library/Application Support/JetBrains", "Library/Application Support/Windsurf",
        // Browsers' profiles
        "Library/Application Support/Google/Chrome", "Library/Application Support/Arc",
        "Library/Application Support/BraveSoftware", "Library/Application Support/Vivaldi",
        "Library/Application Support/Firefox", "Library/Application Support/Microsoft Edge",
        "Library/Application Support/Chromium",
    ].map { DevFolder($0, .data) }

    /// The known folders this Mac has, and the person's own, as full paths. A folder inside another
    /// one on the list is left out: the outer one covers it.
    public static func present(_ context: Context, kinds: Set<FolderKind>) -> [String] {
        let system = context.system
        var paths = known.filter { kinds.contains($0.kind) }.map { system.home + "/" + $0.path }
        if kinds.contains(.code) || kinds.contains(.data) {
            paths += context.config.extraFolders.map(system.expand)
        }
        // One folder by two names (`Code` and `code`) counts once, by the disk's name for it.
        let existing = paths.filter(system.exists).map(system.realPath)
        return outermost(existing)
    }

    static func outermost(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        let unique = paths.filter { seen.insert($0).inserted }
        return unique.filter { path in !unique.contains { $0 != path && path.hasPrefix($0 + "/") } }
    }
}
