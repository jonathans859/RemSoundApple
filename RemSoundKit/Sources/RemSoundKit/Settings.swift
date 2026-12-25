import Foundation
import Security

/// A manually-entered peer (Tailscale IP, LAN IP, or relay hostname). Port defaults to the
/// canonical RemSound port; users never have to type one.
public struct ManualPeer: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var host: String
    public var port: UInt16

    public init(id: UUID = UUID(), host: String, port: UInt16 = RemPacket.defaultPort) {
        self.id = id
        self.host = host
        self.port = port
    }

    public var displayName: String {
        port == RemPacket.defaultPort ? host : "\(host):\(port)"
    }
}

/// The live persistent settings — what the app runs on right now. Plain values in
/// UserDefaults; the password in the Keychain. Named snapshots of the connection-relevant
/// subset live in `ProfileStore` (Profiles.swift).
public final class ReceiverSettings {
    private let defaults: UserDefaults
    private let keychainAccount = "profile-password"
    private let deviceOnly: DeviceOnlyStore

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.deviceOnly = KeychainDeviceOnlyStore()
    }

    /// Tests: a store that is not the real Keychain (CI has no signed keychain to write to).
    init(defaults: UserDefaults, deviceOnly: DeviceOnlyStore) {
        self.defaults = defaults
        self.deviceOnly = deviceOnly
    }

    public var manualPeers: [ManualPeer] {
        get {
            guard let data = defaults.data(forKey: "manualPeers"),
                  let peers = try? JSONDecoder().decode([ManualPeer].self, from: data) else { return [] }
            return peers
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "manualPeers")
        }
    }

    /// Friendly peer names the user has typed, keyed by peer identity (see `PeerNameBook`).
    /// Device-local and shared by every profile — the Windows named-peers book is likewise
    /// machine-wide rather than part of a profile, so a rename never travels with a snapshot.
    public var peerNames: [String: String] {
        get {
            guard let data = defaults.data(forKey: "peerNames"),
                  let names = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
            return names
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "peerNames")
        }
    }

    /// Addresses (dotted-quad strings) of peers the user has ticked. Discovered peers are
    /// re-identified across launches by address — the Windows side rerolls its discovery
    /// InstanceId every start, so the address is the only stable key.
    public var selectedPeerAddresses: Set<String> {
        get { Set(defaults.stringArray(forKey: "selectedPeerAddresses") ?? []) }
        set { defaults.set(Array(newValue), forKey: "selectedPeerAddresses") }
    }

    /// Bounds of the delay control, shared with `PlayoutMixer` and the auto-tune's clamp.
    public static let minTargetLatencyMs = 5
    public static let maxTargetLatencyMs = 500
    /// The Windows app's default, and the fallback for a profile written before the field.
    public static let defaultTargetLatencyMs = 80

    public var targetLatencyMs: Int {
        get {
            let value = defaults.integer(forKey: "targetLatencyMs")
            return value == 0 ? Self.defaultTargetLatencyMs : Self.clampLatency(value)
        }
        set { defaults.set(Self.clampLatency(newValue), forKey: "targetLatencyMs") }
    }

    static func clampLatency(_ ms: Int) -> Int {
        min(maxTargetLatencyMs, max(minTargetLatencyMs, ms))
    }

    public var volume: Float {
        get { defaults.object(forKey: "volume") == nil ? 1.0 : defaults.float(forKey: "volume") }
        set { defaults.set(newValue, forKey: "volume") }
    }

    /// Extra playback gain in dB (0 = off). Stored as the raw decibel step so an unknown
    /// value from a future build reads back as "off" rather than a silent misconfiguration.
    public var volumeBoostDb: Int {
        get { defaults.integer(forKey: "volumeBoostDb") }
        set { defaults.set(newValue, forKey: "volumeBoostDb") }
    }

    public var cuesEnabled: Bool {
        get { defaults.object(forKey: "cuesEnabled") == nil ? true : defaults.bool(forKey: "cuesEnabled") }
        set { defaults.set(newValue, forKey: "cuesEnabled") }
    }

    /// The "Receive audio" playback toggle — persisted like the Windows checkbox. Default on.
    public var receiveEnabled: Bool {
        get { defaults.object(forKey: "receiveEnabled") == nil ? true : defaults.bool(forKey: "receiveEnabled") }
        set { defaults.set(newValue, forKey: "receiveEnabled") }
    }

    /// The "Send microphone" toggle — persisted since 2026-07-12 (the earlier
    /// "never persist send" rule is retired). Default off; absent key reads false.
    public var sendEnabled: Bool {
        get { defaults.bool(forKey: "sendEnabled") }
        set { defaults.set(newValue, forKey: "sendEnabled") }
    }

    /// Which codec the microphone stream uses (Windows parity — its sender offers the same
    /// choice). Default **Opus**: it is a twelfth of the data for audio that is effectively
    /// transparent for a microphone source, and on a phone the data and radio cost of PCM is
    /// real. Stored as the wire raw value, and an unknown one reads back as Opus rather than
    /// silently putting 288 kB/s on a cellular link.
    public var sendCodec: AudioTransportCodec {
        get { AudioTransportCodec(rawValue: defaults.integer(forKey: "sendCodec")) ?? .opus }
        set { defaults.set(newValue.rawValue, forKey: "sendCodec") }
    }

    /// Continuously retune the playout target to what the link currently needs, instead of
    /// holding whatever the delay control was last set to. Default **off**, mirroring the
    /// Windows receiver's default for the same feature — it moves a value the user chose, so
    /// it is opt-in on both platforms.
    public var autoTuneLatencyEnabled: Bool {
        get { defaults.bool(forKey: "autoTuneLatencyEnabled") }
        set { defaults.set(newValue, forKey: "autoTuneLatencyEnabled") }
    }

    /// iOS: hold the audio session exclusively (no `.mixWithOthers`) so playback — and the
    /// UDP socket under it — survives the screen locking, and so the app stays eligible to
    /// be the system's Now Playing app (see `headsetTransportControls`). Default **on**,
    /// which is the behaviour 0.7 shipped unconditionally; off lets RemSound play alongside
    /// another app instead of interrupting it and being interrupted by it.
    ///
    /// The key is deliberately the pre-0.7 one: a tester who had turned mixing on back then
    /// gets their choice back, while an absent key (everyone else) keeps the exclusive
    /// session they are running today — hence the `object(forKey:)` check, since a plain
    /// `bool` read would hand every install the mixable session instead.
    public var exclusiveAudio: Bool {
        get {
            defaults.object(forKey: "exclusiveAudio") == nil
                ? true : defaults.bool(forKey: "exclusiveAudio")
        }
        set { defaults.set(newValue, forKey: "exclusiveAudio") }
    }

    /// Let a headset button (an AirPods stem press), the Mac's media keys, or the lock
    /// screen / Control Center transport pause and resume receiving. Default **on**: it
    /// costs nothing when unused, and while the session is exclusive the app is the natural
    /// owner of the play button. On iOS it does nothing while `exclusiveAudio` is off — a
    /// mixable app is not eligible to be the Now Playing app.
    public var headsetTransportControls: Bool {
        get {
            defaults.object(forKey: "headsetTransportControls") == nil
                ? true : defaults.bool(forKey: "headsetTransportControls")
        }
        set { defaults.set(newValue, forKey: "headsetTransportControls") }
    }

    /// What happens when somebody else ticks us — ask (the default, as upstream), tick them
    /// back at once, or nothing until the user ticks them. The live value; profiles carry
    /// their own copy (`ReceiverProfile.acceptPeerConnections`) and applying one sets this. Stored as
    /// upstream's raw value; absent (0) is `.prompt`, and an unknown one reads as `.prompt`
    /// too — asking is the choice that can never connect anybody behind the user's back.
    public var acceptPeerConnections: PeerAcceptMode {
        get { PeerAcceptMode(rawValue: defaults.integer(forKey: "acceptPeerConnections")) ?? .prompt }
        set { defaults.set(newValue.rawValue, forKey: "acceptPeerConnections") }
    }

    /// Write log files (`EventLog`) as well as keeping recent events in memory. Default off,
    /// like upstream's "Enable logs". Device-local; not in profiles.
    public var fileLoggingEnabled: Bool {
        get { defaults.bool(forKey: "fileLoggingEnabled") }
        set { defaults.set(newValue, forKey: "fileLoggingEnabled") }
    }

    /// Stable id of the input the user picked for microphone sending (see
    /// `MicrophoneCapture.availableInputs`). Nil/empty = system default input.
    public var selectedMicrophoneId: String? {
        get {
            let value = defaults.string(forKey: "selectedMicrophoneId")
            return (value?.isEmpty ?? true) ? nil : AudioInputDevice.currentId(for: value)
        }
        set { defaults.set(newValue ?? "", forKey: "selectedMicrophoneId") }
    }

    /// Mirror saved profiles through iCloud so the user's devices share one set
    /// (Profiles tab). Default off: turning it on moves profile passwords into the
    /// synchronizable keychain and publishes the profile list to the user's iCloud
    /// account, which is not something an app update should start doing by itself.
    /// Device-local state — which device syncs is a per-device choice.
    public var iCloudProfileSyncEnabled: Bool {
        get { defaults.bool(forKey: "iCloudProfileSyncEnabled") }
        set { defaults.set(newValue, forKey: "iCloudProfileSyncEnabled") }
    }

    /// Ids this device has published to iCloud at least once. Lets a pull tell a profile
    /// deleted on another device (was synced, now absent → delete locally) from one
    /// created here while offline (never synced, absent → keep and push). Without it,
    /// the first pull after creating a profile offline would silently eat it.
    var syncedProfileIds: Set<UUID> {
        get { Set((defaults.stringArray(forKey: "syncedProfileIds") ?? []).compactMap(UUID.init(uuidString:))) }
        set { defaults.set(newValue.map(\.uuidString), forKey: "syncedProfileIds") }
    }

    /// What to apply at launch (Profiles tab). Stored as "" / "last" / a profile UUID
    /// string; anything unparseable reads as `.off`.
    public var startupProfile: StartupProfileChoice {
        get {
            switch defaults.string(forKey: "startupProfile") ?? "" {
            case "": return .off
            case "last": return .lastApplied
            case let raw: return UUID(uuidString: raw).map { .fixed($0) } ?? .off
            }
        }
        set {
            switch newValue {
            case .off: defaults.removeObject(forKey: "startupProfile")
            case .lastApplied: defaults.set("last", forKey: "startupProfile")
            case .fixed(let id): defaults.set(id.uuidString, forKey: "startupProfile")
            }
        }
    }

    /// The profile most recently applied (by hand or at launch) — feeds the
    /// `.lastApplied` startup mode. A stale id (profile since deleted) is harmless:
    /// `ProfileStore.applyStartupProfile` looks it up and no-ops on a miss.
    public var lastAppliedProfileId: UUID? {
        get { defaults.string(forKey: "lastAppliedProfileId").flatMap(UUID.init(uuidString:)) }
        set {
            if let id = newValue {
                defaults.set(id.uuidString, forKey: "lastAppliedProfileId")
            } else {
                defaults.removeObject(forKey: "lastAppliedProfileId")
            }
        }
    }

    public var listenPort: UInt16 {
        get {
            let value = defaults.integer(forKey: "listenPort")
            return value == 0 ? RemPacket.defaultPort : UInt16(clamping: value)
        }
        set { defaults.set(Int(newValue), forKey: "listenPort") }
    }

    // MARK: - Server (relay groups)

    /// This device's identity on a server: 16 random bytes, picked once and kept forever.
    /// It is what makes us the same person in everyone's member list each time, so a tick on
    /// somebody else's device survives our restart.
    ///
    /// Deliberately device-local — never in a profile and never in iCloud. Two devices
    /// sharing one id would be ONE person to every server: each would collect the other's
    /// ticks, and the server would route one person's audio to whichever had spoken last.
    /// A stored value that cannot be read back (absent, or the all-zero id the server uses
    /// for itself) is replaced, not patched up.
    ///
    /// Kept in a **this-device-only** Keychain item (2026-10-09, upstream issue #10: "a
    /// keychain item marked this device only is the kind of storage that stays put"). It used
    /// to be in UserDefaults, which travels in backups: restore one onto a new iPhone while
    /// the old one is still in use and both became the same person on every server. An id
    /// already in UserDefaults is moved over once, so ticks other people placed on us
    /// survive the update; if the Keychain cannot be written, it stays where it was rather
    /// than becoming a new id every launch.
    public func relayClientId() -> RelayClientId {
        if let hex = deviceOnly.read(Self.clientIdAccount), let id = RelayClientId(hex: hex) {
            return id
        }
        let legacy = defaults.string(forKey: "relayClientId").flatMap(RelayClientId.init(hex:))
        let id = legacy ?? RelayClientId.random()
        if deviceOnly.write(id.hex, Self.clientIdAccount) {
            defaults.removeObject(forKey: "relayClientId")
        } else {
            defaults.set(id.hex, forKey: "relayClientId")
        }
        return id
    }

    static let clientIdAccount = "relay-client-id"

    /// The server address the user typed, exactly as typed (a hostname, a MagicDNS name or a
    /// dotted quad). Empty means they have never used one.
    public var serverHost: String {
        get { defaults.string(forKey: "serverHost") ?? "" }
        set { defaults.set(newValue, forKey: "serverHost") }
    }

    /// Whether the user was connected to that server when the app last ran — a server is
    /// somewhere you go, so going back there at launch is the same promise the receive and
    /// send toggles make.
    public var serverConnected: Bool {
        get { defaults.bool(forKey: "serverConnected") }
        set { defaults.set(newValue, forKey: "serverConnected") }
    }

    /// A remembered list rather than a short "recent" one (Windows keeps every server it has
    /// been on); capped only so it cannot grow without bound.
    public static let maxRecentServers = 16

    /// The servers the user has connected to before, most recent first — the list the server
    /// sheet offers instead of making them retype an address.
    public var recentServers: [String] {
        get { defaults.stringArray(forKey: "recentServers") ?? [] }
        set { defaults.set(Array(newValue.prefix(Self.maxRecentServers)), forKey: "recentServers") }
    }

    /// Whether the one-time note about a server only ever showing people on your own
    /// password has been seen. It is the single thing that surprises people, so it is said
    /// once, plainly, the first time.
    public var serverPasswordNoticeSeen: Bool {
        get { defaults.bool(forKey: "serverPasswordNoticeSeen") }
        set { defaults.set(newValue, forKey: "serverPasswordNoticeSeen") }
    }

    // MARK: - Password (Keychain)

    public var password: String {
        get { Keychain.read(account: keychainAccount) }
        set { Keychain.write(newValue, account: keychainAccount) }
    }
}

