import AppKit
import BobukCore
import BobukSystem
import BobukUI
import GroundworkCore
import SwiftUI

@MainActor extension ThemeStore {
    static let groundwork = ThemeStore(keys: StorageKeys(appearance: "appTheme", palette: "appThemePalette"),
                                       defaultAppearance: .system, defaultPreset: .amber)
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// `--demo`: a made-up Mac and a throwaway config, for screenshots.
    private let model = CommandLine.arguments.contains("--demo")
        ? ChecklistModel(system: DemoSystem(), store: Config.store(AppPaths(supportFolder: "Groundwork", overrideVariable: "GROUNDWORK_DEMO",
                                                                            environment: ["GROUNDWORK_DEMO": NSTemporaryDirectory() + "groundwork-demo.json"])))
        : ChecklistModel()
    private var checklist: HostedWindowController!
    private var settings: HostedWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.mainMenu = makeMenu()
        let theme = ThemeStore.groundwork
        checklist = HostedWindowController(frameName: "Checklist", releasesContentOnClose: false, window: {
            let window = ChromeWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 720), theme: theme, showsTitle: true)
            window.title = "Groundwork"
            window.minSize = NSSize(width: 640, height: 560)
            return window
        }, rootView: { [model] in ChecklistView(model: model, theme: theme) })
        settings = HostedWindowController(frameName: "Settings", window: {
            let size = ChromeMetrics.windowSize(forBody: NSSize(width: 480, height: 600))
            let window = ChromeWindow(contentRect: NSRect(origin: .zero, size: size), theme: theme, resizable: false, showsTitle: true)
            window.title = "Settings"
            return window
        }, rootView: { [model] in SettingsView(model: model, theme: theme) })
        checklist.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { checklist.show() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func showSettings() { settings.show() }
    @objc private func showChecklist() { checklist.show() }

    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        let app = NSMenu(title: "Groundwork")
        app.addItem(withTitle: "About Groundwork", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Groundwork", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Groundwork", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Checklist", action: #selector(showChecklist), keyEquivalent: "1").target = self
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = window
        NSApplication.shared.windowsMenu = window
        return main
    }
}
