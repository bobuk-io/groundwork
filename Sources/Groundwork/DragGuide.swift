import AppKit
import BobukCore
import BobukUI
import GroundworkCore
import SwiftUI

private func t(_ key: String.LocalizationValue) -> String { L10n.string(key) }

/// Beside System Settings, after Open: a small panel that shows, again and again, the app's icon
/// dragged into the list and switched on, with the real icons under it to drag from. It closes
/// when the person comes back to Groundwork (which then checks again) or presses Esc.
@MainActor final class DragGuide {
    static let shared = DragGuide()

    private var panel: BobukPanel?
    private var activation: NSObjectProtocol?
    private var placing: Task<Void, Never>?

    /// The list an `.open` step shows, by its name in System Settings.
    static func list(for steps: [Step]) -> String {
        for step in steps {
            if case .open(let url) = step {
                if url == Settings.fullDiskAccess { return t("Full Disk Access") }
                if url == Settings.developerTools { return t("Developer Tools") }
            }
        }
        return t("The list")
    }

    func show(apps: [String], list: String, theme: ThemeStore, onReturn: @escaping @MainActor () -> Void) {
        close()
        guard !apps.isEmpty else { return }
        let panel = BobukPanel(kind: .floating)
        panel.bindTheme(theme)
        // The person works in System Settings meanwhile: losing key status must not close it.
        panel.dismissesOnResignKey = false
        panel.onDismiss = { [weak self] _ in self?.close() }
        let view = DragGuideView(apps: apps, list: list, tokens: theme.tokens)
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        panel.setContentSize(size)
        self.panel = panel
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.close()
                onReturn()
            }
        }
        placing = Task { [weak self] in
            // System Settings opens its window a moment after `open`: stand beside it once it is there.
            var settings: NSRect?
            for _ in 0..<15 {
                settings = Self.settingsWindow()
                if settings != nil { break }
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard let self, let panel = self.panel, !Task.isCancelled else { return }
            panel.setFrameOrigin(Self.origin(for: size, beside: settings))
            panel.orderFrontRegardless()
        }
    }

    func close() {
        placing?.cancel()
        placing = nil
        if let activation { NotificationCenter.default.removeObserver(activation) }
        activation = nil
        panel?.orderOut(nil)
        panel = nil
    }

    /// The frame of System Settings' window in screen coordinates; nil while it has none.
    static func settingsWindow() -> NSRect? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        for window in windows where (window[kCGWindowOwnerPID as String] as? pid_t) == pid && (window[kCGWindowLayer as String] as? Int) == 0 {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 200 else { continue }
            // Window lists count from the top of the main screen; AppKit from its bottom.
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            return NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    /// Right of System Settings when there is room, else left of it, else its lower right corner;
    /// without it, the lower right of the screen.
    static func origin(for size: NSSize, beside settings: NSRect?) -> NSPoint {
        let gap: CGFloat = 12
        let screen = settings.flatMap { frame in NSScreen.screens.first { $0.frame.intersects(frame) } } ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        guard let settings else { return NSPoint(x: area.maxX - size.width - 24, y: area.minY + 24) }
        let y = min(max(settings.maxY - size.height - 52, area.minY + gap), area.maxY - size.height - gap)
        if settings.maxX + gap + size.width <= area.maxX { return NSPoint(x: settings.maxX + gap, y: y) }
        if settings.minX - gap - size.width >= area.minX { return NSPoint(x: settings.minX - gap - size.width, y: y) }
        return NSPoint(x: settings.maxX - size.width - gap, y: max(settings.minY + gap, area.minY + gap))
    }
}

struct DragGuideView: View {
    let apps: [String]
    let list: String
    let tokens: ThemeTokens
    /// One moment of the drawing instead of the loop, for previews.
    var phase: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(list)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tokens.inkColor)
                Text(apps.count == 1 ? t("Drag the icon into the list, then switch it on.")
                                     : t("Drag the icons into the list, then switch them on."))
                    .font(.system(size: 12))
                    .foregroundStyle(tokens.mutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DragDemo(path: apps[0], tokens: tokens, phase: phase)
            HStack(spacing: 8) {
                ForEach(apps, id: \.self) { AppTile(path: $0, tokens: tokens) }
            }
            Text(t("Back in Groundwork, it checks again. Esc closes this."))
                .font(.system(size: 11))
                .foregroundStyle(tokens.mutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(tokens.panelColor))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tokens.lineColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// An app's icon and name, dragged as the app itself: what a list of System Settings takes.
struct AppTile: View {
    let path: String
    let tokens: ThemeTokens

    static func name(_ path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    var body: some View {
        let name = Self.name(path)
        HStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .frame(width: 32, height: 32)
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tokens.inkColor)
        }
        .padding(.vertical, 4)
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(tokens.mutedColor.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(object: URL(fileURLWithPath: path) as NSURL) }
        .onHover { inside in if inside { NSCursor.openHand.push() } else { NSCursor.pop() } }
        .help(t("Drag \(name) into the list in System Settings."))
        .accessibilityLabel(name)
    }
}