/// Somewhere a value stays on this one device: not synced, not restored from a backup onto
/// another device. The Keychain in the app; a dictionary in tests.
protocol DeviceOnlyStore {
    func read(_ account: String) -> String?
    /// False when it could not be stored.
    func write(_ value: String, _ account: String) -> Bool
}

struct KeychainDeviceOnlyStore: DeviceOnlyStore {
    func read(_ account: String) -> String? { Keychain.readDeviceOnly(account: account) }
    func write(_ value: String, _ account: String) -> Bool {
        Keychain.writeDeviceOnly(value, account: account)
    }
}

/// Minimal Keychain string storage shared by the live settings and the profile store —
/// one generic-password item per account under the app's single service.
///
/// Items come in two flavours, and a given account can only be one at a time:
///
/// - **device-local** (the default): the legacy file keychain on macOS, never leaves the
///   device. The live password and, while profile sync is off, profile passwords.
/// - **synchronizable** (`kSecAttrSynchronizable`): carried between the user's devices by
///   iCloud Keychain, end-to-end encrypted — Apple cannot read it. This is what lets
///   profile passwords sync while the profile JSON in the key-value store stays
///   password-free (iCloud KVS is *not* end-to-end encrypted, so a password must never
///   go in there).
///
/// The two are distinct items even with the same service + account, so every query says
/// which one it means, and `setSynchronizable` moves an account between them.
///
/// **Deleting a synchronizable item is not a local act** — iCloud Keychain propagates the
/// deletion to every device in the user's circle. Only `delete` may do it, and only an
/// explicit user deletion may call `delete`. Writing an empty value stores an empty item;
/// it deliberately does NOT remove anything (issue #4: a device whose live password was
/// blank could wipe a profile's password for every other device just by saving).
enum Keychain {
    fileprivate static let service = "com.jonathan859.remsound"

