import BundleCore
import Foundation
import XCTest

final class LocalizationTests: XCTestCase {
    func testSystemUsesFirstSupportedLanguageAndFallsBackToEnglish() {
        XCTAssertEqual(StudioLanguagePreference.system.resolve(preferredLanguages: ["fr-CA", "ru-RU", "en-GB"]), .russian)
        XCTAssertEqual(StudioLanguagePreference.system.resolve(preferredLanguages: ["en-GB", "ru-RU"]), .english)
        XCTAssertEqual(StudioLanguagePreference.system.resolve(preferredLanguages: ["de-DE"]), .english)
        XCTAssertEqual(StudioLanguagePreference.system.resolve(preferredLanguages: []), .english)
    }

    func testExplicitLanguageOverridesTheSystemAndRoundTrips() {
        XCTAssertEqual(StudioLanguagePreference(rawValue: "russian")?.resolve(preferredLanguages: ["en-US"]), .russian)
        XCTAssertEqual(StudioLanguagePreference(rawValue: "english")?.resolve(preferredLanguages: ["ru-RU"]), .english)
        XCTAssertNil(StudioLanguagePreference(rawValue: "obsolete"))
    }

    func testStringsAndFormattedUserContentInBothLanguages() {
        XCTAssertEqual(StudioText("Library").translated(in: .english), "Library")
        XCTAssertNotEqual(StudioText("Library").translated(in: .russian), "Library")
        let pilot = Pilot(characterID: "123", accountID: "456", accountLabel: "Account")
        let message = StudioText("Applied “%@” to Default for %@.", .verbatim("100% MacBook"), pilot.nameText)
        XCTAssertEqual(message.translated(in: .english), "Applied “100% MacBook” to Default for Pilot 123.")
        let russian = message.translated(in: .russian)
        XCTAssertNotEqual(russian, message.translated(in: .english))
        XCTAssertTrue(russian.contains("100% MacBook"))
        XCTAssertTrue(russian.contains(pilot.nameText.translated(in: .russian)))
        XCTAssertFalse(russian.contains("%@"))
        XCTAssertEqual(pilot.accountText.translated(in: .russian), "Account")
    }

    func testNestedRecoveryErrorFollowsTheSelectedLanguage() {
        let error = StudioError.interrupted(
            StudioError.conflict("A destination file changed during the operation."),
            StudioError.conflict("A file changed during recovery.")
        )
        XCTAssertTrue(error.message.translated(in: .english).hasPrefix("The write was interrupted:"))
        let russian = error.message.translated(in: .russian)
        XCTAssertFalse(russian.hasPrefix("The write was interrupted:"))
        XCTAssertTrue(russian.contains(StudioText("A file changed during recovery.").translated(in: .russian)))
        XCTAssertFalse(russian.contains("A file changed during recovery."))
        XCTAssertFalse(russian.contains("%@"))
    }
}
