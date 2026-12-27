import CoreAudio
import Foundation

/// What the microphone is being used for.
enum MicUse {
    case none
    /// A browser, which could be a web call or just a voice search.
    case browser
    case callApp
}

/// Decides when a call has started or ended from "who is using the microphone" samples.
/// Pure logic, so it can be tested without audio hardware.
struct CallDetector {
    /// Some apps release the microphone while muted. A gap shorter than this is the same call,
    /// so apps you restored mid-call are not hidden again each time you unmute.
    static let endGrace: TimeInterval = 60

    /// Browser use must last this long to count, so a quick voice search doesn't hide apps.
    static let browserDelay: TimeInterval = 5

    private(set) var inCall = false
    private var browserSince: Date?
    private var lastActive: Date?

    /// Returns true only on the sample where a new call starts.
    mutating func update(_ use: MicUse, now: Date) -> Bool {
        if use == .browser { browserSince = browserSince ?? now } else { browserSince = nil }
        let browserCounts = browserSince.map { inCall || now.timeIntervalSince($0) >= Self.browserDelay } ?? false
        if use == .callApp || browserCounts {
            lastActive = now
            defer { inCall = true }
            return !inCall
        }
        if let lastActive, now.timeIntervalSince(lastActive) >= Self.endGrace { inCall = false }
        return false
    }
}

/// Apps whose microphone use means "a call". Dictation, Voice Memos and similar are left out.
enum CallApps {
    private static let bundleIDs = [
        "us.zoom.xos", "com.tinyspeck.slackmacgap", "com.microsoft.teams", "com.microsoft.teams2",
        "com.cisco.webexmeetingsapp", "Cisco-Systems.Spark", "com.hnc.Discord", "com.apple.FaceTime",
    ]
    /// For Google Meet and other web calls.
    private static let browserIDs = [
        "com.google.Chrome", "com.apple.Safari", "com.apple.WebKit.GPU", "org.mozilla.firefox",
        "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser",
    ]

    /// Audio often runs in a helper process, such as "com.google.Chrome.helper".
    static func owner(of processID: String) -> String? {
        (bundleIDs + browserIDs).first { processID == $0 || processID.hasPrefix($0 + ".") }
    }

    /// A protected app is one you want out of the way, so its own calls don't count.
    static func use(micUsers: [String], protectedIDs: Set<String>) -> MicUse {
        let owners = micUsers.compactMap(owner).filter { !protectedIDs.contains($0) }
        if owners.contains(where: bundleIDs.contains) { return .callApp }
        return owners.isEmpty ? .none : .browser
    }
}

/// Checks which apps are using the microphone. It reads usage state only, never audio,
/// so macOS does not ask for microphone permission.
@MainActor
final class CallMonitor {
    private var timer: Timer?
    private var detector = CallDetector()
    private let microphoneUsers: () -> [String]
    private let classify: ([String]) -> MicUse
    private let onCallStart: () -> Void

    init(microphoneUsers: @escaping () -> [String], classify: @escaping ([String]) -> MicUse,
         onCallStart: @escaping () -> Void) {
        self.microphoneUsers = microphoneUsers
        self.classify = classify
        self.onCallStart = onCallStart
    }

    func start() {
        guard timer == nil else { return }
        detector = CallDetector()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        sample()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        if detector.update(classify(microphoneUsers()), now: Date()) { onCallStart() }
    }

    /// Bundle identifiers of processes currently capturing audio input.
    nonisolated static func microphoneUsers() -> [String] {
        var address = property(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return [] }
        return processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size)
            .filter(isCapturing).compactMap(bundleID)
    }

    private nonisolated static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private nonisolated static func isCapturing(_ process: AudioObjectID) -> Bool {
        var address = property(kAudioProcessPropertyIsRunningInput)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    private nonisolated static func bundleID(_ process: AudioObjectID) -> String? {
        var address = property(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
