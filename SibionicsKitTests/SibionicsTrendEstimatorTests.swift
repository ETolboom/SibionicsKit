@testable import SibionicsKit
import XCTest

final class SibionicsTrendEstimatorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_764_756_000)

    /// One reading a minute, oldest first, the last one being the newest.
    private func estimate(_ values: [Double], step: TimeInterval = 60) -> SibionicsTrendEstimator.Estimate? {
        let points = values.enumerated().map { (date: t0.addingTimeInterval(Double($0.offset) * step), mgdl: $0.element) }
        return SibionicsTrendEstimator.estimate(newest: points.last!, earlier: points.dropLast().reversed())
    }

    func testFlatIsStable() {
        XCTAssertEqual(estimate([115, 115, 115, 115, 115, 115])?.trend, .stable)
        XCTAssertEqual(estimate([115, 115, 115, 115, 115, 115])?.rateMgDLPerMinute, 0)
    }

    /// 0.1 mmol/L steps (1.8 mg/dL) every other minute: 0.9 mg/dL/min, flat.
    func testWireQuantisationDoesNotFlicker() {
        XCTAssertEqual(estimate([115, 115, 117, 117, 119, 119])?.trend, .stable)
    }

    /// 2026-12-03 12:45 to 12:50 from the phone log: 7.6 to 8.5 mmol/L.
    func testRiseFromTheLog() {
        let e = estimate([137, 141, 144, 148, 151, 153])
        XCTAssertEqual(e?.trend, .risingQuickly)
        XCTAssertEqual(e?.rateMgDLPerMinute, 3.3)
    }

    func testCuts() {
        XCTAssertEqual(estimate([100, 101.5, 103, 104.5, 106, 107.5])?.trend, .rising)
        XCTAssertEqual(estimate([100, 98.5, 97, 95.5, 94, 92.5])?.trend, .falling)
        XCTAssertEqual(estimate([100, 97, 94, 91, 88, 85])?.trend, .fallingQuickly)
        XCTAssertEqual(SibionicsTrendEstimator.classify(rate: 0.9), .stable)
        XCTAssertEqual(SibionicsTrendEstimator.classify(rate: -0.9), .stable)
        XCTAssertEqual(SibionicsTrendEstimator.classify(rate: 1), .rising)
        XCTAssertEqual(SibionicsTrendEstimator.classify(rate: -1), .falling)
        XCTAssertEqual(SibionicsTrendEstimator.classify(rate: 2), .risingQuickly)
        XCTAssertEqual(SibionicsTrendEstimator.classify(rate: -2), .fallingQuickly)
    }

    func testTooFewReadingsGiveNoTrend() {
        XCTAssertNil(estimate([115]))
        XCTAssertNil(estimate([115, 120, 125]))
    }

    /// Readings 10 minutes apart: none falls in the window.
    func testAGapGivesNoTrend() {
        XCTAssertNil(estimate([100, 110, 120, 130], step: 600))
    }

    func testOlderReadingsAreIgnored() {
        var points = (0 ..< 6).map { (date: t0.addingTimeInterval(Double($0) * 60), mgdl: 120.0) }
        // A steep fall long before the window must not tilt the slope.
        points.insert((date: t0.addingTimeInterval(-1200), mgdl: 200), at: 0)
        let e = SibionicsTrendEstimator.estimate(newest: points.last!, earlier: points.dropLast())
        XCTAssertEqual(e?.trend, .stable)
        XCTAssertEqual(e?.rateMgDLPerMinute, 0)
    }

    func testRepeatedTimesCountOnce() {
        let newest = (date: t0.addingTimeInterval(300), mgdl: 120.0)
        let repeated = Array(repeating: (date: t0.addingTimeInterval(240), mgdl: 118.0), count: 5)
        XCTAssertNil(SibionicsTrendEstimator.estimate(newest: newest, earlier: repeated + [newest]))
    }
}
