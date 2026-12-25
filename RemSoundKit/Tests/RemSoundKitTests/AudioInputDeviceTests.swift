@testable import RemSoundKit
import XCTest

/// The headset microphone is one fixed choice now; ids saved by older builds must land on it,
/// and nothing else may — a wrong match would put the headset into call mode uninvited.
final class AudioInputDeviceTests: XCTestCase {
    func testAHeadsetSavedAsAPortBecomesTheFixedEntry() {
        XCTAssertEqual(AudioInputDevice.currentId(for: "port|AA:BB:CC:0D:EE:1F-tsco"), "bluetooth")
        XCTAssertEqual(AudioInputDevice.currentId(for: "port|aa:bb:cc:0d:ee:1f"), "bluetooth")
        XCTAssertEqual(AudioInputDevice.currentId(for: "bluetooth"), "bluetooth")
    }

    func testEveryOtherInputIsLeftAlone() {
        XCTAssertNil(AudioInputDevice.currentId(for: nil))
        for id in ["ds|Built-In Microphone|1", "port|Built-In Microphone", "port|Wired Microphone",
                   "port|AppleUSBAudioEngine:Vendor:Mic:1234:1", "dev|AA-BB-CC-0D-EE-1F:input"] {
            XCTAssertEqual(AudioInputDevice.currentId(for: id), id)
        }
    }

    func testSettingsAndProfilesReadAnOldHeadsetAsTheFixedEntry() throws {
        let suite = "AudioInputDeviceTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("port|AA:BB:CC:0D:EE:1F-tsco", forKey: "selectedMicrophoneId")
        XCTAssertEqual(ReceiverSettings(defaults: defaults).selectedMicrophoneId, "bluetooth")

        let json = """
        {"id":"8B7E0A2C-5F41-4E2B-9C3D-0A1B2C3D4E5F","name":"Home",
         "selectedMicrophoneId":"port|AA:BB:CC:0D:EE:1F-tsco"}
        """
        let profile = try JSONDecoder().decode(ReceiverProfile.self, from: Data(json.utf8))
        XCTAssertEqual(profile.selectedMicrophoneId, "bluetooth")
    }
}
