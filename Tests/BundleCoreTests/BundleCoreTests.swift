import Foundation
import XCTest
@testable import BundleCore

final class BundleCoreTests: XCTestCase {
    private enum Failure: Error { case idleRequired, injected }

    private struct Fixture {
        let root: URL
        let profile: ProfileIO
        let store: StudioStore
        let a = Pilot(characterID: "90000001", accountID: "101", name: "A")
        let b = Pilot(characterID: "90000002", accountID: "202", name: "B")
        let sibling = Pilot(characterID: "90000003", accountID: "202", name: "C")
        let stranger = Pilot(characterID: "90000004", accountID: "404", name: "D")

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("EVE-tests-\(UUID().uuidString)", isDirectory: true)
            let folder = root.appendingPathComponent("_users_test_sharedcache_tq_tranquility/settings_Default", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            profile = try ProfileIO(url: folder)
            store = try StudioStore(root: root.appendingPathComponent("Studio", isDirectory: true))
            try put("main-user", .account, a.accountID)
            try put("main-char", .character, a.id)
            try put("alt-user", .account, b.accountID)
            try put("alt-char", .character, b.id)
            try put("sibling-char", .character, sibling.id)
            try put("stranger-user", .account, stranger.accountID)
            try put("stranger-char", .character, stranger.id)
            try Data("prefs".utf8).write(to: profile.url.appendingPathComponent("prefs.ini"))
        }

        func put(_ text: String, _ kind: SettingsKind, _ id: String) throws {
            try Data(text.utf8).write(to: url(kind, id))
        }

        func raw(_ kind: SettingsKind, _ id: String) throws -> String {
            String(decoding: try Data(contentsOf: url(kind, id)), as: UTF8.self)
        }

        func url(_ kind: SettingsKind, _ id: String) -> URL {
            profile.url.appendingPathComponent(kind.filename(id: id))
        }

        func capture(_ name: String = "MacBook", pilot: Pilot? = nil) throws -> BundleSnapshot {
            try store.capture(name, pilot: pilot ?? a, from: profile, idle: {})
        }

        func cleanup() { try? FileManager.default.removeItem(at: root) }
    }

