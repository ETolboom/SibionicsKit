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
        batteryLow: Bool = false
    ) -> Set<SibionicsAlert> {
        SibionicsAlertEvaluator.dueAlerts(
            sensorPaired: paired,
            latestReadingAt: lastReadingAge.map { now.addingTimeInterval(-$0) },
            reportedFault: fault,
            expired: expired,
            launchedAt: sinceLaunch.map { now.addingTimeInterval(-$0) },
            transmitterBatteryLow: batteryLow,
            now: now
        )
    }

    func testALowTransmitterBatteryRaisesItsOwnAlert() {
        XCTAssertEqual(due(batteryLow: false), [])
        XCTAssertEqual(due(batteryLow: true), [.transmitterBatteryLow])
        XCTAssertEqual(due(paired: false, batteryLow: true), [], "no sensor, no alerts")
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

    /// Once low, the flag holds through the daily swing of 2A19 and clears on
    /// confirmed reads that look like a new battery (a swap keeps the
    /// transmitter's identifier, so the level is all that shows it).
    func testTheLowBatteryFlagLatches() {
        func reads(_ percents: [Int]) -> [(at: Date, percent: Int)] {
            percents.enumerated().map { index, percent in
                (at: now.addingTimeInterval(-Double(percents.count - 1 - index) * 15 * 60), percent: percent)
            }
        }
        let latched = SibionicsTransmitterBattery.latched
        // Not low: an hour at or below the cut sets it; a dip does not.
        XCTAssertEqual(latched(false, reads([25, 24, 23, 25]), now, 3600, 3), true)
        XCTAssertNil(latched(false, reads([30, 22, 24, 25]), now, 3600, 3))
        XCTAssertNil(latched(false, reads([20, 20]), now, 3600, 3), "too few reads")
        // Low: the next day's peak of a dying battery (25 + the week's
        // largest rise, 26) keeps it.
        XCTAssertNil(latched(true, reads([36, 45, 51]), now, 3600, 3))
        XCTAssertNil(latched(true, reads([59]), now, 3600, 3))
        // Low: one high read is not enough; a second one confirms it.
        XCTAssertNil(latched(true, reads([24, 23, 95]), now, 3600, 3))
        XCTAssertNil(latched(true, reads([95]), now, 3600, 3))
        XCTAssertEqual(latched(true, reads([24, 95, 94]), now, 3600, 3), false)
        XCTAssertEqual(latched(true, reads([60, 60]), now, 3600, 3), false)
        // A low read in between starts the wait again.
        XCTAssertNil(latched(true, reads([95, 24]), now, 3600, 3))
        XCTAssertNil(latched(true, reads([95, 24, 95]), now, 3600, 3))
    }

    /// 2026-12-20, battery untouched: a reconnect read a false 100 seconds
    /// after a 25, twice, and each withdrew the warning for an hour.
    func testAFalse100AfterAReconnectKeepsTheLowBatteryFlag() {
        let latched = SibionicsTransmitterBattery.latched
        for (gap, next) in [(9.0, 25), (19.0, 24)] {
            let high = now.addingTimeInterval(gap)
            var reads = [(at: now, percent: 25), (at: high, percent: 100)]
            XCTAssertNil(latched(true, reads, high, 3600, 3))
            // Another reconnect seconds later proves nothing either.
            let again = high.addingTimeInterval(10)
            XCTAssertNil(latched(true, reads + [(at: again, percent: 100)], again, 3600, 3))
            // The confirming read is due at three minutes, not before.
            XCTAssertFalse(SibionicsTransmitterBattery.recoveryCheckDue(reads, now: high.addingTimeInterval(179)))
            let check = high.addingTimeInterval(180)
            XCTAssertTrue(SibionicsTransmitterBattery.recoveryCheckDue(reads, now: check))
            // A new battery still reads high then, and clears the flag.
            XCTAssertEqual(latched(true, reads + [(at: check, percent: 98)], check, 3600, 3), false)
            // The old one is back at its real level: still low, wait over.
            reads.append((at: check, percent: next))
            XCTAssertNil(latched(true, reads, check, 3600, 3))
            XCTAssertFalse(SibionicsTransmitterBattery.recoveryCheckDue(reads, now: check))
        }
    }

    /// A false 100 before the warning is up does not hold it back either.
    func testAFalse100DoesNotDelayTheLowBatteryAlert() {
        func reads(_ list: [(Double, Int)]) -> [(at: Date, percent: Int)] {
            list.map { (at: now.addingTimeInterval(-$0.0 * 60), percent: $0.1) }
        }
        let latched = SibionicsTransmitterBattery.latched
        let spike = reads([(48, 25), (33, 25), (18, 25), (17.8, 100), (14.8, 25), (0, 25)])
        XCTAssertEqual(SibionicsTransmitterBattery.sustained(spike, now: now), 25)
        XCTAssertEqual(latched(false, spike, now, 3600, 3), true)
        // Two false reads seconds apart are still one false run.
        let double = reads([(45, 25), (30, 25), (15.2, 100), (15, 100), (0, 24)])
        XCTAssertEqual(latched(false, double, now, 3600, 3), true)
        // The false read is not one of the three reads the alert needs.
        XCTAssertNil(latched(false, reads([(30, 25), (15, 100), (0, 25)]), now, 3600, 3))
        // Still the newest: it may be a new battery, so nothing is raised.
        let newest = reads([(45, 25), (30, 25), (15, 25), (0, 100)])
        XCTAssertNil(latched(false, newest, now, 3600, 3))
        // High reads that held are real and count.
        let held = reads([(45, 70), (30, 70), (20, 25), (10, 25), (0, 25)])
        XCTAssertEqual(SibionicsTransmitterBattery.sustained(held, now: now), 70)
        // One confirming read per run, so a healthy battery is not read every minute.
        XCTAssertTrue(SibionicsTransmitterBattery.recoveryCheckDue(reads([(3, 90)]), now: now))
        XCTAssertFalse(SibionicsTransmitterBattery.recoveryCheckDue(reads([(8, 90), (5, 90)]), now: now))
    }

    /// A flat battery is often why the readings stopped: both are said.
    func testALowBatteryDoesNotHideSignalLoss() {
        XCTAssertEqual(due(lastReadingAge: 30 * 60, batteryLow: true), [.signalLoss, .transmitterBatteryLow])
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
