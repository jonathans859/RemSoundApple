import Darwin
@testable import RemSoundKit
import XCTest

/// The receive thread used to end on ANY non-positive `recvmsg` result. A zero-length
/// datagram is legal UDP and reads as 0, so one empty packet from anyone on the network left
/// the app deaf for the rest of the run — audio, heartbeats and server traffic all gone, with
/// nothing logged. These pin that it now ends only when its socket is retired.
final class UDPReceiveLoopTests: XCTestCase {
    func testAnEmptyDatagramDoesNotStopTheReceiveThread() throws {
        let arrived = expectation(description: "the packet after the empty one arrives")
        let receiver = UDPSocket(onPacket: { _, length, _, _ in
            if length == 3 { arrived.fulfill() }
        })
        try receiver.start(port: 0)
        defer { receiver.stop() }
        let sender = UDPSocket(onPacket: { _, _, _, _ in })
        try sender.start(port: 0)
        defer { sender.stop() }
        let to = UDPEndpoint(host: "127.0.0.1", port: receiver.boundPort)!

        XCTAssertTrue(sender.send([UInt8](), to: to), "premise: an empty datagram can be sent")
        Thread.sleep(forTimeInterval: 0.1)   // let the empty one be read first
        XCTAssertTrue(sender.send([1, 2, 3], to: to))
        wait(for: [arrived], timeout: 2)
    }

    func testARestartedSocketReceivesAgain() throws {
        let arrived = expectation(description: "a packet reaches the restarted socket")
        let receiver = UDPSocket(onPacket: { _, length, _, _ in
            if length == 1 { arrived.fulfill() }
        })
        try receiver.start(port: 0)
        receiver.stop()
        Thread.sleep(forTimeInterval: 0.1)   // let the retired thread see it is retired
        try receiver.start(port: 0)
        defer { receiver.stop() }
        let sender = UDPSocket(onPacket: { _, _, _, _ in })
        try sender.start(port: 0)
        defer { sender.stop() }
        XCTAssertTrue(sender.send([7], to: UDPEndpoint(host: "127.0.0.1", port: receiver.boundPort)!))
        wait(for: [arrived], timeout: 2)
    }

    func testPolicyDeliversDataAndSkipsEmptyDatagrams() {
        var count = 5
        XCTAssertEqual(UDPReceivePolicy.step(received: 40, error: 0, consecutiveErrors: &count), .deliver)
        XCTAssertEqual(count, 0, "a good read clears the error run")
        count = 5
        XCTAssertEqual(UDPReceivePolicy.step(received: 0, error: 0, consecutiveErrors: &count), .skip)
        XCTAssertEqual(count, 0)
    }

    /// Upstream issue #36: an ICMP reply to something we sent belongs to one datagram, not to
    /// the socket, and must never count towards a back-off.
    func testPerDatagramErrorsAreSkippedWithoutCounting() {
        for error in [EINTR, EAGAIN, ECONNREFUSED, ECONNRESET, EHOSTUNREACH, EHOSTDOWN, ENETUNREACH, EMSGSIZE] {
            var count = 0
            for _ in 0..<50 {
                XCTAssertEqual(UDPReceivePolicy.step(received: -1, error: error, consecutiveErrors: &count), .skip,
                               "errno \(error) must be skipped")
            }
            XCTAssertEqual(count, 0, "errno \(error) must not count towards a back-off")
        }
    }

    func testOtherErrorsBackOffOnALadderAndReportOnPowersOfTwo() {
        var count = 0
        XCTAssertEqual(UDPReceivePolicy.step(received: -1, error: ENOBUFS, consecutiveErrors: &count), .skip,
                       "the first one-off error is free")
        XCTAssertEqual(UDPReceivePolicy.step(received: -1, error: ENOBUFS, consecutiveErrors: &count),
                       .backOff(milliseconds: 2, report: true))
        XCTAssertEqual(UDPReceivePolicy.step(received: -1, error: ENOBUFS, consecutiveErrors: &count),
                       .backOff(milliseconds: 4, report: false))
        XCTAssertEqual(UDPReceivePolicy.step(received: -1, error: ENOBUFS, consecutiveErrors: &count),
                       .backOff(milliseconds: 8, report: true))
        for _ in 0..<100 { _ = UDPReceivePolicy.step(received: -1, error: EBADF, consecutiveErrors: &count) }
        guard case .backOff(let ms, _) = UDPReceivePolicy.step(received: -1, error: EBADF, consecutiveErrors: &count) else {
            return XCTFail("a long run of errors still backs off")
        }
        XCTAssertEqual(ms, UDPReceivePolicy.maxBackOffMilliseconds, "the sleep is capped")
    }
}
