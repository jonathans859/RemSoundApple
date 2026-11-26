@testable import RemSoundKit
import XCTest

final class SendStatusTests: XCTestCase {
    private func inputs(send: Bool = true, password: Bool = true, interrupted: Bool = false,
                        targets: Int = 1) -> SendStatus.Inputs {
        SendStatus.Inputs(sendEnabled: send, hasPassword: password,
                          captureInterrupted: interrupted, targetCount: targets, codecName: "Opus")
    }

    func testSilentWhileSendIsOff() {
        XCTAssertEqual(SendStatus.text(inputs(send: false, interrupted: true)), "")
    }

    func testAPasswordComesFirst() {
        XCTAssertEqual(SendStatus.text(inputs(password: false, interrupted: true, targets: 0)),
                       "Set a password to send.")
    }

    /// Review finding 2: never "Sending" while capture is down.
    func testAnInterruptedMicrophoneIsNeverReportedAsSending() {
        XCTAssertEqual(SendStatus.text(inputs(interrupted: true, targets: 3)), "Microphone interrupted.")
    }

    func testNoTargets() {
        XCTAssertEqual(SendStatus.text(inputs(targets: 0)), "No peers connected.")
    }

    func testSendingCountsPeers() {
        XCTAssertEqual(SendStatus.text(inputs(targets: 1)), "Sending to 1 peer (Opus)")
        XCTAssertEqual(SendStatus.text(inputs(targets: 2)), "Sending to 2 peers (Opus)")
    }
}
