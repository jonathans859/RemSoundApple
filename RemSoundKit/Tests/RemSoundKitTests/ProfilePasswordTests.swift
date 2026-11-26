import XCTest
@testable import RemSoundKit

/// Pins the profile-password rules that issue #4 and review finding 1 broke: which keychain
/// flavour each path reads, writes and — above all — deletes. Runs against an in-memory
/// keychain whose synchronizable half is shared between "devices", the way iCloud Keychain
/// is, so a deletion that would reach every device shows up as one here.
final class ProfilePasswordTests: XCTestCase {
    private final class FakeKeychain: KeychainFlavours {
        /// iCloud Keychain: one per account, shared by every device on it.
        final class Cloud { var items: [String: String] = [:] }
        let cloud: Cloud
        var local: [String: String] = [:]
        var sharedWritesFail = false

        init(cloud: Cloud = Cloud()) { self.cloud = cloud }

        func value(account: String, synchronizable: Bool) -> String? {
            synchronizable ? cloud.items[account] : local[account]
        }

        func store(_ value: String, account: String, synchronizable: Bool) -> Bool {
            if synchronizable {
                if sharedWritesFail { return false }
                cloud.items[account] = value
            } else {
                local[account] = value
            }
            return true
        }

        func remove(account: String, synchronizable: Bool) {
            if synchronizable { cloud.items[account] = nil } else { local[account] = nil }
        }
    }

    private final class FakeSyncStore: ProfileSyncStore {
        final class Shared { var values: [String: Data] = [:] }
        let shared: Shared
        init(shared: Shared = Shared()) { self.shared = shared }
        func data(forKey key: String) -> Data? { shared.values[key] }
        func set(_ data: Data?, forKey key: String) { shared.values[key] = data }
        func removeObject(forKey key: String) { shared.values[key] = nil }
        var allKeys: [String] { Array(shared.values.keys) }
        @discardableResult func synchronize() -> Bool { true }
    }

    private var suites: [String] = []

    private func freshDefaults(_ name: String) -> UserDefaults {
        let suite = "ProfilePasswordTests.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        suites.append(suite)
        return defaults
    }

