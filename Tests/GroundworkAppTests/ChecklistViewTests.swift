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
        ChecklistModel(system: DemoSystem(), store: JSONFileStore(url: dir.url.appendingPathComponent("config.json")) { Config() })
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
        for dark in [false, true] {
            let theme = ThemeStore(defaults: defaults, defaultAppearance: dark ? .dark : .light, defaultPreset: .amber,
                                   appliesToApplication: false)
            let hosting = NSHostingView(rootView: ChecklistView(model: model, theme: theme))
            hosting.frame = NSRect(x: 0, y: 0, width: 760, height: 1500)
            hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try await Task.sleep(for: .milliseconds(200))
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            let url = URL(fileURLWithPath: folder).appendingPathComponent("checklist-\(dark ? "dark" : "light").png")
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        }
    }
}
