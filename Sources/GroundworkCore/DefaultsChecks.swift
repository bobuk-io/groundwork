import Foundation

/// One `defaults` value.
public struct DefaultsValue: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case bool(Bool)
        case int(Int)
        case string(String)
    }

    public var domain: String
    public var key: String
    public var value: Kind

    public init(_ domain: String, _ key: String, _ value: Kind) {
        self.domain = domain
        self.key = key
        self.value = value
    }

    /// How `defaults read` prints the value when it is set this way.
    public var printed: String {
        switch value {
        case .bool(let flag): flag ? "1" : "0"
        case .int(let number): String(number)
        case .string(let text): text
        }
    }

    public var writeArguments: [String] {
        switch value {
        case .bool(let flag): ["write", domain, key, "-bool", flag ? "true" : "false"]
        case .int(let number): ["write", domain, key, "-int", String(number)]
        case .string(let text): ["write", domain, key, "-string", text]
        }
    }
}

/// A few `defaults` values that go together, and the process that has to restart to see them.
public struct DefaultsCheck: Check {
    public let id: String
    public let group = CheckGroup.macos
    public let title: String
    public let why: String
    public var values: [DefaultsValue]
    public var restart: String?
    /// Said once it is done: when the setting takes effect.
    public var note: String?
    /// A folder the value names, made before it is written (`~` is the home folder).
    public var folder: String?

    public init(id: String, title: String, why: String, values: [DefaultsValue], restart: String? = nil,
                note: String? = nil, folder: String? = nil) {
        self.id = id
        self.title = title
        self.why = why
        self.values = values
        self.restart = restart
        self.note = note
        self.folder = folder
    }

    public func inspect(_ context: Context) async -> Finding {
        let system = context.system
        var off: [DefaultsValue] = []
        for value in values {
            let wanted = resolved(value, system)
            let read = await system.run("/usr/bin/defaults", ["read", wanted.domain, wanted.key])
            if !read.ok || read.text != wanted.printed { off.append(wanted) }
        }
        guard !off.isEmpty else { return Finding(.ok(note.map { L("Set. \($0)") } ?? L("Set."))) }
        var steps: [Step] = []
        if let folder { steps.append(.run("/bin/mkdir", ["-p", system.expand(folder)])) }
        steps += off.map { .run("/usr/bin/defaults", $0.writeArguments) }
        if let restart { steps.append(.restart(restart)) }
        let state = off.count == values.count ? L("Not set yet.") : L("\(off.count) of \(values.count) values aren't set.")
        return Finding(.needed(note.map { state + " " + $0 } ?? state), steps: steps)
    }

    /// A value that names a place under the home folder, with the home folder filled in.
    func resolved(_ value: DefaultsValue, _ system: System) -> DefaultsValue {
        guard case .string(let text) = value.value, text.hasPrefix("~") else { return value }
        return DefaultsValue(value.domain, value.key, .string(system.expand(text)))
    }
}

public enum MacDefaults {
    static let global = "NSGlobalDomain"
    static let finder = "com.apple.finder"

    public static let all: [DefaultsCheck] = [
        DefaultsCheck(id: "macos.extensions", title: L("Show every file extension"),
                      why: L("main.ts and main.js shouldn't look the same in Finder."),
                      values: [DefaultsValue(global, "AppleShowAllExtensions", .bool(true))], restart: "Finder"),
        DefaultsCheck(id: "macos.hidden", title: L("Show hidden files in Finder"),
                      why: L(".env, .gitignore and .github are files like any other."),
                      values: [DefaultsValue(finder, "AppleShowAllFiles", .bool(true))], restart: "Finder"),
        DefaultsCheck(id: "macos.finderbars", title: L("Path and status bars in Finder"),
                      why: L("Where a folder is and how much it holds, without asking."),
                      values: [DefaultsValue(finder, "ShowPathbar", .bool(true)), DefaultsValue(finder, "ShowStatusBar", .bool(true))],
                      restart: "Finder"),
        DefaultsCheck(id: "macos.findersearch", title: L("Finder searches the current folder"),
                      why: L("Searching in a project folder finds files of that project, not of the whole Mac."),
                      values: [DefaultsValue(finder, "FXDefaultSearchScope", .string("SCcf"))], restart: "Finder"),
        DefaultsCheck(id: "macos.dsstore", title: L("No .DS_Store on network and USB drives"),
                      why: L("Finder leaves .DS_Store files in every folder it opens on a share; they end up in other people's repositories."),
                      values: [DefaultsValue("com.apple.desktopservices", "DSDontWriteNetworkStores", .bool(true)),
                               DefaultsValue("com.apple.desktopservices", "DSDontWriteUSBStores", .bool(true))]),
        DefaultsCheck(id: "macos.keyrepeat", title: L("Fast key repeat"),
                      why: L("Holding a key moves through code quickly, and repeats instead of offering accented letters."),
                      values: [DefaultsValue(global, "KeyRepeat", .int(2)), DefaultsValue(global, "InitialKeyRepeat", .int(15)),
                               DefaultsValue(global, "ApplePressAndHoldEnabled", .bool(false))],
                      note: L("It takes effect after you log out and back in.")),
        DefaultsCheck(id: "macos.smarttyping", title: L("No smart quotes, dashes or autocorrect"),
                      why: L("Curly quotes and em dashes break code pasted from notes, chats and issue trackers."),
                      values: [DefaultsValue(global, "NSAutomaticQuoteSubstitutionEnabled", .bool(false)),
                               DefaultsValue(global, "NSAutomaticDashSubstitutionEnabled", .bool(false)),
                               DefaultsValue(global, "NSAutomaticSpellingCorrectionEnabled", .bool(false)),
                               DefaultsValue(global, "NSAutomaticPeriodSubstitutionEnabled", .bool(false))],
                      note: L("Apps see it when they start again.")),
        DefaultsCheck(id: "macos.panels", title: L("Save and print dialogs open expanded"),
                      why: L("The folder tree is there at once."),
                      values: [DefaultsValue(global, "NSNavPanelExpandedStateForSaveMode", .bool(true)),
                               DefaultsValue(global, "NSNavPanelExpandedStateForSaveMode2", .bool(true)),
                               DefaultsValue(global, "PMPrintingExpandedStateForPrint", .bool(true)),
                               DefaultsValue(global, "PMPrintingExpandedStateForPrint2", .bool(true))]),
        DefaultsCheck(id: "macos.savelocal", title: L("New documents are saved on this Mac"),
                      why: L("Not in iCloud Drive unless you choose it."),
                      values: [DefaultsValue(global, "NSDocumentSaveNewDocumentsToCloud", .bool(false))]),
        DefaultsCheck(id: "macos.screenshots", title: L("Screenshots in ~/Pictures/Screenshots"),
                      why: L("Not on the Desktop, between your files."),
                      values: [DefaultsValue("com.apple.screencapture", "location", .string("~/Pictures/Screenshots"))],
                      restart: "SystemUIServer", folder: "~/Pictures/Screenshots"),
    ]
}
