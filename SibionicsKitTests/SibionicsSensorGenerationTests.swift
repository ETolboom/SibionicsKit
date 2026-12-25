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

    func testTheTypedCodeIsNormalised() {
        XCTAssertEqual(SibionicsSensorGeneration.normalizedEco2CodeSuffix("abc1"), "ABC1")
        XCTAssertEqual(SibionicsSensorGeneration.normalizedEco2CodeSuffix(" a-b c1x"), "ABC1")
        XCTAssertEqual(SibionicsSensorGeneration.normalizedEco2CodeSuffix("é9"), "9")
    }

    func testACodeSuffixIsThreeCapitalsAndADigit() {
        XCTAssertTrue(SibionicsSensorGeneration.isValidEco2CodeSuffix("ABC1"))
        for code in ["ABC", "ABC12", "ABCA", "1BC1", "abc1", ""] {
            XCTAssertFalse(SibionicsSensorGeneration.isValidEco2CodeSuffix(code), code)
        }
    }

    func testOnlyTheTransmitterWithTheCodeMatches() {
        XCTAssertTrue(SibionicsSensorGeneration.eco2(advertisedName: "P12345ABC1", matchesCodeSuffix: "ABC1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P12345ABC2", matchesCodeSuffix: "ABC1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P12345ABC6", matchesCodeSuffix: "ABC1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "GS3*-ABC1", matchesCodeSuffix: "ABC1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: nil, matchesCodeSuffix: "ABC1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P12345ABC1", matchesCodeSuffix: "BC1"))
    }

    func testTheConnectionCodeIsFoundInAScan() {
        // The QR on the transmitter: the code alone.
        XCTAssertEqual(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "P12345ABC1"), "P12345ABC1")
        // Wrapped in something longer, and in lower case.
        XCTAssertEqual(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "https://x.example/?c=p12345abc1&v=2"), "P12345ABC1")
        XCTAssertNil(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "(01)06972831641414(21)2FNN4KKV1DG74N"))
        XCTAssertNil(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "ABC1"))
    }

    func testAScannedCodeMatchesOnlyItsOwnName() {
        XCTAssertTrue(SibionicsSensorGeneration.eco2(advertisedName: "P12345ABC1", matchesCode: "P12345ABC1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P99999ABC1", matchesCode: "P12345ABC1"))
        XCTAssertTrue(SibionicsSensorGeneration.eco2(advertisedName: "P99999ABC1", matchesCode: "ABC1"))
        XCTAssertTrue(SibionicsSensorGeneration.isValidEco2Code("P12345ABC1"))
        XCTAssertTrue(SibionicsSensorGeneration.isValidEco2Code("ABC1"))
        XCTAssertFalse(SibionicsSensorGeneration.isValidEco2Code("P12345"))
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
