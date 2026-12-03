@testable import SibionicsKit
import XCTest

/// What should be raised, and — more importantly — what should not. A driver
/// that alerts when nothing is wrong is worse than one that stays quiet.
final class SibionicsAlertEvaluatorTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func due(
        paired: Bool = true,
        lastReadingAge: TimeInterval? = 60,
        fault: SibionicsSensorFault.Kind? = nil,
        expired: Bool = false,
        sinceLaunch: TimeInterval? = nil,
        battery: Int? = nil
    ) -> Set<SibionicsAlert> {
        SibionicsAlertEvaluator.dueAlerts(
            sensorPaired: paired,
            latestReadingAt: lastReadingAge.map { now.addingTimeInterval(-$0) },
            reportedFault: fault,
            expired: expired,
            launchedAt: sinceLaunch.map { now.addingTimeInterval(-$0) },
            transmitterBatteryPercent: battery,
            now: now
        )
    }

    func testALowTransmitterBatteryRaisesItsOwnAlert() {
        XCTAssertEqual(due(battery: 71), [])
        XCTAssertEqual(due(battery: SibionicsAlertEvaluator.batteryLowAt + 1), [])
        XCTAssertEqual(due(battery: SibionicsAlertEvaluator.batteryLowAt), [.transmitterBatteryLow])
        XCTAssertEqual(due(battery: 5), [.transmitterBatteryLow])
        XCTAssertEqual(due(paired: false, battery: 5), [], "no sensor, no alerts")
    }

    func testTheBatteryReadsHighOrLowAsTheOEMAppDoes() {
        XCTAssertEqual(SibionicsTransmitterBattery.level(percent: 71), .high)
        XCTAssertEqual(SibionicsTransmitterBattery.level(percent: 26), .high)
        XCTAssertEqual(SibionicsTransmitterBattery.level(percent: 25), .low)
        XCTAssertEqual(SibionicsTransmitterBattery.level(percent: 0), .low)
    }

    /// One low read is a voltage dip, not a flat battery: the alert waits for
    /// an hour of them (2A19 swung 51–75 % in a day on a live transmitter).
    func testTheBatteryAlertWaitsForAnHourOfLowReads() {
        func reads(_ percents: [Int], every minutes: Double = 15) -> [(at: Date, percent: Int)] {
            percents.enumerated().map { index, percent in
                (at: now.addingTimeInterval(-Double(percents.count - 1 - index) * minutes * 60), percent: percent)
            }
        }
        // Too few reads to say anything.
        XCTAssertNil(SibionicsTransmitterBattery.sustained(reads([20, 20]), now: now))
        // One dip among higher reads: the hour's highest is not low.
        XCTAssertEqual(SibionicsTransmitterBattery.sustained(reads([40, 22, 38]), now: now), 40)
        // Every read in the hour low: low.
        XCTAssertEqual(SibionicsTransmitterBattery.sustained(reads([24, 22, 23, 25]), now: now), 25)
        // Reads older than the hour do not count.
        XCTAssertNil(SibionicsTransmitterBattery.sustained(reads([90, 20, 20], every: 40), now: now))

        // The settings row follows the same rule: no reads, nothing shown; a
        // single low read still shows High; an hour of low reads shows Low.
        XCTAssertNil(SibionicsTransmitterBattery.shown([], now: now))
        XCTAssertEqual(SibionicsTransmitterBattery.shown(reads([20]), now: now), .high)
        XCTAssertEqual(SibionicsTransmitterBattery.shown(reads([40, 22, 38]), now: now), .high)
        XCTAssertEqual(SibionicsTransmitterBattery.shown(reads([24, 22, 23, 25]), now: now), .low)
    }

    /// A flat battery is often why the readings stopped: both are said.
    func testALowBatteryDoesNotHideSignalLoss() {
        XCTAssertEqual(due(lastReadingAge: 30 * 60, battery: 5), [.signalLoss, .transmitterBatteryLow])
    }

    /// After a long quit the last reading is hours old; signal loss waits for
    /// the first reconnect instead of flashing at launch.
    func testSignalLossWaitsOutTheLaunchGrace() {
        XCTAssertEqual(due(lastReadingAge: 9 * 3600, sinceLaunch: 2), [])
        XCTAssertEqual(due(lastReadingAge: 9 * 3600, sinceLaunch: 2 * 60 - 1), [])
        XCTAssertEqual(due(lastReadingAge: 9 * 3600, sinceLaunch: 2 * 60), [.signalLoss])
    }

    /// The grace is only for signal loss: a dead or expired sensor is known
    /// without a connection.
    func testLaunchGraceDoesNotDelayFailedOrExpired() {
        XCTAssertEqual(due(fault: .signalImplausible, sinceLaunch: 2), [.sensorFailed])
        XCTAssertEqual(due(expired: true, sinceLaunch: 2), [.sensorExpired])
    }

    func testQuietWhenEverythingIsFine() {
        XCTAssertEqual(due(), [])
    }

    func testNothingIsRaisedWithoutASensor() {
        XCTAssertEqual(due(paired: false, lastReadingAge: 7200, fault: .signalImplausible, expired: true), [])
    }

    func testSignalLossOnlyAfterTheThreshold() {
        XCTAssertEqual(due(lastReadingAge: 20 * 60 - 1), [])
        XCTAssertEqual(due(lastReadingAge: 20 * 60), [.signalLoss])
    }

    /// Before the first reading there is nothing to have lost.
    func testNoReadingYetIsNotSignalLoss() {
        XCTAssertEqual(due(lastReadingAge: nil), [])
    }

    func testFaultRaisesSensorFailed() {
        XCTAssertEqual(due(fault: .signalImplausible), [.sensorFailed])
    }

    func testExpiryRaisesSensorExpired() {
        XCTAssertEqual(due(expired: true), [.sensorExpired])
    }

    /// The same event, not three of them: a failed or expired sensor goes quiet
    /// as a consequence, and a second "no readings" alert adds nothing.
    func testSignalLossIsSuppressedWhenTheSensorIsAlreadyGone() {
        XCTAssertEqual(due(lastReadingAge: 3600, fault: .signalImplausible), [.sensorFailed])
        XCTAssertEqual(due(lastReadingAge: 3600, expired: true), [.sensorExpired])
    }

    func testAlertIdentifiersAreStable() {
        // The host reconciles by identifier, so these must not drift.
        XCTAssertEqual(SibionicsAlert.signalLoss.identifier, "signalLoss")
        XCTAssertEqual(SibionicsAlert.sensorFailed.identifier, "sensorFailed")
        XCTAssertEqual(SibionicsAlert.sensorExpired.identifier, "sensorExpired")
        XCTAssertEqual(Set(SibionicsAlert.allCases).count, SibionicsAlert.allCases.count)
    }
}
