import AppKit
import LocalAuthentication
import UniformTypeIdentifiers

struct ProtectedApp: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    let isRunning: Bool
}

@MainActor
final class PrivacyController: ObservableObject {
    @Published private(set) var isCloaked = false
    @Published private(set) var status = "Choose apps to protect."
    @Published var protectedIDs: Set<String> {
        didSet { defaults.set(Array(protectedIDs), forKey: Self.defaultsKey); rebuildCatalog() }
    }
    @Published var hidesOnCalls: Bool {
        didSet {
            defaults.set(hidesOnCalls, forKey: Self.hidesOnCallsKey)
            updateCallMonitor()
        }
    }
    @Published private(set) var runningApps: [NSRunningApplication] = []
    @Published private(set) var appCatalog: [ProtectedApp] = []
    @Published private(set) var temporarilyVisibleIDs: Set<String> = []

    typealias Authenticator = (_ reason: String, _ completion: @escaping @MainActor (Bool) -> Void) -> Void

    static let defaultsKey = "protectedBundleIdentifiers"
    static let meetingModeKey = "meetingModeActive"
    static let hidesOnCallsKey = "hidesOnCalls"
    private let defaults: UserDefaults
    private let authenticate: Authenticator
    private let microphoneUsers: () -> [String]
    private var callMonitor: CallMonitor?
    private var enforcementTimer: Timer?
    private let cover = ScreenCover()
    /// Where to send the owner when a protected app is full screen.
    private var lastUnprotectedApp: NSRunningApplication?
    private var leftFullScreen = false
    private var coverHold = CoverHold()
    private var coverTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var restoring = false

