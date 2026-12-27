@testable import SibionicsKit
import XCTest

/// A GS1 Eco sensor that has come off reads 0.1 mmol/L every minute. All values
/// here are made up.
final class SibionicsEmptySensorRunTests: XCTestCase {
    private typealias Record = (sequence: UInt16, tenths: UInt16, historical: Bool)
    private let normal: UInt16 = 60

    /// Feeds records in order; returns the sequences that completed a run.
    private func failures(
        _ records: [Record],
        in run: inout SibionicsEmptySensorRun
    ) -> [UInt16] {
        records.filter { run.note(sequence: $0.sequence, mmolTenths: $0.tenths, isHistorical: $0.historical) }
            .map(\.sequence)
    }

    private func live(_ sequences: ClosedRange<UInt16>, _ tenths: UInt16 = 1) -> [Record] {
        sequences.map { (sequence: $0, tenths: tenths, historical: false) }
    }

    private func history(_ sequences: ClosedRange<UInt16>, _ tenths: UInt16 = 1) -> [Record] {
        sequences.map { (sequence: $0, tenths: tenths, historical: true) }
    }

    func testFourInARowIsNotAFailure() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(live(100 ... 103), in: &run), [])
    }

    func testTheFifthInARowIs() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(live(100 ... 104), in: &run), [104])
    }

    func testANormalReadingStartsTheCountAgain() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(live(100 ... 103) + live(104 ... 104, normal) + live(105 ... 108), in: &run), [])
        XCTAssertEqual(failures(live(109 ... 109), in: &run), [109])
    }

    func testOnlyZeroPointOneCounts() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(live(100 ... 110, 2) + live(111 ... 120, 0), in: &run), [])
    }

    func testARepeatedRecordCountsOnce() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(live(100 ... 103) + live(103 ... 103) + history(100 ... 103), in: &run), [])
        XCTAssertEqual(failures(live(104 ... 104), in: &run), [104])
    }

    func testHistoryFillsAGapButDoesNotDecide() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(live(100 ... 101) + history(102 ... 110), in: &run), [])
        XCTAssertEqual(failures(live(111 ... 111), in: &run), [111])
    }

    func testAPastRunInHistoryIsNotAFailureNow() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(history(100 ... 160) + history(161 ... 170, normal) + live(171 ... 171), in: &run), [])
    }

    /// The missing records could have been normal, so they break the run.
    func testAGapThatWasNeverFilledIsNotInARow() {
        var run = SibionicsEmptySensorRun()
        XCTAssertEqual(failures(live(100 ... 102) + live(110 ... 113), in: &run), [])
        XCTAssertEqual(failures(live(114 ... 114), in: &run), [114])
    }

    func testANewSessionCountingFromOneIsNotHeldBackByOldIndices() {
        var run = SibionicsEmptySensorRun(sequences: [9000, 9001, 9002, 9003])
        XCTAssertEqual(failures(live(60 ... 64), in: &run), [64])
    }
}
