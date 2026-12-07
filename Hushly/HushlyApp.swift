import SwiftUI

@main
struct HushlyApp: App {
    @StateObject private var privacy: PrivacyController
    @StateObject private var hotkey: HotkeyManager

    init() {
        // Register the global shortcut at launch, not when the menu is first opened,
        // so it works right after login or relaunch.
        let privacy = PrivacyController()
        let hotkey = HotkeyManager()
        hotkey.onToggle = { [weak privacy] in
            Task { @MainActor in privacy?.toggleMeetingMode() }
        }
        hotkey.register()
        _privacy = StateObject(wrappedValue: privacy)
        _hotkey = StateObject(wrappedValue: hotkey)
    }

    var body: some Scene {
        MenuBarExtra {
            AppSelectionView()
                .environmentObject(privacy)
        } label: {
            Image(systemName: privacy.isCloaked ? "eye.slash.fill" : "eye")
                .accessibilityLabel(privacy.isCloaked ? "Hushly: meeting mode" : "Hushly")
        }
        .menuBarExtraStyle(.window)
    }
}
