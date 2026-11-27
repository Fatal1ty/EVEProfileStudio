import Foundation
import XCTest
@testable import BundleCore

final class StudioDemoTests: XCTestCase {
    private func withDemo(_ test: (StudioStore, Catalog) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try StudioStore(root: root)
        try test(store, StudioDemo.seed(in: store))
    }

    func testDemoPilotsHaveDistinctBundledPortraits() throws {
        try withDemo { _, catalog in
            XCTAssertEqual(catalog.pilots.map(\.name), ["Character 1", "Character 2", "Character 3"])
            XCTAssertEqual(catalog.pilots.map(\.accountLabel), ["Account A", "Account B", "Account B"])
            XCTAssertEqual(Set(catalog.pilots.map(\.accountID)).count, 2)
            XCTAssertEqual(catalog.pilots[1].accountID, catalog.pilots[2].accountID)

            let portraits = try catalog.pilots.map { try XCTUnwrap(StudioDemo.portraitData(characterID: $0.id)) }
            XCTAssertEqual(Set(portraits).count, 3)
            for portrait in portraits {
                XCTAssertEqual(Array(portrait.prefix(2)), [0xFF, 0xD8])
                XCTAssertEqual(Array(portrait.suffix(2)), [0xFF, 0xD9])
            }
            XCTAssertNil(StudioDemo.portraitData(characterID: "2112625428"))
        }
    }

    func testDemoBundleTransferShowsSharedAccountScope() throws {
        try withDemo { store, catalog in
            let path = try XCTUnwrap(catalog.profilePath)
            let profile = try ProfileIO(url: URL(fileURLWithPath: path))
            XCTAssertEqual(try profile.identity(), catalog.profileIdentity)
            XCTAssertEqual(try store.catalog().pilots.map(\.id), catalog.pilots.map(\.id))
            let bundles = try store.bundles()
            XCTAssertEqual(Set(bundles.map(\.name)), ["MacBook", "External Display"])
            let macBook = try XCTUnwrap(bundles.first { $0.name == "MacBook" })
            let external = try XCTUnwrap(bundles.first { $0.name == "External Display" })
            XCTAssertNotEqual(macBook.pair.data(.account), external.pair.data(.account))
            XCTAssertNotEqual(macBook.pair.data(.character), external.pair.data(.character))

            let target = catalog.pilots[1]
            let sibling = catalog.pilots[2]
            let siblingBefore = try profile.readPair(sibling)
            try store.apply(macBook, to: target, in: profile, idle: {})
            let siblingAfter = try profile.readPair(sibling)
            XCTAssertEqual(try profile.readPair(target).data(.character), macBook.pair.data(.character))
            XCTAssertEqual(siblingAfter.data(.account), macBook.pair.data(.account))
            XCTAssertEqual(siblingAfter.data(.character), siblingBefore.data(.character))
        }
    }
}
