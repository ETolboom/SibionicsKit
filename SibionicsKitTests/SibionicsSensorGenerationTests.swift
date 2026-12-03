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
        XCTAssertEqual(SibionicsSensorGeneration.normalizedEco2CodeSuffix("mzr1"), "MZR1")
        XCTAssertEqual(SibionicsSensorGeneration.normalizedEco2CodeSuffix(" m-z r1x"), "MZR1")
        XCTAssertEqual(SibionicsSensorGeneration.normalizedEco2CodeSuffix("é9"), "9")
    }

    func testACodeSuffixIsThreeCapitalsAndADigit() {
        XCTAssertTrue(SibionicsSensorGeneration.isValidEco2CodeSuffix("MZR1"))
        for code in ["MZR", "MZR12", "MZRA", "1ZR1", "mzr1", ""] {
            XCTAssertFalse(SibionicsSensorGeneration.isValidEco2CodeSuffix(code), code)
        }
    }

    func testOnlyTheTransmitterWithTheCodeMatches() {
        XCTAssertTrue(SibionicsSensorGeneration.eco2(advertisedName: "P12345MZR1", matchesCodeSuffix: "MZR1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P12345MZR2", matchesCodeSuffix: "MZR1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P12345ABC6", matchesCodeSuffix: "MZR1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "GS3*-MZR1", matchesCodeSuffix: "MZR1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: nil, matchesCodeSuffix: "MZR1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P12345MZR1", matchesCodeSuffix: "ZR1"))
    }

    func testTheConnectionCodeIsFoundInAScan() {
        // The QR on the transmitter: the code alone.
        XCTAssertEqual(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "P12345MZR1"), "P12345MZR1")
        // Wrapped in something longer, and in lower case.
        XCTAssertEqual(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "https://x.example/?c=p12345mzr1&v=2"), "P12345MZR1")
        XCTAssertNil(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "(01)06972831641414(21)2FNN4KKV1DG74N"))
        XCTAssertNil(SibionicsSensorGeneration.eco2ConnectionCode(inScanned: "MZR1"))
    }

    func testAScannedCodeMatchesOnlyItsOwnName() {
        XCTAssertTrue(SibionicsSensorGeneration.eco2(advertisedName: "P12345MZR1", matchesCode: "P12345MZR1"))
        XCTAssertFalse(SibionicsSensorGeneration.eco2(advertisedName: "P99999MZR1", matchesCode: "P12345MZR1"))
        XCTAssertTrue(SibionicsSensorGeneration.eco2(advertisedName: "P99999MZR1", matchesCode: "MZR1"))
        XCTAssertTrue(SibionicsSensorGeneration.isValidEco2Code("P12345MZR1"))
        XCTAssertTrue(SibionicsSensorGeneration.isValidEco2Code("MZR1"))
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