    func testCrossAccountTransferLeavesSourceOtherCharactersAndGlobalsIntact() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let b = try f.capture()
        let op = try f.store.apply(b, to: f.b, in: f.profile, idle: {})
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "main-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "main-char")
        XCTAssertEqual(try f.raw(.account, f.a.accountID), "main-user")
        XCTAssertEqual(try f.raw(.character, f.a.id), "main-char")
        XCTAssertEqual(try f.raw(.character, f.sibling.id), "sibling-char")
        XCTAssertEqual(try f.raw(.account, f.stranger.accountID), "stranger-user")
        XCTAssertEqual(try f.raw(.character, f.stranger.id), "stranger-char")
        XCTAssertEqual(try String(contentsOf: f.profile.url.appendingPathComponent("prefs.ini"), encoding: .utf8), "prefs")
        XCTAssertEqual(try f.store.history().map(\.id), [op.id])
        XCTAssertFalse(f.store.hasPendingOperation)
    }

    func testSameAccountChangesOnlySelectedCharacterWhenAccountMatches() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let bundle = try f.capture("External Display", pilot: f.b)
        let before = try f.profile.scan()
        _ = try f.store.apply(bundle, to: f.sibling, in: f.profile, idle: {})
        let after = try f.profile.scan()
        XCTAssertEqual(after.changedAccounts(since: before), [])
        XCTAssertEqual(after.changedCharacters(since: before), [f.sibling.id])
        XCTAssertEqual(try f.raw(.character, f.sibling.id), "alt-char")
        XCTAssertEqual(try f.raw(.character, f.b.id), "alt-char")
    }

    func testRestoreAlsoBacksUpEditsSinceApply() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let op = try f.store.apply(f.capture(), to: f.b, in: f.profile, idle: {})
        try f.put("new-local-edit", .character, f.b.id)
        let restore = try f.store.restore(op, in: f.profile, idle: {})
        XCTAssertEqual(restore.restoredOperationID, op.id)
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "alt-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "alt-char")
        _ = try f.store.restore(restore, in: f.profile, idle: {})
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "main-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "new-local-edit")
    }

    func testSavedBundlesAreIndependentAndPersistAcrossLaunches() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let original = try f.capture(" MacBook ")
        try f.put("different", .character, f.a.id)
        _ = try f.capture("External Display")
        let reopened = try StudioStore(root: f.store.root)
        XCTAssertEqual(Set(try reopened.bundles().map(\.name)), ["MacBook", "External Display"])
        _ = try reopened.apply(original, to: f.b, in: f.profile, idle: {})
        XCTAssertEqual(try f.raw(.character, f.b.id), "main-char")
        XCTAssertEqual(try f.raw(.character, f.a.id), "different")
        XCTAssertThrowsError(try f.capture("macbook"))
        XCTAssertThrowsError(try f.capture("\n  "))
    }

    func testBlockedWithEVEOpenBeforeMutation() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let bundle = try f.capture()
        XCTAssertThrowsError(try f.store.apply(bundle, to: f.b, in: f.profile, idle: { throw Failure.idleRequired }))
        XCTAssertThrowsError(try f.store.capture("External Display", pilot: f.a, from: f.profile, idle: { throw Failure.idleRequired }))
        XCTAssertFalse(f.store.hasPendingOperation)
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "alt-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "alt-char")
    }

    func testFailureAfterFirstWriteRollsBackBothFiles() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let bundle = try f.capture()
        var gateCalls = 0
        XCTAssertThrowsError(try f.store.apply(bundle, to: f.b, in: f.profile, idle: {
            gateCalls += 1
            if gateCalls == 3 {
                XCTAssertEqual(try f.raw(.account, f.b.accountID), "main-user")
                throw Failure.injected
            }
        }))
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "alt-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "alt-char")
        XCTAssertFalse(f.store.hasPendingOperation)
        XCTAssertTrue(try f.store.history().isEmpty)
    }

    func testPendingOperationCanRecoverAfterReopen() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let bundle = try f.capture()
        var gateCalls = 0
        XCTAssertThrowsError(try f.store.apply(bundle, to: f.b, in: f.profile, idle: {
            gateCalls += 1
            if gateCalls >= 3 { throw Failure.idleRequired }
        }))
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "main-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "alt-char")
        let reopened = try StudioStore(root: f.store.root)
        XCTAssertTrue(reopened.hasPendingOperation)
        XCTAssertTrue(try reopened.recover(in: f.profile, idle: {}))
        XCTAssertFalse(reopened.hasPendingOperation)
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "alt-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "alt-char")
    }

    func testRecoveryRefusesForeignEditsButCanExportOriginalPair() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let bundle = try f.capture()
        var gateCalls = 0
        XCTAssertThrowsError(try f.store.apply(bundle, to: f.b, in: f.profile, idle: {
            gateCalls += 1
            if gateCalls >= 3 { throw Failure.idleRequired }
        }))
        try f.put("third-party", .character, f.b.id)
        XCTAssertThrowsError(try f.store.recover(in: f.profile, idle: {}))
        XCTAssertThrowsError(try f.capture("New"))
        XCTAssertEqual(try f.raw(.character, f.b.id), "third-party")
        XCTAssertTrue(f.store.hasPendingOperation)
        let exported = try f.store.exportPendingBackup(to: f.root)
        XCTAssertEqual(try String(contentsOf: exported.appendingPathComponent(f.url(.account, f.b.accountID).lastPathComponent), encoding: .utf8), "alt-user")
        XCTAssertEqual(try String(contentsOf: exported.appendingPathComponent(f.url(.character, f.b.id).lastPathComponent), encoding: .utf8), "alt-char")
    }

    func testRecoveryWillNotUseAnotherDirectory() throws {
        let f = try Fixture()
        let other = try Fixture()
        defer { f.cleanup(); other.cleanup() }
        let operation = try f.store.apply(f.capture(), to: f.b, in: f.profile, idle: {})
        XCTAssertThrowsError(try f.store.restore(operation, in: other.profile, idle: {}))
        XCTAssertEqual(try other.raw(.account, other.b.accountID), "alt-user")
    }

    func testScanFindsChangesAndIgnoresSymlinksAndSharedFiles() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let before = try f.profile.scan()
        try f.put("changed", .account, f.a.accountID)
        try f.put("new-character", .character, "90000009")
        try FileManager.default.createSymbolicLink(at: f.url(.character, "90000008"), withDestinationURL: f.url(.character, f.a.id))
        let after = try f.profile.scan()
        XCTAssertEqual(after.changedAccounts(since: before), [f.a.accountID])
        XCTAssertEqual(after.changedCharacters(since: before), ["90000009"])
        XCTAssertNil(after.characters["90000008"])
        let discovered = try ProfileIO.discover(in: f.root).map { try ProfileIO(url: $0).identity() }
        // Darwin may spell the same temporary directory /var or /private/var.
        XCTAssertEqual(discovered, [try f.profile.identity()])
    }

    func testDiscoveryFindsSameDirectoryThroughParentAlias() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let aliasParent = f.root.appendingPathComponent("alias-parent", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: aliasParent, withDestinationURL: f.root)
        let found = try ProfileIO.discover(in: aliasParent).map { try ProfileIO(url: $0).identity() }
        XCTAssertEqual(found, [try f.profile.identity()])
    }

    func testRejectsSymlinkWriteAndInvalidFileIDs() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let bundle = try f.capture()
        let target = f.url(.character, f.b.id)
        try FileManager.default.removeItem(at: target)
        try FileManager.default.createSymbolicLink(at: target, withDestinationURL: f.url(.character, f.stranger.id))
        XCTAssertThrowsError(try f.store.apply(bundle, to: f.b, in: f.profile, idle: {}))
        XCTAssertThrowsError(try f.capture("Bad", pilot: Pilot(characterID: "../outside", accountID: f.a.accountID)))
        XCTAssertEqual(try f.raw(.character, f.stranger.id), "stranger-char")
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "alt-user")
    }

    func testRejectsCorruptBundleBeforeWritingDestination() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let bundle = try f.capture()
        let file = f.store.root.appendingPathComponent("Bundles/\(bundle.id.uuidString).json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var pair = try XCTUnwrap(json["pair"] as? [String: Any])
        var account = try XCTUnwrap(pair["account"] as? [String: Any])
        account["crc32"] = 0
        pair["account"] = account
        json["pair"] = pair
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        XCTAssertThrowsError(try f.store.apply(bundle, to: f.b, in: f.profile, idle: {}))
        XCTAssertEqual(try f.raw(.account, f.b.accountID), "alt-user")
        XCTAssertEqual(try f.raw(.character, f.b.id), "alt-char")
    }

    func testFolderSymlinkAndNonDefaultFolderAreRejected() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let alternate = f.root.appendingPathComponent("settings_Foobar")
        try FileManager.default.createDirectory(at: alternate, withIntermediateDirectories: true)
        let symlink = f.root.appendingPathComponent("settings_Default")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: f.profile.url)
        XCTAssertThrowsError(try ProfileIO(url: alternate))
        XCTAssertThrowsError(try ProfileIO(url: symlink))
    }

    func testCatalogRoundTripAndChecksumVector() throws {
        let f = try Fixture()
        defer { f.cleanup() }
        let value = Catalog(profilePath: f.profile.url.path, profileIdentity: try f.profile.identity(), pilots: [f.a, f.b])
        try f.store.saveCatalog(value)
        let read = try f.store.catalog()
        XCTAssertEqual(read.profilePath, value.profilePath)
        XCTAssertEqual(read.profileIdentity, value.profileIdentity)
        XCTAssertEqual(read.pilots, value.pilots)
        XCTAssertEqual(Checksum.crc32(Data("123456789".utf8)), 0xcbf43926)
    }
}
