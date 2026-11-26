import Foundation

/// The one-line send status on Send & Receive ("Sending to 2 peers (Opus)"). Pure, so CI can
/// pin what a VoiceOver user hears about their microphone — the line that said "Sending"
/// while an interruption had silenced capture (review finding 2). The first part of
/// `ReceiverController` lifted out under review finding 8; more of its text builders should
/// follow the same way.
enum SendStatus {
    struct Inputs: Equatable {
        var sendEnabled: Bool
        var hasPassword: Bool
        /// Capture should be running and is not (an interruption, or a restart that failed
        /// off screen and waits for the next foreground).
        var captureInterrupted: Bool
        var targetCount: Int
        var codecName: String
    }

    static func text(_ inputs: Inputs) -> String {
        guard inputs.sendEnabled else { return "" }
        guard inputs.hasPassword else { return "Set a password to send." }
        guard !inputs.captureInterrupted else { return "Microphone interrupted." }
        guard inputs.targetCount > 0 else { return "No peers connected." }
        // Kept to one short line (user, 2026-10-09); the capture cadence and dropped
        // frames it used to carry are in Diagnostics.
        let count = inputs.targetCount
        return "Sending to \(count) peer\(count == 1 ? "" : "s") (\(inputs.codecName))"
    }
}
