import BobukCore
import Foundation

/// The person's choices, in `~/.config/groundwork/config.json` (`GROUNDWORK_CONFIG` overrides it).
public struct Config: Codable, Equatable, Sendable {
    /// Checks the person doesn't want.
    public var skipped: Set<String>
    /// Hand-made checks the person marked done.
    public var acknowledged: Set<String>
    /// What Homebrew installs.
    public var formulae: [String]
    public var casks: [String]
    /// More folders to keep out of Spotlight, beyond the ones Groundwork knows.
    public var extraFolders: [String]
    /// Texts typed for checks (`Field.key` → value): the name and email for git, the dotfiles repository.
    public var values: [String: String]

    public static let defaultFormulae = ["git", "gh", "jq", "ripgrep", "fd", "uv", "mise"]

    public init(skipped: Set<String> = [], acknowledged: Set<String> = [], formulae: [String] = Config.defaultFormulae,
                casks: [String] = [], extraFolders: [String] = [], values: [String: String] = [:]) {
        self.skipped = skipped
        self.acknowledged = acknowledged
        self.formulae = formulae
        self.casks = casks
        self.extraFolders = extraFolders
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fresh = Config()
        skipped = try container.decodeIfPresent(Set<String>.self, forKey: .skipped) ?? fresh.skipped
        acknowledged = try container.decodeIfPresent(Set<String>.self, forKey: .acknowledged) ?? fresh.acknowledged
        formulae = try container.decodeIfPresent([String].self, forKey: .formulae) ?? fresh.formulae
        casks = try container.decodeIfPresent([String].self, forKey: .casks) ?? fresh.casks
        extraFolders = try container.decodeIfPresent([String].self, forKey: .extraFolders) ?? fresh.extraFolders
        values = try container.decodeIfPresent([String: String].self, forKey: .values) ?? fresh.values
    }

    public func value(_ key: String) -> String {
        (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static let paths = AppPaths(supportFolder: "Groundwork", configFolder: "groundwork",
                                       overrideVariable: "GROUNDWORK_CONFIG")

    public static func store(_ paths: AppPaths = Config.paths) -> JSONFileStore<Config> {
        JSONFileStore(url: paths.config, policy: .refuseWrites) { Config() }
    }
}

/// A list typed one item a line, or separated by commas or spaces.
public enum ListText {
    public static func items(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0.isNewline || $0 == "," || $0 == " " || $0 == "\t" })
            .map(String.init).filter { seen.insert($0).inserted }
    }

    /// Folders, one a line: a folder name may have spaces.
    public static func lines(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