    override func tearDown() {
        for suite in suites { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        suites = []
        super.tearDown()
    }

    private func makeProfile(_ name: String) -> ReceiverProfile {
        ReceiverProfile(name: name, manualPeers: [], selectedPeerAddresses: [],
                        receiveEnabled: true, sendEnabled: false,
                        selectedMicrophoneId: nil, targetLatencyMs: 80)
    }

    private struct Device {
        let store: ProfileStore
        let keychain: FakeKeychain
        let cloudStore: FakeSyncStore
    }

    private func device(_ name: String, cloud: FakeKeychain.Cloud,
                        kvs: FakeSyncStore.Shared, sync: Bool = true) -> Device {
        let keychain = FakeKeychain(cloud: cloud)
        let cloudStore = FakeSyncStore(shared: kvs)
        let store = ProfileStore(defaults: freshDefaults(name), syncStore: cloudStore, passwords: keychain)
        if sync { store.setSyncEnabled(true) }
        return Device(store: store, keychain: keychain, cloudStore: cloudStore)
    }

    private func account(_ id: UUID) -> String { "profile-password-\(id.uuidString)" }

    // MARK: - The flavour rules

    func testReadPrefersThisDevicesOwnCopy() {
        let keychain = FakeKeychain()
        keychain.local["a"] = "mine"
        keychain.cloud.items["a"] = "shared"
        XCTAssertEqual(keychain.read(account: "a"), "mine")
        keychain.local["a"] = nil
        XCTAssertEqual(keychain.read(account: "a"), "shared")
        keychain.cloud.items["a"] = nil
        XCTAssertEqual(keychain.read(account: "a"), "")
    }

    /// Review finding 10: "no item yet" must be distinguishable from "an empty password", or
    /// applying a synced profile before its password arrives blanks the working one.
    func testAMissingPasswordIsNotAnEmptyOne() {
        let a = device("a", cloud: .init(), kvs: .init())
        let profile = makeProfile("Home")
        a.store.profiles = [profile]
        XCTAssertNil(a.store.storedPassword(forProfile: profile.id))
        XCTAssertEqual(a.store.password(forProfile: profile.id), "")

        a.store.setPassword("", forProfile: profile.id)
        XCTAssertEqual(a.store.storedPassword(forProfile: profile.id), "")
    }

    func testAnEmptyPasswordIsStoredNotDeleted() {
        let cloud = FakeKeychain.Cloud()
        let a = device("a", cloud: cloud, kvs: .init())
        let profile = makeProfile("Home")
        a.store.profiles = [profile]
        a.store.setPassword("hunter2", forProfile: profile.id)

        // A device that has not received the password yet saves the profile with "".
        a.store.setPassword("", forProfile: profile.id)

        XCTAssertEqual(cloud.items[account(profile.id)], "", "an item holding nothing, not no item")
    }

    // MARK: - The sync toggle (issue #4)

    func testSwitchingSyncOnMovesThePasswordToTheSharedKeychain() {
        let cloud = FakeKeychain.Cloud()
        let a = device("a", cloud: cloud, kvs: .init(), sync: false)
        let profile = makeProfile("Home")
        a.store.profiles = [profile]
        a.store.setPassword("hunter2", forProfile: profile.id)
        XCTAssertEqual(a.keychain.local[account(profile.id)], "hunter2")

        a.store.setSyncEnabled(true)

        XCTAssertEqual(cloud.items[account(profile.id)], "hunter2")
        XCTAssertNil(a.keychain.local[account(profile.id)])
    }

    func testAFailedSharedWriteKeepsTheLocalCopy() {
        let a = device("a", cloud: .init(), kvs: .init(), sync: false)
        let profile = makeProfile("Home")
        a.store.profiles = [profile]
        a.store.setPassword("hunter2", forProfile: profile.id)
        a.keychain.sharedWritesFail = true

        a.store.setSyncEnabled(true)

        XCTAssertEqual(a.store.password(forProfile: profile.id), "hunter2")
    }

    func testSwitchingSyncOffCopiesBackAndLeavesTheOtherDevicesTheirPassword() {
        let cloud = FakeKeychain.Cloud()
        let a = device("a", cloud: cloud, kvs: .init())
        let profile = makeProfile("Home")
        a.store.profiles = [profile]
        a.store.setPassword("hunter2", forProfile: profile.id)

        a.store.setSyncEnabled(false)

        XCTAssertEqual(a.keychain.local[account(profile.id)], "hunter2")
        XCTAssertEqual(cloud.items[account(profile.id)], "hunter2", "the shared item stays up")
    }

    // MARK: - Deletes (review finding 1)

    func testAUserDeleteRemovesThePasswordEverywhere() {
        let cloud = FakeKeychain.Cloud()
        let a = device("a", cloud: cloud, kvs: .init())
        let profile = makeProfile("Home")
        a.store.profiles = [profile]
        a.store.setPassword("hunter2", forProfile: profile.id)

        a.store.removePassword(forProfile: profile.id)

        XCTAssertNil(cloud.items[account(profile.id)])
        XCTAssertNil(a.keychain.local[account(profile.id)])
    }

    func testAnEmptyCloudViewDeletesNoPassword() {
        let cloud = FakeKeychain.Cloud()
        let kvs = FakeSyncStore.Shared()
        let a = device("a", cloud: cloud, kvs: kvs)
        let home = makeProfile("Home")
        let office = makeProfile("Office")
        a.store.profiles = [home, office]
        a.store.setPassword("one", forProfile: home.id)
        a.store.setPassword("two", forProfile: office.id)

        // A restore before the first download, a sign-out or an account change.
        kvs.values = [:]
        for change in [ProfileStore.CloudChange.pull, .serverChange, .initialSync, .accountChange] {
            _ = a.store.mergeFromCloud(change)
        }

        XCTAssertEqual(a.store.profiles.count, 2)
        XCTAssertEqual(cloud.items[account(home.id)], "one")
        XCTAssertEqual(cloud.items[account(office.id)], "two")
    }

    func testADeleteSeenThroughAMergeDropsOnlyThisDevicesCopy() {
        let cloud = FakeKeychain.Cloud()
        let kvs = FakeSyncStore.Shared()
        let a = device("a", cloud: cloud, kvs: kvs)
        let home = makeProfile("Home")
        let office = makeProfile("Office")
        a.store.profiles = [home, office]
        a.store.setPassword("two", forProfile: office.id)

        let b = device("b", cloud: cloud, kvs: kvs)
        XCTAssertEqual(b.store.profiles.count, 2)
        b.keychain.local[account(office.id)] = "two"   // a copy kept from before sync

        // Office leaves the shared list some other way than this device's user deleting it
        // — so this merge must not be what removes the shared password.
        ProfileSync.remove(id: office.id, from: a.cloudStore)
        XCTAssertEqual(b.store.mergeFromCloud()?.map(\.name), ["Home"])

        XCTAssertNil(b.keychain.local[account(office.id)])
        XCTAssertEqual(cloud.items[account(office.id)], "two")
    }
}
