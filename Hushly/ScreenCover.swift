import AppKit
import SwiftUI

/// A window that is on screen now. Position and owner need no Screen Recording permission.
struct VisibleWindow {
    let owner: pid_t
    let frame: CGRect

    static func current() -> [VisibleWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let owner = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return VisibleWindow(owner: owner, frame: frame)
        }
    }
}

/// Works out which displays still show a protected app that macOS would not hide.
enum CoverPlan {
    /// The strip beside the camera housing, which full-screen windows may leave empty.
    private static let notchAllowance: CGFloat = 50

    /// - Parameter resisting: protected apps macOS already reports as hidden. Hiding a full-screen
    ///   app sets that flag but can leave the app on screen, so any window still visible counts.
    static func displaysToCover(windows: [VisibleWindow], displays: [CGDirectDisplayID: CGRect],
                                protected: Set<pid_t>, resisting: Set<pid_t>) -> Set<CGDirectDisplayID> {
        var result: Set<CGDirectDisplayID> = []
        for window in windows where protected.contains(window.owner) {
            for (id, display) in displays {
                let shown = window.frame.intersection(display)
                guard !shown.isNull, shown.width > 1, shown.height > 1 else { continue }
                let fullScreen = window.frame.width >= display.width
                    && window.frame.height >= display.height - notchAllowance
                if fullScreen || resisting.contains(window.owner) { result.insert(id) }
            }
        }
        return result
    }
}

/// Keeps the cover up through space-switching animations, when a full-screen app can drop off
/// the window list for a moment and then reappear.
struct CoverHold {
    static let duration: TimeInterval = 1

    /// Displays where each app was last seen full screen.
    private var known: [pid_t: Set<CGDirectDisplayID>] = [:]
    private var until: [CGDirectDisplayID: Date] = [:]

    mutating func seen(_ app: pid_t, on displays: Set<CGDirectDisplayID>, now: Date) {
        guard !displays.isEmpty else { return }
        known[app] = displays
        for display in displays { until[display] = now + Self.duration }
    }

    /// The app is coming forward, so cover where it was before it arrives.
    mutating func expect(_ app: pid_t, now: Date) { seen(app, on: known[app] ?? [], now: now) }

    /// The app may leave full screen while the owner is using it.
    mutating func forget(_ app: pid_t) {
        for display in known[app] ?? [] { until[display] = nil }
        known[app] = nil
    }

    func displays(now: Date) -> Set<CGDirectDisplayID> { Set(until.filter { $0.value > now }.keys) }
}

/// Opaque panels over whole displays. They sit above full-screen toolbars but below
/// the Touch ID prompt and Hushly's own menu.
@MainActor
final class ScreenCover {
    private static let level = NSWindow.Level(rawValue: 30)
    private var panels: [CGDirectDisplayID: NSPanel] = [:]

    var isShowing: Bool { !panels.isEmpty }

    static func displays() -> [CGDirectDisplayID: CGRect] {
        Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap(displayID).map { ($0, CGDisplayBounds($0)) })
    }

    func update(_ displays: Set<CGDirectDisplayID>) {
        for (id, panel) in panels where !displays.contains(id) {
            panel.orderOut(nil)
            panels[id] = nil
        }
        for screen in NSScreen.screens {
            guard let id = Self.displayID(screen), displays.contains(id), panels[id] == nil else { continue }
            let panel = Self.makePanel(on: screen)
            panel.orderFrontRegardless()
            panels[id] = panel
        }
    }

    private static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private static func makePanel(on screen: NSScreen) -> NSPanel {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.hasShadow = false
        panel.backgroundColor = .black
        panel.contentView = NSHostingView(rootView: CoverView())
        panel.setFrame(screen.frame, display: true)
        return panel
    }
}

private struct CoverView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "eye.slash").font(.system(size: 44, weight: .medium))
            Text("Hidden by Hushly").font(.title.weight(.semibold))
            Text("Switch to another app, or press ⌃⌥⌘H to bring your apps back.")
                .font(.title3).foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.078, green: 0.071, blue: 0.22))
        .ignoresSafeArea()
    }
}
