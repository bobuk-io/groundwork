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

    // MARK: The way from the checklist to a run

    /// Nothing here changes the theme, so its settings can go at once.
    private let theme: ThemeStore = {
        let (defaults, suite) = IsolatedDefaults.make()
        defer { IsolatedDefaults.remove(suite) }
        return ThemeStore(defaults: defaults, defaultAppearance: .light, defaultPreset: .amber, appliesToApplication: false)
    }()

    private func recorded(_ dir: TemporaryDirectory) async -> (model: ChecklistModel, mac: RecordingSystem) {
        let store = JSONFileStore<Config>(url: dir.url.appendingPathComponent("config.json")) { Config() }
        try? store.save(Config(values: [Config.terminalKey: "ghostty", Config.editorKey: "zed"]))
        let mac = RecordingSystem()
        let model = ChecklistModel(system: mac, store: store)
        await model.refresh()
        return (model, mac)
    }

    /// A view in a window that is never shown: a ScrollView lays out what it holds only in a window.
    private func host(_ view: some View, size: NSSize? = nil) async throws -> (window: NSWindow, view: NSView) {
        let host = NSHostingView(rootView: view.environment(\.accessibilityEnabled, true))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        for _ in 0..<100 {
            host.layoutSubtreeIfNeeded()
            if let scroll = scrollView(host), scroll.documentView?.frame.height ?? 0 > 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!window.isVisible)
        return (window, host)
    }

    private func value(_ name: String, of object: NSObject) -> Any? {
        let selector = NSSelectorFromString(name)
        return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
    }

    private func elements(_ root: NSObject, _ depth: Int = 0) -> [NSObject] {
        let children = value("accessibilityChildren", of: root) as? [NSObject] ?? []
        return depth > 60 ? [] : [root] + children.flatMap { elements($0, depth + 1) }
    }

    /// The elements a ScrollView holds in these columns, from top to bottom. SwiftUI answers for them only
    /// where a person points, so the content is scrolled a page at a time and asked every few points.
    private func scrolled(_ window: NSWindow, _ view: NSView, x columns: [CGFloat]) async throws -> [NSObject] {
        let scroll = try #require(scrollView(view)), document = try #require(scroll.documentView)
        let page = scroll.contentView.bounds.height, end = document.frame.height
        var found: [NSObject] = []
        var y: CGFloat = 1
        while y < end {
            let top = min(max(0, end - page), (y / page).rounded(.down) * page)
            if scroll.documentVisibleRect.minY != top {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: top))
                scroll.reflectScrolledClipView(scroll.contentView)
                try await Task.sleep(for: .milliseconds(30))
                view.layoutSubtreeIfNeeded()
            }
            for x in columns {
                let point = scroll.contentView.convert(NSPoint(x: x, y: y), to: nil)
                guard let hit = view.accessibilityHitTest(window.convertPoint(toScreen: point)) as? NSObject, !(hit is NSView) else { continue }
                if !found.contains(where: { $0 === hit }) { found.append(hit) }
            }
            y += 8
        }
        return found
    }

    private func label(_ element: NSObject) -> String {
        let label = value("accessibilityLabel", of: element) as? String ?? ""
        return label.isEmpty ? value("accessibilityValue", of: element) as? String ?? "" : label
    }

    private func buttons(_ root: NSView, _ name: String) -> [NSObject] { buttons(elements(root), name) }

    private func buttons(_ elements: [NSObject], _ name: String) -> [NSObject] {
        elements.filter { label($0) == name && value("accessibilityRole", of: $0) as? String == NSAccessibility.Role.button.rawValue }
    }

    private func enabled(_ element: NSObject) -> Bool { element.value(forKey: "accessibilityEnabled") as? Bool ?? false }

    private func press(_ element: NSObject) { _ = element.perform(NSSelectorFromString("accessibilityPerformPress")) }

    private func sheet(_ model: ChecklistModel, _ ids: [String], pasteboard: NSPasteboard, scale: CGFloat = 1, close: @escaping () -> Void = {}) async throws -> (window: NSWindow, view: NSView) {
        try await host(PlanSheet(plan: Plan(ids: ids), model: model, tokens: theme.tokens, palette: theme.pickerPalette, pasteboard: pasteboard, close: close)
            .environment(\.panelTextScale, scale))
    }

    @Test func remainingCountsSkippedChecksToo() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let model = model(dir)
        await model.refresh()
        let before = model.toDoCount
        #expect(before == model.toDo.count && before + model.readyCount == model.results.count)
        #expect(before > model.needed.count, "the demo Mac has checks done by hand")
        let id = try #require(model.needed.first?.check.id)
        model.setSkipped(id, true)
        #expect(model.toDoCount == before && model.toDo.contains { $0.check.id == id })
        let summary = model.summary(model.results.map(\.check.id))
        #expect(summary.remaining == before && summary.selected == model.needed.count && summary.terminal.id == "ghostty")
    }

    @Test func viewPlanShowsThePlanAndRunsNothing() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let (model, mac) = await recorded(dir)
        let (window, view) = try await host(ChecklistView(model: model, theme: theme), size: NSSize(width: 760, height: 2400))
        defer { window.close() }
        // The window looks at the Mac once when it appears.
        for _ in 0..<100 where model.busy { try await Task.sleep(for: .milliseconds(10)) }
        view.layoutSubtreeIfNeeded()
        let calls = mac.calls.count
        let bulk = try #require(buttons(view, "View plan").first)
        #expect(enabled(bulk) && (value("accessibilityHelp", of: bulk) as? String)?.contains("nothing runs until you press Run") == true)
        // The plan is taken away in the same turn, before SwiftUI could put its sheet on the screen.
        press(bulk)
        let all = model.shownPlan?.ids
        model.shownPlan = nil
        #expect(all == model.needed.map(\.check.id))
        let rows = try await scrolled(window, view, x: [650])
        for check in model.needed.map(\.check) {
            let one = try #require(buttons(rows, "View plan: \(check.title)").first, "\(rows.map(label))")
            #expect(enabled(one) && (value("accessibilityHelp", of: one) as? String)?.contains("until you press Run") == true)
            press(one)
            let ids = model.shownPlan?.ids
            model.shownPlan = nil
            #expect(ids == [check.id])
        }
        #expect(mac.calls.count == calls && model.fixing.isEmpty && model.report.isEmpty && model.adminTerminal == nil)
    }

    @Test func thePlanShowsEveryStepAndCopyTakesAllOfIt() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let (model, mac) = await recorded(dir)
        let calls = mac.calls.count
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let general = NSPasteboard.general.changeCount
        let ids = model.needed.map(\.check.id)
        let (window, view) = try await sheet(model, ids, pasteboard: pasteboard)
        defer { window.close() }
        let content = try await scrolled(window, view, x: [40, 545])
        let words = content.map(label)
        let summary = model.summary(ids)
        let first = try #require(words.firstIndex(of: summary.title))
        // Each place, then each check, in the order of the run; every step has its text and a Copy.
        let steps = Place.allCases.flatMap { place in model.needed.flatMap(\.finding.steps).filter { Place($0) == place } }
        let texts = steps.map(describe)
        let shown = words.enumerated().filter { texts.contains($0.element) }
        #expect(shown.map(\.element) == texts)
        #expect(shown.allSatisfy { $0.offset > first })
        #expect(first == 0 && words.last == "Copy", "the summary is first, the last command can be reached")
        let copies = buttons(content, "Copy")
        try #require(copies.count == texts.count)
        for (copy, text) in zip(copies, texts) {
            press(copy)
            #expect(pasteboard.string(forType: .string) == text)
        }
        // The longest one, a root script of many lines, is whole.
        let script = try #require(model.needed.flatMap(\.finding.steps).compactMap { if case .root(let script) = $0 { script } else { nil } }.max { $0.count < $1.count })
        #expect(script.count > 1000 && script.contains("\n"))
        press(copies[try #require(texts.firstIndex(of: script))])
        #expect(pasteboard.string(forType: .string) == script)
        #expect(NSPasteboard.general.changeCount == general)
        #expect(mac.calls.count == calls && model.fixing.isEmpty && model.adminTerminal == nil)
    }

    @Test func cancelClosesAndRunsNothing() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let (model, mac) = await recorded(dir)
        let calls = mac.calls.count
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var closed = 0
        let (window, view) = try await sheet(model, model.needed.map(\.check.id), pasteboard: pasteboard) { closed += 1 }
        defer { window.close() }
        press(try #require(buttons(view, "Cancel").first))
        try await Task.sleep(for: .milliseconds(100))
        #expect(closed == 1 && mac.calls.count == calls && model.report.isEmpty && model.fixing.isEmpty)
    }

    @Test func runDoesOnlyTheSelectedFixesInTheOrderOfTheBatch() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let (model, mac) = await recorded(dir)
        // One left out by a skip, one by not being asked for; a manual one is asked for in vain.
        let skipped = try #require(model.needed.first { $0.finding.steps.contains { Place($0) == .you } }?.check.id)
        model.setSkipped(skipped, true)
        let left = try #require(model.needed.last?.check.id)
        let manual = try #require(model.toDo.first { !$0.finding.state.needsWork }?.check.id)
        let chosen = model.needed.filter { $0.check.id != left }
        #expect(Set(chosen.flatMap(\.finding.steps).map(Place.init)) == Set(Place.allCases))
        let ids = [manual, skipped] + chosen.map(\.check.id).reversed()
        let looks = Set(mac.calls), before = mac.calls.count
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var closed = false
        let (window, view) = try await sheet(model, ids, pasteboard: pasteboard) { closed = true }
        defer { window.close() }
        let run = try #require(buttons(view, "Run").first)
        #expect(enabled(run))
        let expected = RecordingSystem.calls(of: Batch(chosen.flatMap(\.finding.steps)), terminal: "ghostty")
        press(run)
        for _ in 0..<500 where model.report.isEmpty || model.busy { try await Task.sleep(for: .milliseconds(10)) }
        #expect(closed && !model.busy)
        let after = Array(mac.calls.dropFirst(before))
        #expect(Array(after.prefix(expected.count)) == expected)
        // The rest is the look at the Mac after a run.
        #expect(after.dropFirst(expected.count).allSatisfy(looks.contains))
    }

    @Test func runIsOffForAnEmptyPlanAndWhileBusy() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let (model, mac) = await recorded(dir)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var windows: [NSWindow] = []
        defer { windows.forEach { $0.close() } }
        func run(_ ids: [String]) async throws -> NSObject {
            let (window, view) = try await sheet(model, ids, pasteboard: pasteboard)
            windows.append(window)
            return try #require(buttons(view, "Run").first)
        }
        let calls = mac.calls.count
        let manual = model.toDo.filter { !$0.fixable }.map(\.check.id)
        for ids in [[], manual] {
            let button = try await run(ids)
            #expect(!enabled(button))
            press(button)
            await model.fix(ids)
        }
        #expect(mac.calls.count == calls)
        let ids = model.needed.map(\.check.id)
        let ready = try await run(ids)
        #expect(enabled(ready))
        mac.hold(true)
        let looking = Task { await model.refresh() }
        while !model.busy { await Task.yield() }
        let button = try await run(ids)
        #expect(!enabled(button))
        press(button)
        #expect(model.fixing.isEmpty)
        mac.hold(false)
        await looking.value
        let again = try await run(ids)
        #expect(model.report.isEmpty && enabled(again))
    }

    /// Nothing is cut at any size: the scrolled part ends below the last command, and it can be reached.
    @Test(arguments: [0.8, 1, 1.5, 2] as [CGFloat])
    func thePlanScrollsToItsLastCommand(_ scale: CGFloat) async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-test")
        defer { dir.remove() }
        let (model, _) = await recorded(dir)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let ids = model.needed.map(\.check.id)
        let (window, view) = try await sheet(model, ids, pasteboard: pasteboard, scale: scale)
        defer { window.close() }
        #expect(view.fittingSize.width == PlanSheet.width(scale))
        let scroll = try #require(scrollView(view)), document = try #require(scroll.documentView)
        let whole = NSHostingView(rootView: PlanContent(checks: model.plan(ids), summary: model.summary(ids), tokens: theme.tokens,
                                                        palette: theme.pickerPalette) { _ in }
            .environment(\.panelTextScale, scale).frame(width: scroll.contentView.bounds.width)).fittingSize
        #expect(abs(document.frame.height - whole.height) <= 1 && document.frame.height > scroll.contentView.bounds.height)
        #expect(document.frame.width <= scroll.contentView.bounds.width + 1)
        scrollToEnd(scroll)
        #expect(scroll.documentVisibleRect.maxY >= document.frame.height - 1)
    }

    private func scrollView(_ view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { self.scrollView($0) }.first
    }

    private func scrollToEnd(_ scroll: NSScrollView) {
        guard let document = scroll.documentView else { return }
        let end = max(0, document.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? end : 0))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// Tiles for one line, for the next, and one whose name is wider than the whole guide. None of these
    /// apps has to be on this Mac: a missing one shows the icon of its kind.
    private static let tiles = ["/Applications/Made Up.app", "/Applications/Demo Editor.app", "/Applications/Third.app",
                                "/Applications/An Editor With a Name That Is Wider Than the Whole Guide.app"]

    private func guide(_ items: [String], tokens: ThemeTokens) -> DragGuideView {
        DragGuideView(items: items, guide: Guide(steps: [.open(Settings.developerTools)], count: items.count), tokens: tokens, phase: 0.85)
    }

    /// The icons to drag stand in lines inside the guide, each with its name, none over another.
    @Test func theTilesOfTheGuideWrapInsideIt() async throws {
        let (window, view) = try await host(guide(Self.tiles, tokens: theme.tokens))
        defer { window.close() }
        #expect(view.frame.width == 320)
        let all = elements(view)
        let frames = try Self.tiles.map { path in
            let parts = all.filter { label($0) == AppTile.name(path) }.compactMap { ($0.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue }
            let first = try #require(parts.first, "no tile \(path) in \(all.map(label))")
            return window.convertFromScreen(parts.dropFirst().reduce(first) { $0.union($1) })
        }
        for (index, frame) in frames.enumerated() {
            #expect(frame.minX >= 16 && frame.maxX <= 304, "\(Self.tiles[index]) leaves the guide: \(frame)")
            #expect(frame.minY >= 16)
            #expect(frames[..<index].allSatisfy { !$0.intersects(frame) })
        }
        // Two fit in the first line, the third begins the next, the wide one has a line of its own.
        #expect(frames[0].midY == frames[1].midY && frames[0].maxX < frames[1].minX)
        #expect(frames[2].maxY < frames[0].minY && frames[2].minX == frames[0].minX)
        #expect(frames[3].maxY < frames[2].minY && frames[3].minX == frames[0].minX)
    }

    private nonisolated static let previews = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"]

    /// One picture in the preview folder; it fails when the picture is empty.
    private func draw(_ view: some View, _ name: String, dark: Bool, size: NSSize, toEnd: Bool = false) async throws {
        let folder = try #require(Self.previews)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        // Only in a window, never a shown one, does a ScrollView know how far it goes.
        let window = toEnd ? NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false) : nil
        window?.isReleasedWhenClosed = false
        window?.contentView = hosting
        defer { window?.close() }
        try await Task.sleep(for: .milliseconds(200))
        hosting.layoutSubtreeIfNeeded()
        if toEnd {
            let scroll = try #require(scrollView(hosting))
            scrollToEnd(scroll)
            try await Task.sleep(for: .milliseconds(100))
            hosting.layoutSubtreeIfNeeded()
            let end = try #require(scroll.documentView).frame.height
            #expect(end > 0 && scroll.documentVisibleRect.maxY >= end - 1, "\(name) is not at its end")
        }
        hosting.displayIfNeeded()
        let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(dark ? "dark" : "light").png")
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        // A picture of one color is no preview.
        var colors = Set<String>()
        looking: for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
                colors.insert(bitmap.colorAt(x: x, y: y)?.description ?? "")
                if colors.count > 5 { break looking }
            }
        }
        #expect(colors.count > 5, "\(url.lastPathComponent) is empty")
    }

    /// `BOBUKKIT_PREVIEW_DIR=/tmp/x swift test --filter preview` draws the window to look at.
    @Test(.enabled(if: ChecklistViewTests.previews != nil, "BOBUKKIT_PREVIEW_DIR isn't set")) func preview() async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-preview")
        defer { dir.remove() }
        let (defaults, suite) = IsolatedDefaults.make()
        defer { IsolatedDefaults.remove(suite) }
        let model = model(dir)
        await model.refresh()
        for dark in [false, true] {
            let theme = ThemeStore(defaults: defaults, defaultAppearance: dark ? .dark : .light, defaultPreset: .amber,
                                   appliesToApplication: false)
            try await draw(ChecklistView(model: model, theme: theme), "checklist", dark: dark, size: NSSize(width: 760, height: 1500))
            try await draw(ChecklistView(model: model, theme: theme, showAll: true, expanded: ["apps.editor.shell"]), "all", dark: dark,
                           size: NSSize(width: 760, height: 2300))
            let apps = ["/System/Applications/Utilities/Terminal.app"]
            for phase in dark ? [0.85] : [0.05, 0.3, 0.52, 0.66, 0.85] {
                let guide = DragGuideView(items: apps, guide: Guide(steps: [.open(Settings.developerTools)], count: 1), tokens: theme.tokens, phase: phase)
                try await draw(guide, "guide-\(Int(phase * 100))", dark: dark, size: NSHostingView(rootView: guide).fittingSize)
            }
            let tiles = guide(Self.tiles, tokens: theme.tokens)
            try await draw(tiles, "guide-tiles", dark: dark, size: NSHostingView(rootView: tiles).fittingSize)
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

    /// The plan's pictures, also with `--filter preview`.
    @Test(.enabled(if: ChecklistViewTests.previews != nil, "BOBUKKIT_PREVIEW_DIR isn't set"), arguments: [false, true]) func previewPlan(dark: Bool) async throws {
        let dir = try TemporaryDirectory(prefix: "groundwork-preview")
        defer { dir.remove() }
        let (defaults, suite) = IsolatedDefaults.make()
        defer { IsolatedDefaults.remove(suite) }
        let model = model(dir)
        await model.refresh()
        let theme = ThemeStore(defaults: defaults, defaultAppearance: dark ? .dark : .light, defaultPreset: .amber, appliesToApplication: false)
        // One check and all of them, at the standard size and enlarged: the sheet as it opens, scrolled to
        // its last command, and everything it scrolls in one picture.
        for (name, ids) in [("single", ["tools.touchid"]), ("long", model.needed.map(\.check.id))] {
            #expect(!model.plan(ids).isEmpty)
            for scale in [1, 1.5, 2] as [CGFloat] {
                let file = "plan-\(name)-\(Int(scale * 100))"
                let sheet = PlanSheet(plan: Plan(ids: ids), model: model, tokens: theme.tokens, palette: theme.pickerPalette, close: {})
                    .environment(\.panelTextScale, scale)
                let size = NSHostingView(rootView: sheet).fittingSize
                try await draw(sheet, file, dark: dark, size: size)
                try await draw(sheet, file + "-end", dark: dark, size: size, toEnd: true)
                let content = PlanContent(checks: model.plan(ids), summary: model.summary(ids), tokens: theme.tokens, palette: theme.pickerPalette) { _ in }
                    .frame(width: PlanSheet.width(scale))
                    .background(theme.tokens.panelColor)
                    .foregroundStyle(theme.tokens.inkColor)
                    .environment(\.panelTextScale, scale)
                try await draw(content, file + "-whole", dark: dark, size: NSHostingView(rootView: content).fittingSize)
            }
        }
    }
}

