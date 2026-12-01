@testable import SibionicsKit
import XCTest

final class SibionicsSensorGenerationTests: XCTestCase {
    func testAnEco2IsToldApartByItsPrintedConnectionCode() {
        // Synthetic names in the documented shape: P + 5 digits + 3 capitals + 1 digit.
        XCTAssertTrue(SibionicsSensorGeneration.isEco2(advertisedName: "P12345ABC6"))
        XCTAssertTrue(SibionicsSensorGeneration.eco2.matches(advertisedName: "P00000ZZZ0"))
        XCTAssertFalse(SibionicsSensorGeneration.gs3.matches(advertisedName: "P12345ABC6"))
    }

    func testOtherNamesAreTheGS3Line() {
        for name in ["GS3*-BEABMA", "p12345ABC6", "P1234ABC6", "P12345abc6", "P12345ABC67", "P12345ABCD", "", nil] {
            XCTAssertFalse(SibionicsSensorGeneration.isEco2(advertisedName: name), "\(name ?? "nil")")
            XCTAssertTrue(SibionicsSensorGeneration.gs3.matches(advertisedName: name))
        }
    }

    func testTheEco2AuthKeyIsSixteenBytes() {
        XCTAssertEqual(SibionicsSensorGeneration.eco2AuthKey.count, 16)
    }

    func testOnlyAGS3UsesAccountsNFCAndTrend() {
        XCTAssertTrue(SibionicsSensorGeneration.gs3.usesAccountID && SibionicsSensorGeneration.gs3.usesNFC)
        XCTAssertFalse(SibionicsSensorGeneration.eco2.usesAccountID || SibionicsSensorGeneration.eco2.usesNFC)
        XCTAssertFalse(SibionicsSensorGeneration.eco2.hasTrend)
        XCTAssertEqual(SibionicsSensorGeneration.eco2.engineVariant, "eco2")
        XCTAssertNil(SibionicsSensorGeneration.gs3.engineVariant)
    }
}
