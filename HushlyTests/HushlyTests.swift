import XCTest

final class CallDetectorTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    func testFiresOncePerCall() {
        var detector = CallDetector()
        XCTAssertFalse(detector.update(.none, now: start))
        XCTAssertTrue(detector.update(.callApp, now: start + 1))
        XCTAssertFalse(detector.update(.callApp, now: start + 2))
    }

    func testMutingIsNotANewCall() {
        var detector = CallDetector()
        _ = detector.update(.callApp, now: start)
        XCTAssertFalse(detector.update(.none, now: start + 30))
        XCTAssertFalse(detector.update(.callApp, now: start + 50))
    }

    func testNextCallFiresAfterTheFirstEnds() {
        var detector = CallDetector()
        _ = detector.update(.callApp, now: start)
        _ = detector.update(.none, now: start + CallDetector.endGrace)
        XCTAssertTrue(detector.update(.callApp, now: start + CallDetector.endGrace + 1))
    }

    func testShortBrowserUseIsNotACall() {
        var detector = CallDetector()
        XCTAssertFalse(detector.update(.browser, now: start))
        XCTAssertFalse(detector.update(.browser, now: start + 4))
        XCTAssertFalse(detector.update(.none, now: start + 5))
        // A second voice search starts its own wait.
        XCTAssertFalse(detector.update(.browser, now: start + 20))
    }

    func testLastingBrowserUseIsACall() {
        var detector = CallDetector()
        XCTAssertFalse(detector.update(.browser, now: start))
        XCTAssertTrue(detector.update(.browser, now: start + CallDetector.browserDelay))
        XCTAssertFalse(detector.update(.browser, now: start + 30))
    }
}

final class CoverPlanTests: XCTestCase {
    private let displays: [CGDirectDisplayID: CGRect] = [
        1: CGRect(x: 0, y: 0, width: 1728, height: 1117), 2: CGRect(x: 1728, y: 0, width: 1920, height: 1080),
    ]

    private func plan(_ frame: CGRect, owner: pid_t = 7, resisting: Set<pid_t> = []) -> Set<CGDirectDisplayID> {
        CoverPlan.displaysToCover(windows: [VisibleWindow(owner: owner, frame: frame)], displays: displays,
                                  protected: [7], resisting: resisting)
    }

    func testCoversOnlyTheDisplayWithTheFullScreenApp() {
        XCTAssertEqual(plan(CGRect(x: 0, y: 0, width: 1728, height: 1117)), [1])
        XCTAssertEqual(plan(CGRect(x: 0, y: 33, width: 1728, height: 1084)), [1])
        XCTAssertEqual(plan(CGRect(x: 1728, y: 0, width: 1920, height: 1080)), [2])
    }

    func testIgnoresOrdinaryWindowsAndUnprotectedApps() {
        XCTAssertEqual(plan(CGRect(x: 100, y: 100, width: 600, height: 400)), [])
        XCTAssertEqual(plan(CGRect(x: 0, y: 0, width: 1728, height: 1117), owner: 8), [])
    }

    func testCoversSplitViewWhenHidingDidNotWork() {
        XCTAssertEqual(plan(CGRect(x: 0, y: 0, width: 860, height: 1117), resisting: [7]), [1])
    }
}

final class CoverHoldTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    func testHoldsThroughShortGapsThenLifts() {
        var hold = CoverHold()
        hold.seen(7, on: [1], now: start)
        hold.seen(7, on: [], now: start + 0.5)
        XCTAssertEqual(hold.displays(now: start + 0.9), [1])
        XCTAssertEqual(hold.displays(now: start + CoverHold.duration), [])
    }

    func testCoversAKnownFullScreenAppBeforeItAppears() {
        var hold = CoverHold()
        hold.expect(7, now: start)
        XCTAssertEqual(hold.displays(now: start), [])
        hold.seen(7, on: [1], now: start)
        hold.expect(7, now: start + 60)
        XCTAssertEqual(hold.displays(now: start + 60), [1])
        hold.forget(7)
        XCTAssertEqual(hold.displays(now: start + 60), [])
    }
}

final class CallAppsTests: XCTestCase {
    func testRecognisesCallAppsAndTheirHelpers() {
        XCTAssertEqual(CallApps.use(micUsers: ["us.zoom.xos"], protectedIDs: []), .callApp)
        XCTAssertEqual(CallApps.use(micUsers: ["com.google.Chrome.helper"], protectedIDs: []), .browser)
        XCTAssertEqual(CallApps.use(micUsers: ["com.microsoft.teams2.modulehost"], protectedIDs: []), .callApp)
    }

    func testIgnoresOtherMicrophoneUse() {
        XCTAssertEqual(CallApps.use(micUsers: [], protectedIDs: []), .none)
        XCTAssertEqual(CallApps.use(micUsers: ["com.apple.VoiceMemos", "com.apple.SafariOther"], protectedIDs: []), .none)
    }

    func testIgnoresCallsInProtectedApps() {
        XCTAssertEqual(CallApps.use(micUsers: ["com.hnc.Discord.helper"], protectedIDs: ["com.hnc.Discord"]), .none)
    }
}

@MainActor
final class PrivacyControllerTests: XCTestCase {
    private let suite = "com.hushly.tests.defaults"
    private var defaults: UserDefaults!
    private var allowAuth = true
    private var micUsers: [String] = []

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        // Not a real app, so tests never hide anything on this Mac.
        defaults.set(["com.hushly.tests.fake"], forKey: PrivacyController.defaultsKey)
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func makeController() -> PrivacyController {
        PrivacyController(defaults: defaults, authenticate: { _, completion in
            MainActor.assumeIsolated { completion(self.allowAuth) }
        }, microphoneUsers: { self.micUsers })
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

    func testZoomCallHidesAppsWithoutAnySetup() {
        micUsers = ["us.zoom.xos"]
        XCTAssertTrue(makeController().isCloaked)
    }

    func testZoomCallDoesNothingWhenSwitchedOff() {
        defaults.set(false, forKey: PrivacyController.hidesOnCallsKey)
        micUsers = ["us.zoom.xos"]
        XCTAssertFalse(makeController().isCloaked)
    }

    func testCallHidingIsOnByDefault() { XCTAssertTrue(makeController().hidesOnCalls) }

    func testTurningCallHidingOffIsRemembered() {
        makeController().hidesOnCalls = false
        XCTAssertFalse(makeController().hidesOnCalls)
    }
}