/// The demo Mac with a record of every call, so a test can say that nothing at all was asked of it.
final class RecordingSystem: System, @unchecked Sendable {
    private let demo = DemoSystem()
    private let lock = NSLock()
    private var record: [String] = []
    private var held = false

    var home: String { demo.home }
    var calls: [String] { lock.withLock { record } }

    /// Holds every program back, so a look at the Mac doesn't end.
    func hold(_ on: Bool) { lock.withLock { held = on } }

    private func note(_ call: String) { lock.withLock { record.append(call) } }

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async -> Run {
        note(Self.run(executable, arguments))
        while lock.withLock({ held }) { try? await Task.sleep(for: .milliseconds(2)) }
        return await demo.run(executable, arguments, timeout: timeout)
    }

    func exists(_ path: String) -> Bool { demo.exists(path) }
    func read(_ path: String) -> Swift.Result<Data, ReadProblem> { demo.read(path) }
    func defaultApp(for type: String) -> String? { demo.defaultApp(for: type) }

    func append(_ text: String, to path: String) throws { note("append \(path) \(text)") }
    func runAsAdmin(_ script: String) async -> Run { note("admin \(script)"); return Run(status: 0) }
    func runInTerminal(_ script: String, app: TerminalApp) async -> Run { note("terminal \(app.id) \(script)"); return Run(status: 0) }
    func open(_ url: String) async -> Run { note("open \(url)"); return Run(status: 0) }
    func setDefaultApp(_ bundleID: String, for type: String) -> Bool { note("handler \(bundleID) \(type)"); return true }

    private static func run(_ executable: String, _ arguments: [String]) -> String { "run " + ([executable] + arguments).joined(separator: " ") }

    /// What a run of this batch asks of the Mac, in order.
    static func calls(of batch: Batch, terminal: String) -> [String] {
        batch.own.flatMap { step -> [String] in
            switch step {
            case .run(let executable, let arguments): [run(executable, arguments)]
            case .append(let text, let path): ["append \(path) \(text)"]
            case .handler(let id, _, let types): types.map { "handler \(id) \($0)" }
            default: []
            }
        }
        + [batch.rootScript.map { "admin " + $0 }, batch.terminalScript.map { "terminal \(terminal) " + $0 }].compactMap { $0 }
        + batch.restarts.map { run("/usr/bin/killall", [$0]) }
        + batch.opens.map { "open " + $0 }
    }
}