    /// A this-device-only item: `…ThisDeviceOnly` accessibility, never synchronizable, and in
    /// the data-protection keychain on macOS too — the legacy file keychain ignores the
    /// accessibility class, so there Migration Assistant would carry it to a new Mac. Its own
    /// account names, so it never meets the two flavours above.
    private static func deviceOnlyQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            kSecUseDataProtectionKeychain as String: kCFBooleanTrue as Any,
        ]
    }

    static func readDeviceOnly(account: String) -> String? {
        var query = deviceOnlyQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func writeDeviceOnly(_ value: String, account: String) -> Bool {
        let query = deviceOnlyQuery(account: account)
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = query
        add[kSecValueData as String] = data
        // After first unlock, so a receiver brought up after a reboot can still read it.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// The real store every `Keychain` call goes through.
    static let system = SystemKeychain()

    static func read(account: String) -> String { system.read(account: account) }

    @discardableResult
    static func write(_ value: String, account: String, synchronizable: Bool = false) -> Bool {
        system.write(value, account: account, synchronizable: synchronizable)
    }

    static func delete(account: String) { system.delete(account: account) }

    static func deleteLocal(account: String) { system.deleteLocal(account: account) }

    static func setSynchronizable(_ on: Bool, account: String) {
        system.setSynchronizable(on, account: account)
    }
}

/// The keychain as the password rules see it: two flavours of one item — device-local and
/// synchronizable (iCloud Keychain) — each read, stored and removed on its own. The rules
/// live in the extension below, on top of these three primitives, so CI can exercise them
/// against an in-memory store (`ProfilePasswordTests`); issue #4 lived exactly here.
protocol KeychainFlavours: AnyObject {
    func value(account: String, synchronizable: Bool) -> String?
    @discardableResult func store(_ value: String, account: String, synchronizable: Bool) -> Bool
    func remove(account: String, synchronizable: Bool)
}

extension KeychainFlavours {
    /// Reads an account regardless of which flavour holds it. Device-local **first**: after
    /// the user switches sync off, this device's own copy is what it should run on, while
    /// the shared item stays untouched for its other devices.
    func read(account: String) -> String {
        storedValue(account: account) ?? ""
    }

    /// As `read`, but nil when NEITHER flavour holds an item — which is not the same as an
    /// item holding "": a synced profile whose password iCloud Keychain has not delivered
    /// yet has no item here at all.
    func storedValue(account: String) -> String? {
        value(account: account, synchronizable: false)
            ?? value(account: account, synchronizable: true)
    }

    /// Stores a value — including an empty one, which is a value like any other here.
    /// Removing an item is `delete`, never a write. Returns whether the value is now stored.
    @discardableResult
    func write(_ value: String, account: String, synchronizable: Bool = false) -> Bool {
        store(value, account: account, synchronizable: synchronizable)
    }

    /// Remove an account's item in both flavours. The ONLY path that drops a
    /// synchronizable item, because iCloud Keychain carries that deletion to every device
    /// the user owns — so it must stay reachable exclusively from an explicit user
    /// deletion (deleting a profile), never from a save, a settings toggle or a merge.
    func delete(account: String) {
        remove(account: account, synchronizable: true)
        remove(account: account, synchronizable: false)
    }

    /// Remove only this device's own copy, never the synchronizable one. For a profile that
    /// was deleted on ANOTHER device: that device already dropped the shared item, and a
    /// merge reaching for it from here would let one misleading cloud view wipe a password
    /// on every device.
    func deleteLocal(account: String) {
        remove(account: account, synchronizable: false)
    }

    /// Follow the profile-sync toggle with an account's value. A no-op when there is none.
    ///
    /// Switching sync **on** moves the value into the shared keychain and drops the local
    /// copy, so the user's other devices stop seeing blanks. Switching it **off** copies
    /// the value back to this device and deliberately leaves the shared item alone: opting
    /// out means this device stops writing to the account, exactly as it does for the
    /// profile JSON in the key-value store. Deleting the shared item instead — which is
    /// what this did until issue #4 — silently blanked every profile password on the
    /// user's other devices, unrecoverably (the re-enable path reads "" and no-ops).
    func setSynchronizable(_ on: Bool, account: String) {
        let current = read(account: account)
        guard !current.isEmpty else { return }
        // Write first, and drop the local copy only once the shared one is really there:
        // deleting first lost the password outright whenever the write failed (signed out
        // of iCloud Keychain, a locked keychain, no data-protection keychain access).
        guard write(current, account: account, synchronizable: on), on else { return }
        remove(account: account, synchronizable: false)
    }
}

/// `KeychainFlavours` over the Security framework.
final class SystemKeychain: KeychainFlavours, @unchecked Sendable {   // stateless
    private static let service = Keychain.service

    /// The attributes identifying one item — one of the two flavours, never "either":
    /// a lookup that spans both would leave it undefined which copy wins. (macOS keeps
    /// device-local items in the legacy keychain and synchronizable ones in the
    /// data-protection keychain, and no single query spans both.)
    private static func baseQuery(account: String, synchronizable: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if synchronizable {
            query[kSecAttrSynchronizable as String] = kCFBooleanTrue
            // Synchronizable items only exist in the data-protection keychain. On macOS
            // that is opt-in; on iOS it is the only keychain and the key is harmless.
            query[kSecUseDataProtectionKeychain as String] = kCFBooleanTrue
        } else {
            query[kSecAttrSynchronizable as String] = kCFBooleanFalse
        }
        return query
    }

    func value(account: String, synchronizable: Bool) -> String? {
        var query = Self.baseQuery(account: account, synchronizable: synchronizable)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func store(_ value: String, account: String, synchronizable: Bool) -> Bool {
        let query = Self.baseQuery(account: account, synchronizable: synchronizable)
        let data = Data(value.utf8)
        let status = SecItemUpdate(
            query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            // Available after first unlock so a reboot while locked (iOS) can still
            // bring the receiver up once the user unlocks. Compatible with
            // synchronizable items — only the `…ThisDeviceOnly` classes are not.
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    func remove(account: String, synchronizable: Bool) {
        SecItemDelete(Self.baseQuery(account: account, synchronizable: synchronizable) as CFDictionary)
    }
}
