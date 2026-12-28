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
        makeMenu().install()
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
            window.title = L("Settings")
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
        if let folder = snapshotFolder {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { Self.snapshot(into: folder) }
        }
    }

    /// `--demo --snapshot <folder>`: every visible window drawn by the app itself (no Screen
    /// Recording permission needed) as `<n>.png`, then quit. For the site's screenshots.
    private let snapshotFolder: String? = {
        let arguments = CommandLine.arguments
        guard arguments.contains("--demo"), let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }()

    private static func snapshot(into folder: String) {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let windows = NSApplication.shared.windows.filter { $0.isVisible && $0.frame.width >= 120 && $0.frame.height >= 120 }
        for (index, window) in windows.enumerated() {
            // At 2× (or the screen's scale when higher), as a Retina screenshot would be.
            guard let view = window.contentView?.superview ?? window.contentView,
                  let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * max(2, window.backingScaleFactor)),
                                                pixelsHigh: Int(view.bounds.height * max(2, window.backingScaleFactor)), bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            bitmap.size = view.bounds.size
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(index).png")
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
            print(url.path, window.title, Int(window.frame.width), Int(window.frame.height))
        }
        // An open sheet keeps `terminate` waiting: nothing here needs saving.
        fflush(stdout)
        exit(0)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { checklist.show() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func showSettings() { settings.show() }
    @objc private func showChecklist() { checklist.show() }

    private func makeMenu() -> MainMenu {
        let menu = MainMenu(app: "Groundwork", target: self, settings: #selector(showSettings))
        menu.edit()
        menu.window { $0.item(L("Checklist"), #selector(showChecklist), "1") }
        return menu
    }
}
