import Foundation

public enum Settings {
    public static let fullDiskAccess = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    public static let developerTools = "x-apple.systempreferences:com.apple.preference.security?Privacy_DevTools"
}

/// Spotlight indexes every file a build or an agent writes, all day: code, caches and profiles go
/// on its Privacy list.
///
/// The list (`VolumeConfiguration.plist`) is root's alone, and on macOS 26 even root needs Full
/// Disk Access to touch it: the fix runs as `sudo` in Groundwork's own terminal, which has
/// Groundwork's access (macOS's administrator prompt doesn't). Reading the list would need the
/// password too, so the check asks Spotlight what it holds in each folder (`mdfind -onlyin …
/// -count`): nothing means the folder is out, on the list or skipped anyway (hidden folders).
public struct SpotlightCheck: Check {
    public let id = "speed.spotlight"
    public let group = CheckGroup.speed
    public let title = L10n.string("Keep code and caches out of Spotlight")
    public let why = L10n.string("Spotlight reindexes every file a build, a package manager or an agent writes. Search for code in your editor instead.")

    /// Spotlight's settings of the data volume: its Privacy list is `Exclusions`.
    public static let volumeConfiguration = "/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist"
    /// A query every indexed file answers.
    public static let everything = "kMDItemDisplayName == '*'"

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        let system = context.system
        let status = await system.run("/usr/bin/mdutil", ["-s", "/System/Volumes/Data"])
        if status.out.localizedCaseInsensitiveContains("indexing disabled") {
            return Finding(.ok(L10n.string("Spotlight doesn't index this Mac at all.")))
        }
        let wanted = Folders.present(context, kinds: [.code, .cache, .data])
        guard !wanted.isEmpty else { return Finding(.ok(L10n.string("None of the folders it knows are on this Mac."))) }
        var indexed: [String] = []
        for path in wanted {
            let found = await system.run("/usr/bin/mdfind", ["-onlyin", path, "-count", Self.everything])
            if found.ok, let count = Int(found.text), count > 0 { indexed.append(path) }
        }
        guard !indexed.isEmpty else { return Finding(.ok(L10n.string("Spotlight keeps out of \(wanted.count) folders."))) }
        let folders = indexed.map(system.tilde).joined(separator: ", ")
        guard case .success = system.read(LiveSystem.privacyDatabase) else {
            return Finding(.blocked(L10n.string("Spotlight indexes \(folders). To put them on its Privacy list, Groundwork needs Full Disk Access: drag it into the list, switch it on and let macOS reopen it.")),
                           steps: [.open(Settings.fullDiskAccess)], items: context.facts.groundwork.map { [$0] } ?? [])
        }
        return Finding(.needed(L10n.string("Not on Spotlight's Privacy list: \(folders).")), steps: [.root(Self.script(adding: indexed))])
    }

    /// Keeps a copy of the settings, adds the folders, restarts Spotlight so it reads them, and
    /// waits a little for it to drop what it held there.
    public static func script(adding paths: [String]) -> String {
        let plist = Shell.quote(volumeConfiguration)
        let buddy = "/usr/libexec/PlistBuddy"
        var lines = [
            "cp -p \(plist) \(plist).groundwork-$(date +%Y%m%d-%H%M%S)",
            "\(buddy) -c 'Print :Exclusions' \(plist) >/dev/null 2>&1 || \(buddy) -c 'Add :Exclusions array' \(plist)",
        ]
        for path in paths {
            lines.append("\(buddy) -c \(Shell.quote("Add :Exclusions:0 string \(path)")) \(plist) && echo \(Shell.quote("+ " + path))")
        }
        // System Integrity Protection may refuse the kickstart; launchd brings a killed mds back too.
        lines.append("launchctl kickstart -k system/com.apple.metadata.mds 2>/dev/null || killall mds || true")
        // Root's mdfind sees no index of the person's: ask as them (sudo sets SUDO_USER); an empty
        // answer counts as nothing left.
        let folders = paths.map(Shell.quote).joined(separator: " ")
        lines.append("[ -n \"${SUDO_USER:-}\" ] && for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do left=0; for f in \(folders); do "
            + "n=$(sudo -u \"$SUDO_USER\" /usr/bin/mdfind -onlyin \"$f\" -count \(Shell.quote(everything)) 2>/dev/null); "
            + "[ \"${n:-0}\" -gt 0 ] 2>/dev/null && left=1; done; [ $left = 0 ] && break; sleep 1; done; true")
        return lines.joined(separator: "\n")
    }
}

