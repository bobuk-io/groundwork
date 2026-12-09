import AppKit
import BobukCore
import BobukSystem
import BobukUI
import GroundworkCore
import SwiftUI

private func t(_ key: String.LocalizationValue) -> String { L10n.string(key) }

@MainActor extension ThemeStore {
    static let groundwork = ThemeStore(keys: StorageKeys(appearance: "appTheme", palette: "appThemePalette"),
                                       defaultAppearance: .system, defaultPreset: .amber)
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    /// `--demo`: a made-up Mac and a throwaway config, for screenshots.
    private let model = CommandLine.arguments.contains("--demo")
        ? ChecklistModel.demo(file: URL(fileURLWithPath: NSTemporaryDirectory() + "groundwork-demo.json"))
        : ChecklistModel()
    /// `--demo --show plan|terminal|settings|guide`: what opens by itself, for screenshots.
    private let shows: String? = {
        let arguments = CommandLine.arguments
        guard arguments.contains("--demo"), let index = arguments.firstIndex(of: "--show"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }()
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
        }, rootView: { [model, shows] in ChecklistView(model: model, theme: theme, opensPlan: shows == "plan") })
        settings = HostedWindowController(frameName: "Settings", window: {
            let size = ChromeMetrics.windowSize(forBody: NSSize(width: 480, height: 680))
            let window = ChromeWindow(contentRect: NSRect(origin: .zero, size: size), theme: theme, resizable: false, showsTitle: true)
            window.title = t("Settings")
            return window
        }, rootView: { [model] in SettingsView(model: model, theme: theme) })
        checklist.show()
        switch shows {
        case "settings": settings.show()
        case "terminal": model.adminTerminal = MiniTerminal.demo
        case "guide":
            // After the app became active: coming back to Groundwork closes the guide.
            if let app = AppBundle.applicationURL?.path {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    DragGuide.shared.show(items: [app], steps: [.open(Settings.fullDiskAccess)], theme: theme) {}
                }
            }
        default: break
        }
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
        app.addItem(withTitle: t("About Groundwork"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: t("Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: t("Hide Groundwork"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: t("Quit Groundwork"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app

        let edit = NSMenu(title: t("Edit"))
        edit.addItem(withTitle: t("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: t("Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: t("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: t("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: t("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: t("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit

        let window = NSMenu(title: t("Window"))
        window.addItem(withTitle: t("Checklist"), action: #selector(showChecklist), keyEquivalent: "1").target = self
        window.addItem(withTitle: t("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = window
        NSApplication.shared.windowsMenu = window
        return main
    }
}
