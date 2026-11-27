import BundleCore
import Foundation
import XCTest

final class FoundationCompatibilityTests: XCTestCase {
    func testHistoryTypeIsUnambiguousAlongsideFoundation() throws {
        // Import both modules as a client, like the SwiftUI target does.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let studio = try StudioStore(root: root)
        let history: [ProfileOperation] = try studio.history()
        let foundationOperation: Operation = BlockOperation()
        XCTAssertTrue(history.isEmpty)
        XCTAssertFalse(foundationOperation.isExecuting)
    }
}