    init(defaults: UserDefaults = .standard,
         authenticate: @escaping Authenticator = PrivacyController.authenticateOwner,
         microphoneUsers: @escaping () -> [String] = CallMonitor.microphoneUsers) {
        self.defaults = defaults
        self.authenticate = authenticate
        self.microphoneUsers = microphoneUsers
        protectedIDs = Set(defaults.stringArray(forKey: Self.defaultsKey) ?? [])
        // On unless switched off: it only ever hides apps the owner chose to protect.
        hidesOnCalls = defaults.object(forKey: Self.hidesOnCallsKey) as? Bool ?? true
        refreshRunningApps()
        let center = NSWorkspace.shared.notificationCenter

        // Launch/quit changes the app list; a launched protected app is hidden at once.
        for event in [NSWorkspace.didLaunchApplicationNotification,
                      NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.refreshRunningApps()
                    if let app = Self.application(from: note) { self.hideImmediatelyIfProtected(app) }
                }
            })
        }

        // Cmd-Tab, Dock clicks and app-initiated unhides surface a protected app.
        // React to the event itself instead of waiting for the next timer tick,
        // which is what caused the visible flicker when switching apps.
        for event in [NSWorkspace.didActivateApplicationNotification,
                      NSWorkspace.didUnhideApplicationNotification] {
            observers.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let app = Self.application(from: note) else { return }
                    self.rememberIfUnprotected(app)
                    self.hideImmediatelyIfProtected(app)
                }
            })
        }

        // Swiping to a full-screen app's space may not activate it.
        observers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enforceHiddenIfNeeded() }
        })

        // Hushly crashed, was killed or the Mac restarted mid-meeting: pick up where it left off.
        if defaults.bool(forKey: Self.meetingModeKey) {
            cloak()
            if isCloaked { status = "Meeting mode resumed after Hushly restarted." }
        }
        updateCallMonitor()
    }

    private func updateCallMonitor() {
        guard hidesOnCalls else {
            callMonitor?.stop()
            callMonitor = nil
            return
        }
        guard callMonitor == nil else { return }
        let monitor = CallMonitor(microphoneUsers: microphoneUsers, classify: { [weak self] users in
            CallApps.use(micUsers: users, protectedIDs: self?.protectedIDs ?? [])
        }, onCallStart: { [weak self] in self?.callStarted() })
        callMonitor = monitor
        monitor.start()
    }

    func callStarted() {
        guard !isCloaked, !protectedIDs.isEmpty else { return }
        cloak()
        status = "Call started, so your protected apps were hidden."
    }

    private nonisolated static func application(from note: Notification) -> NSRunningApplication? {
        note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    }

    private func shouldHide(_ app: NSRunningApplication) -> Bool {
        guard isCloaked, let id = app.bundleIdentifier else { return false }
        return protectedIDs.contains(id) && !temporarilyVisibleIDs.contains(id)
    }

    private func hideImmediatelyIfProtected(_ app: NSRunningApplication) {
        guard shouldHide(app) else { return }
        // A known full-screen app is about to slide in: cover first, then deal with it.
        coverHold.expect(app.processIdentifier, now: Date())
        cover.update(coverHold.displays(now: Date()))
        // Hiding the frontmost app also hands focus back to the next app in line.
        enforceHiddenIfNeeded()
    }

    private func rememberIfUnprotected(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              app.activationPolicy == .regular, !protectedIDs.contains(id) else { return }
        lastUnprotectedApp = app
    }

    func refreshRunningApps() {
        runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier != Bundle.main.bundleIdentifier &&
            $0.activationPolicy == .regular && $0.bundleIdentifier != nil
        }
        rebuildCatalog()
    }

    private func rebuildCatalog() {
        // Keep saved bundle identifiers in the list even if their apps are not running.
        var catalog: [String: ProtectedApp] = [:]
        for app in runningApps {
            guard let id = app.bundleIdentifier else { continue }
            catalog[id] = ProtectedApp(id: id, name: app.localizedName ?? id,
                                        icon: app.icon ?? NSImage(), isRunning: true)
        }
        for id in protectedIDs where catalog[id] == nil {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
            let icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()
            catalog[id] = ProtectedApp(id: id, name: name, icon: icon, isRunning: false)
        }
        appCatalog = catalog.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func addInstalledApps() {
        let panel = NSOpenPanel()
        panel.title = "Choose applications to protect"
        panel.message = "Select one or more .app bundles."
        panel.allowedContentTypes = [UTType.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK else { return }
        var added = 0
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier else { continue }
            protectedIDs.insert(id)
            added += 1
        }
        status = added > 0 ? "Saved \(added) app(s) to your protected list." : "No valid applications selected."
        if isCloaked { enforceHiddenIfNeeded() }
    }

    func toggleProtection(_ id: String) {
        if protectedIDs.contains(id) { protectedIDs.remove(id) }
        else { protectedIDs.insert(id) }
        temporarilyVisibleIDs.remove(id)
        if isCloaked { enforceHiddenIfNeeded() }
    }

    func revealTemporarily(_ id: String) {
        guard isCloaked, protectedIDs.contains(id) else { return }
        temporarilyVisibleIDs.insert(id)
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == id {
            coverHold.forget(app.processIdentifier)
            enforceHiddenIfNeeded()
            _ = app.unhide()
            _ = app.activate()
        }
        status = "App temporarily visible. Hide it again when finished."
    }

    func hideAgain(_ id: String) {
        guard isCloaked, protectedIDs.contains(id) else { return }
        temporarilyVisibleIDs.remove(id)
        enforceHiddenIfNeeded()
        status = "App protected again."
    }

    func toggleMeetingMode() {
        if isCloaked { restoreWithAuthentication() }
        else { cloak() }
    }

    func cloak() {
        guard !protectedIDs.isEmpty else {
            defaults.set(false, forKey: Self.meetingModeKey)
            status = "Select at least one app first."
            return
        }
        temporarilyVisibleIDs.removeAll()
        isCloaked = true
        defaults.set(true, forKey: Self.meetingModeKey)
        enforceHiddenIfNeeded()
        enforcementTimer?.invalidate()
        // Backstop only: workspace notifications above handle the common cases instantly.
        enforcementTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.enforceHiddenIfNeeded() }
        }
        status = "Meeting mode on. Window hiding is not a security boundary."
    }

    private func enforceHiddenIfNeeded() {
        guard isCloaked else { return }
        let apps = NSWorkspace.shared.runningApplications.filter(shouldHide)
        let alreadyHidden = apps.filter(\.isHidden)
        for app in apps where !app.isHidden { _ = app.hide() }
        coverFullScreenApps(apps, resisting: alreadyHidden)
    }

    /// macOS reports a full-screen app as hidden but can leave it on screen, so check what is
    /// really visible, cover it, then move the owner to another app.
    private func coverFullScreenApps(_ apps: [NSRunningApplication], resisting: [NSRunningApplication]) {
        let windows = apps.isEmpty ? [] : VisibleWindow.current()
        let displays = ScreenCover.displays()
        let resisting = Set(resisting.map(\.processIdentifier))
        for app in apps {
            let pid = app.processIdentifier
            let found = CoverPlan.displaysToCover(windows: windows, displays: displays,
                                                  protected: [pid], resisting: resisting)
            coverHold.seen(pid, on: found, now: Date())
        }
        cover.update(coverHold.displays(now: Date()))
        guard cover.isShowing else {
            leftFullScreen = false
            coverTimer?.invalidate()
            coverTimer = nil
            return
        }
        if coverTimer == nil {
            // Check often while covering, so the cover lifts soon after the app is gone.
            coverTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.enforceHiddenIfNeeded() }
            }
        }
        // Once per visit, so Hushly never fights the owner over which app is in front.
        guard !leftFullScreen else { return }
        leftFullScreen = true
        let target = lastUnprotectedApp.flatMap { $0.isTerminated ? nil : $0 }
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        _ = target?.activate(options: .activateAllWindows)
    }

    func restoreWithAuthentication(reason: String = "Restore your protected applications",
                                   then onRestored: (@MainActor () -> Void)? = nil) {
        guard !restoring else { return }
        restoring = true
        authenticate(reason) { [weak self] success in
            guard let self else { return }
            self.restoring = false
            guard success else {
                self.status = "Authentication cancelled or unavailable."
                return
            }
            self.restore()
            onRestored?()
        }
    }

    nonisolated static func authenticateOwner(reason: String, completion: @escaping @MainActor (Bool) -> Void) {
        let context = LAContext()
        var error: NSError?
        if !context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error),
           error?.code == LAError.passcodeNotSet.rawValue {
            // The Mac account has no password, so there is nothing to check.
            // Refusing here would leave the apps hidden for good.
            Task { @MainActor in completion(true) }
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
            Task { @MainActor in completion(success) }
        }
    }

    private func restore() {
        enforcementTimer?.invalidate()
        enforcementTimer = nil
        isCloaked = false
        defaults.set(false, forKey: Self.meetingModeKey)
        temporarilyVisibleIDs.removeAll()
        coverTimer?.invalidate()
        coverTimer = nil
        coverHold = CoverHold()
        cover.update([])
        leftFullScreen = false
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier, protectedIDs.contains(id) { _ = app.unhide() }
        }
        status = "Personal apps restored."
    }

    deinit {
        coverTimer?.invalidate()
        enforcementTimer?.invalidate()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }
}
