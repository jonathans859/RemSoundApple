#if os(iOS)
import AVFAudio
import UIKit

/// Stereo from the iPhone's own microphones. iOS delivers mono unless asked: stereo is a
/// polar pattern on one of the built-in microphone's data sources (normally front and back;
/// the bottom one has none), and it only exists in the session's default mode, which is the
/// one `AudioOutput` uses.
///
/// Main thread only. Everything here is a request iOS may refuse, and a refusal means mono —
/// never no microphone.
enum StereoMicrophone {
    static func isSupported(by source: AVAudioSessionDataSourceDescription) -> Bool {
        source.supportedPolarPatterns?.contains(.stereo) ?? false
    }

    /// Ask for stereo from `source` and give it time to arrive. Returns whether iOS took the
    /// request — not whether it has arrived: if it comes later still, the engine's
    /// configuration change rebuilds capture around it.
    static func select(_ source: AVAudioSessionDataSourceDescription,
                       on port: AVAudioSessionPortDescription) -> Bool {
        let session = AVAudioSession.sharedInstance()
        // Order from Apple's sample: pattern on the source, source on the port, orientation.
        // Unchanged values are left alone so that a rebuild cannot cause the next one.
        if source.preferredPolarPattern != .stereo {
            guard (try? source.setPreferredPolarPattern(.stereo)) != nil else { return false }
        }
        if port.preferredDataSource?.dataSourceID != source.dataSourceID {
            try? port.setPreferredDataSource(source)
        }
        let orientation = currentOrientation()
        if session.preferredInputOrientation != orientation {
            try? session.setPreferredInputOrientation(orientation)
        }
        // The pattern arrives a moment later. Asking for two channels before iOS offers them
        // pins the input to mono, and an engine built before then is built for mono.
        guard wait(until: { session.maximumInputNumberOfChannels >= 2 }) else { return true }
        if session.preferredInputNumberOfChannels != 2 {
            try? session.setPreferredInputNumberOfChannels(2)
        }
        _ = wait(until: { session.inputNumberOfChannels >= 2 })
        return true
    }

    /// Back to mono. A stereo pattern outlives the recording that asked for it, and one left
    /// behind makes the input claim two channels while one arrives, which fails the engine.
    static func deselect() {
        let session = AVAudioSession.sharedInstance()
        for port in session.availableInputs ?? [] where port.portType == .builtInMic {
            for source in port.dataSources ?? [] where source.preferredPolarPattern == .stereo {
                try? source.setPreferredPolarPattern(nil)
            }
        }
        if session.preferredInputNumberOfChannels == 2 {
            try? session.setPreferredInputNumberOfChannels(1)
        }
    }

    /// For every other input: take back the one channel `deselect` asked for, or a stereo USB
    /// interface chosen afterwards would be held to mono.
    static func allowTwoChannels() {
        let session = AVAudioSession.sharedInstance()
        if session.preferredInputNumberOfChannels == 1, session.maximumInputNumberOfChannels >= 2 {
            try? session.setPreferredInputNumberOfChannels(2)
        }
    }

    /// Up to half a second, and normally none once stereo is on. It blocks the main thread,
    /// which only happens while a microphone is being opened; audio runs on its own threads.
    private static func wait(until condition: () -> Bool) -> Bool {
        for _ in 0..<25 {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return condition()
    }

    /// Which way up the phone is, so that left is left. Taken when the microphone opens.
    /// Both enums name landscape by the side the connector is on, so the cases map one to one.
    private static func currentOrientation() -> AVAudioSession.StereoOrientation {
        guard Thread.isMainThread else { return .portrait }
        return MainActor.assumeIsolated {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            switch scene?.effectiveGeometry.interfaceOrientation {
            case .landscapeLeft: return .landscapeLeft
            case .landscapeRight: return .landscapeRight
            case .portraitUpsideDown: return .portraitUpsideDown
            default: return .portrait
            }
        }
    }
}
#endif