/// Time Machine copies caches that come back by themselves: hours of backup a day on a busy Mac.
public struct TimeMachineCheck: Check {
    public let id = "speed.timemachine"
    public let group = CheckGroup.speed
    public let title = L10n.string("Keep caches out of Time Machine")
    public let why = L10n.string("Package caches, toolchains, simulators and build output come back with one command; backing them up costs hours and disk. Code stays in backups.")

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        let system = context.system
        let destinations = await system.run("/usr/bin/tmutil", ["destinationinfo"])
        if (destinations.out + destinations.err).localizedCaseInsensitiveContains("no destinations") {
            return Finding(.off(L10n.string("Time Machine isn't set up on this Mac.")))
        }
        let caches = Folders.present(context, kinds: [.cache])
        guard !caches.isEmpty else { return Finding(.ok(L10n.string("No caches it knows are on this Mac."))) }
        let result = await system.run("/usr/bin/tmutil", ["isexcluded"] + caches)
        guard result.ok || !result.out.isEmpty else {
            return Finding(.blocked(L10n.string("Time Machine didn't answer: \(Fixer.firstLine(result.err) ?? "tmutil failed").")))
        }
        let included = Self.included(result.out, among: caches)
        guard !included.isEmpty else { return Finding(.ok(L10n.string("\(caches.count) caches are left out of backups."))) }
        return Finding(.needed(L10n.string("Backed up though they come back by themselves: \(included.map(system.tilde).joined(separator: ", ")).")),
                       steps: [.run("/usr/bin/tmutil", ["addexclusion"] + included)])
    }

    /// `tmutil isexcluded` says `[Excluded]` or `[Included]` before each path.
    static func included(_ output: String, among paths: [String]) -> [String] {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        return paths.filter { path in
            lines.contains { $0.hasPrefix("[Included]") && $0.hasSuffix(path) }
        }
    }
}

/// Programs started from a Terminal that is a developer tool skip the malware scan of every new
/// binary: builds and test runs start faster.
public struct DeveloperToolsCheck: Check {
    public let id = "speed.devtools"
    public let group = CheckGroup.speed
    public let title = L10n.string("Your terminal as a developer tool")
    public let why = L10n.string("macOS scans every program a build makes before it first runs. Apps on the Developer Tools list (your terminal and editor) skip that wait.")

    public init() {}

    public func inspect(_ context: Context) async -> Finding {
        if context.config.acknowledged.contains(id) { return Finding(.ok(L10n.string("Marked done."))) }
        return Finding(.manual(L10n.string("Turn on your terminal and your editor in Privacy & Security → Developer Tools, then mark it done.")),
                       steps: [.run("/usr/sbin/spctl", ["developer-mode", "enable-terminal"]), .open(Settings.developerTools)],
                       items: Self.apps(context))
    }

    /// The chosen terminal and the editor, when it is an app: what goes on the list.
    static func apps(_ context: Context) -> [String] {
        let terminal = context.facts.apps.terminals[context.terminal.id]
        let editor = context.config.editor.flatMap { context.facts.apps.editors[$0.id] }
        var apps: [String] = []
        for path in [terminal, editor].compactMap({ $0 }) where path.hasSuffix(".app") && !apps.contains(path) { apps.append(path) }
        return apps
    }
}