/// A drawing of the list in System Settings: the icon leaves its tile under the list, goes in,
/// lands as a new row, and its switch turns on. Four seconds, again and again; with Reduce Motion,
/// the last frame and an arrow.
struct DragDemo: View {
    let path: String
    let tokens: ThemeTokens
    var phase: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let period = 4.0
    static let size = CGSize(width: 268, height: 150)
    static let source = CGPoint(x: 40, y: 132)
    static let drop = CGPoint(x: 27, y: 81)
    static let toggle = CGPoint(x: 237, y: 81)

    var body: some View {
        Group {
            if let phase {
                frame(at: phase)
            } else if reduceMotion {
                frame(at: 0.9, arrow: true)
            } else {
                TimelineView(.animation) { context in
                    frame(at: context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period)
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement()
        .accessibilityLabel(t("The icon is dragged into the list and switched on."))
    }

    /// One moment of the loop, `phase` from 0 to 1.
    private func frame(at phase: Double, arrow: Bool = false) -> some View {
        let moving = Self.ease(Self.span(phase, 0.12, 0.50))
        let landed = phase >= 0.58
        let over = phase >= 0.46 && phase < 0.58
        let toToggle = Self.ease(Self.span(phase, 0.60, 0.72))
        let on = phase >= 0.76
        let fade = 1 - Self.span(phase, 0.94, 1.0)
        let icon = NSWorkspace.shared.icon(forFile: path)
        let carried = CGPoint(x: Self.source.x + (Self.drop.x - Self.source.x) * moving, y: Self.source.y + (Self.drop.y - Self.source.y) * moving)
        let pointer = landed ? CGPoint(x: Self.drop.x + (Self.toggle.x - Self.drop.x) * toToggle, y: Self.drop.y) : carried
        return ZStack(alignment: .topLeading) {
            // The list.
            VStack(spacing: 0) {
                placeholderRow(on: true, width: 92)
                Divider().overlay(tokens.lineColor)
                placeholderRow(on: false, width: 64)
                Divider().overlay(tokens.lineColor)
                HStack(spacing: 8) {
                    Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                    Text(AppTile.name(path)).font(.system(size: 11, weight: .medium)).foregroundStyle(tokens.inkColor)
                    Spacer()
                    switchDrawing(on: on)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .opacity(landed || arrow ? fade : 0)
                Divider().overlay(tokens.lineColor)
                HStack(spacing: 10) {
                    Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                    Image(systemName: "minus").font(.system(size: 10, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(tokens.mutedColor)
                .padding(.horizontal, 10)
                .frame(height: 20)
            }
            .frame(width: Self.size.width - 16)
            .background(RoundedRectangle(cornerRadius: 8).fill(tokens.elevatedColor))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(over ? tokens.accentColor : tokens.lineColor, lineWidth: over ? 2 : 1))
            .padding(.horizontal, 8)
            .padding(.top, 4)

            // The tile the icon leaves, drawn like the real ones under the drawing; dimmed while
            // the icon is carried.
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(tokens.mutedColor.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(width: 34, height: 34)
                .position(Self.source)
            Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                .opacity(phase > 0.12 && !arrow ? 0.3 : 1)
                .position(Self.source)

            if arrow {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tokens.accentColor)
                    .position(x: Self.source.x + 28, y: (Self.source.y + Self.drop.y) / 2 + 12)
            } else {
                if phase > 0.12 && !landed {
                    Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                        .opacity(0.85)
                        .position(carried)
                }
                Image(systemName: phase >= 0.12 && !landed ? "hand.raised.fill" : "cursorarrow")
                    .font(.system(size: 15))
                    .foregroundStyle(tokens.inkColor)
                    .shadow(color: .black.opacity(0.25), radius: 1)
                    // The hand holds the icon by its corner; the arrow's tip is on what it points at.
                    .position(x: pointer.x + (landed ? 5 : 12), y: pointer.y + (landed ? 7 : 12))
                    .scaleEffect(phase >= 0.73 && phase < 0.77 ? 0.85 : 1, anchor: .center)
                    .opacity(fade)
            }
        }
    }

    private func placeholderRow(on: Bool, width: CGFloat) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 4).fill(tokens.mutedColor.opacity(0.35)).frame(width: 18, height: 18)
            RoundedRectangle(cornerRadius: 3).fill(tokens.mutedColor.opacity(0.25)).frame(width: width, height: 7)
            Spacer()
            switchDrawing(on: on)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
    }

    private func switchDrawing(on: Bool) -> some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? tokens.accentColor : tokens.mutedColor.opacity(0.3))
            Circle().fill(Color.white).padding(2).shadow(color: .black.opacity(0.2), radius: 0.5)
        }
        .frame(width: 26, height: 15)
    }

    /// Where `phase` is between `start` and `end`, from 0 to 1.
    static func span(_ phase: Double, _ start: Double, _ end: Double) -> Double {
        min(max((phase - start) / (end - start), 0), 1)
    }

    static func ease(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
}
