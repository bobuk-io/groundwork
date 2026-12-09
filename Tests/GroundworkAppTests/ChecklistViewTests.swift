import AppKit
import BobukCore
import BobukTestSupport
import BobukUI
@testable import Groundwork
import GroundworkCore
import SwiftUI
import Testing

@MainActor @Suite(.serialized) struct ChecklistViewTests {
    func model(_ dir: TemporaryDirectory) -> ChecklistModel {
        ChecklistModel.demo(file: dir.url.appendingPathComponent("config.json"))
    }

    @Test func theDemoMacHasThingsToFixAndSkippingIsSaved() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let model = model(dir)
        await model.refresh()
        #expect(model.results.count == Catalog.all.count)
        #expect(!model.needed.isEmpty)
        let first = try #require(model.needed.first?.check.id)
        model.setSkipped(first, true)
        #expect(!model.needed.contains { $0.check.id == first })
        let saved = try JSONDecoder().decode(Config.self, from: Data(contentsOf: dir.url.appendingPathComponent("config.json")))
        #expect(saved.skipped == [first])
        #expect(saved.values[Config.editorKey] == "zed")
        await model.fix([model.needed[0].check.id])
        #expect(!model.report.isEmpty && !model.reportFailed)
    }

    /// `BOBUKKIT_PREVIEW_DIR=/tmp/x swift test --filter preview` draws the window to look at.
    @Test func preview() async throws {
        guard let folder = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"] else { return }
        let dir = try TemporaryDirectory(prefix: "groundwork-preview")
        defer { dir.remove() }
        let (defaults, suite) = IsolatedDefaults.make()
        defer { IsolatedDefaults.remove(suite) }
        let model = model(dir)
        await model.refresh()
        func draw<V: View>(_ view: V, _ name: String, dark: Bool, size: NSSize) async throws {
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try await Task.sleep(for: .milliseconds(200))
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }
        for dark in [false, true] {
            let theme = ThemeStore(defaults: defaults, defaultAppearance: dark ? .dark : .light, defaultPreset: .amber,
                                   appliesToApplication: false)
            try await draw(ChecklistView(model: model, theme: theme), "checklist", dark: dark, size: NSSize(width: 760, height: 1500))
            try await draw(ChecklistView(model: model, theme: theme, showAll: true, expanded: ["apps.editor.shell"]), "all", dark: dark,
                           size: NSSize(width: 760, height: 2300))
            try await draw(PlanSheet(plan: Plan(ids: model.needed.map(\.check.id)), model: model, tokens: theme.tokens,
                                     palette: theme.pickerPalette, close: {}),
                           "plan", dark: dark, size: NSSize(width: 600, height: 620))
            let apps = ["/System/Applications/Utilities/Terminal.app"]
            for phase in dark ? [0.85] : [0.05, 0.3, 0.52, 0.66, 0.85] {
                let guide = DragGuideView(items: apps, guide: Guide(steps: [.open(Settings.developerTools)], count: 1), tokens: theme.tokens, phase: phase)
                try await draw(guide, "guide-\(Int(phase * 100))", dark: dark, size: NSHostingView(rootView: guide).fittingSize)
            }
            let asking = MiniTerminal(command: "sudo sh /var/folders/xy/T/Groundwork/groundwork-root-1a2b3c4d.sh")
            asking.preview("Password for demo: ", echoes: false)
            try await draw(MiniTerminalSheet(session: asking, tokens: theme.tokens, palette: theme.pickerPalette, close: {}),
                           "terminal-asking", dark: dark, size: NSSize(width: 640, height: 440))
            let done = MiniTerminal(command: "sudo sh /var/folders/xy/T/Groundwork/groundwork-root-1a2b3c4d.sh")
            done.preview("Password for demo:\n+ /Users/demo/Library/Caches\n+ /Users/demo/Library/Developer/Xcode/DerivedData\n", echoes: true, status: 0)
            try await draw(MiniTerminalSheet(session: done, tokens: theme.tokens, palette: theme.pickerPalette, close: {}),
                           "terminal-done", dark: dark, size: NSSize(width: 640, height: 440))
            let disk = DragGuideView(items: apps, guide: Guide(steps: [.open(Settings.fullDiskAccess)], count: 1), tokens: theme.tokens, phase: 0.85)
            try await draw(disk, "guide-disk", dark: dark, size: NSHostingView(rootView: disk).fittingSize)
        }
    }
}
