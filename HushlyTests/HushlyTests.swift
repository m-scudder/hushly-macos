import XCTest

final class CallDetectorTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    func testFiresOncePerCall() {
        var detector = CallDetector()
        XCTAssertFalse(detector.update(micInUse: false, now: start))
        XCTAssertTrue(detector.update(micInUse: true, now: start + 1))
        XCTAssertFalse(detector.update(micInUse: true, now: start + 2))
    }

    func testMutingIsNotANewCall() {
        var detector = CallDetector()
        _ = detector.update(micInUse: true, now: start)
        XCTAssertFalse(detector.update(micInUse: false, now: start + 30))
        XCTAssertFalse(detector.update(micInUse: true, now: start + 50))
    }

    func testNextCallFiresAfterTheFirstEnds() {
        var detector = CallDetector()
        _ = detector.update(micInUse: true, now: start)
        _ = detector.update(micInUse: false, now: start + CallDetector.endGrace)
        XCTAssertTrue(detector.update(micInUse: true, now: start + CallDetector.endGrace + 1))
    }
}

final class CallAppsTests: XCTestCase {
    func testRecognisesCallAppsAndTheirHelpers() {
        XCTAssertTrue(CallApps.isCall(micUsers: ["us.zoom.xos"], protectedIDs: []))
        XCTAssertTrue(CallApps.isCall(micUsers: ["com.google.Chrome.helper"], protectedIDs: []))
        XCTAssertTrue(CallApps.isCall(micUsers: ["com.microsoft.teams2.modulehost"], protectedIDs: []))
    }

    func testIgnoresOtherMicrophoneUse() {
        XCTAssertFalse(CallApps.isCall(micUsers: [], protectedIDs: []))
        XCTAssertFalse(CallApps.isCall(micUsers: ["com.apple.VoiceMemos", "com.apple.SafariOther"], protectedIDs: []))
    }

    func testIgnoresCallsInProtectedApps() {
        XCTAssertFalse(CallApps.isCall(micUsers: ["com.hnc.Discord.helper"], protectedIDs: ["com.hnc.Discord"]))
    }
}

@MainActor
final class PrivacyControllerTests: XCTestCase {
    private let suite = "com.hushly.tests.defaults"
    private var defaults: UserDefaults!
    private var allowAuth = true

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        // Not a real app, so tests never hide anything on this Mac.
        defaults.set(["com.hushly.tests.fake"], forKey: PrivacyController.defaultsKey)
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func makeController() -> PrivacyController {
        PrivacyController(defaults: defaults) { _, completion in
            MainActor.assumeIsolated { completion(self.allowAuth) }
        }
    }

    func testStartsUncloaked() { XCTAssertFalse(makeController().isCloaked) }

    func testMeetingModeSurvivesARelaunch() {
        makeController().cloak()
        XCTAssertTrue(makeController().isCloaked)
    }

    func testRestoringIsRemembered() {
        let controller = makeController()
        controller.cloak()
        controller.toggleMeetingMode()
        XCTAssertFalse(controller.isCloaked)
        XCTAssertFalse(makeController().isCloaked)
    }

    func testFailedAuthenticationKeepsAppsHiddenAndDoesNotQuit() {
        allowAuth = false
        let controller = makeController()
        controller.cloak()
        controller.restoreWithAuthentication { XCTFail("must not continue to quit") }
        XCTAssertTrue(controller.isCloaked)
        XCTAssertTrue(makeController().isCloaked)
    }

    func testCallStartHidesApps() {
        let controller = makeController()
        controller.callStarted()
        XCTAssertTrue(controller.isCloaked)
    }

    func testCallStartWithNothingProtectedDoesNothing() {
        defaults.set([String](), forKey: PrivacyController.defaultsKey)
        let controller = makeController()
        controller.callStarted()
        XCTAssertFalse(controller.isCloaked)
    }

    func testCallHidingIsOffByDefault() { XCTAssertFalse(makeController().hidesOnCalls) }
}
