import Foundation

/// One selectable audio input. On iOS an entry is an input port (wired headset, USB), one
/// data source of the built-in mic (bottom, front, back), or the fixed Bluetooth headset
/// entry; on macOS it is a Core Audio input device (built-in mic, interface line-in, virtual
/// devices like Loopback).
public struct AudioInputDevice: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// iOS: "whichever Bluetooth headset is connected". A fixed entry rather than a port,
    /// because iOS lists a headset's microphone only while the session allows hands-free
    /// Bluetooth — and allowing it is exactly what drops the headset's playback to mono call
    /// quality, so it is allowed only while this entry is the chosen one.
    public static let bluetoothHeadset = AudioInputDevice(id: "bluetooth", name: "Bluetooth headset")

    /// Older builds stored a headset as its own port, `port|AA:BB:CC:DD:EE:FF-tsco`. Read
    /// that as the fixed entry, so a saved choice of AirPods stays a choice of AirPods.
    static func currentId(for storedId: String?) -> String? {
        guard let storedId, storedId.hasPrefix("port|") else { return storedId }
        let uid = storedId.dropFirst("port|".count)
        let isBluetooth = uid.hasSuffix("-tsco")
            || uid.range(of: "^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}", options: .regularExpression) != nil
        return isBluetooth ? bluetoothHeadset.id : storedId
    }
}
