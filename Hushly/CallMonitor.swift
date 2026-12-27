import CoreAudio
import Foundation

/// Decides when a call has started or ended from "who is using the microphone" samples.
/// Pure logic, so it can be tested without audio hardware.
struct CallDetector {
    /// Some apps release the microphone while muted. A gap shorter than this is the same call,
    /// so apps you restored mid-call are not hidden again each time you unmute.
    static let endGrace: TimeInterval = 60

    private(set) var inCall = false
    private var lastActive: Date?

    /// Returns true only on the sample where a new call starts.
    mutating func update(micInUse: Bool, now: Date) -> Bool {
        if micInUse {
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
        // Browsers, for Google Meet and other web calls.
        "com.google.Chrome", "com.apple.Safari", "com.apple.WebKit.GPU", "org.mozilla.firefox",
        "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser",
    ]

    /// Audio often runs in a helper process, such as "com.google.Chrome.helper".
    static func owner(of processID: String) -> String? {
        bundleIDs.first { processID == $0 || processID.hasPrefix($0 + ".") }
    }

    /// A protected app is one you want out of the way, so its own calls don't count.
    static func isCall(micUsers: [String], protectedIDs: Set<String>) -> Bool {
        micUsers.contains { user in
            guard let owner = owner(of: user) else { return false }
            return !protectedIDs.contains(owner)
        }
    }
}

/// Checks which apps are using the microphone. It reads usage state only, never audio,
/// so macOS does not ask for microphone permission.
@MainActor
final class CallMonitor {
    private var timer: Timer?
    private var detector = CallDetector()
    private let isCall: ([String]) -> Bool
    private let onCallStart: () -> Void

    init(isCall: @escaping ([String]) -> Bool, onCallStart: @escaping () -> Void) {
        self.isCall = isCall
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
        if detector.update(micInUse: isCall(Self.microphoneUsers()), now: Date()) { onCallStart() }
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
