import AppKit
import Carbon

/// Stops Hushly quitting while apps are hidden unless the owner authenticates,
/// so protected apps are never left hidden with nothing guarding them.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var privacy: PrivacyController?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let privacy, privacy.isCloaked else { return .terminateNow }
        // Never block logout, restart or shutdown. Meeting mode is saved and resumes next launch.
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil { return .terminateNow }
        // Cancel now and quit again once restored; isCloaked is false by then.
        privacy.restoreWithAuthentication(reason: "Restore your protected applications and quit Hushly") {
            sender.terminate(nil)
        }
        return .terminateCancel
    }
}
