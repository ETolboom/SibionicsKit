// `Services` needs LoopKit, so these run in Xcode only, not under `swift test`.
#if canImport(LoopKit)
@testable import SibionicsKit
import XCTest

/// The same rule through the manager's own `ingest`, up to the lifecycle and
/// the alert. All values here are made up.
@MainActor
final class SibionicsEmptySensorIngestTests: XCTestCase {
    private let empty: UInt16 = 2 // 0.1 mmol/L
    private let normal: UInt16 = 108 // 6.0 mmol/L
    private let start = Date().addingTimeInterval(-24 * 60 * 60)

    private func makeManager(_ generation: SibionicsSensorGeneration = .eco2) -> SibionicsCGMManager {
        let manager = SibionicsCGMManager()
        var state = CGMManagerState()
        state.generation = generation
        state.sensors.adopt(SibionicsSensorRecord(
            deviceInfo: SibionicsDeviceInfo(
                mac: "00:00:00:00:00:00", softwareRevision: "", protocolGeneration: .v3, region: .unknown
            ),
            activatedAt: start
        ))
        manager.setState(state)
        return manager
    }

    private func send(
        _ sequences: ClosedRange<UInt32>, _ mgdl: UInt16, historical: Bool = false, to manager: SibionicsCGMManager
    ) {
        for sequence in sequences {
            let date = start.addingTimeInterval(TimeInterval(sequence) * 60)
            manager.ingest(FfiReading(
                sequence: sequence,
                timeMs: UInt64(date.timeIntervalSince1970 * 1000),
                mgdl: mgdl,
                trend: nil,
                rateDeciMgdlPerMin: nil,
                quality: mgdl < 18 ? SibionicsCGMManager.Quality.implausible : 0,
                historical: historical,
                raw: Data()
            ))
        }
    }

    func testFourInARowLeaveTheSensorRunning() {
        let manager = makeManager()
        send(1430 ... 1433, empty, to: manager)
        XCTAssertNil(manager.state.sensorFault)
        XCTAssertFalse(manager.raisedAlerts.contains(.sensorFailed))
        guard case .active = manager.sensorLifecycle else { return XCTFail("\(manager.sensorLifecycle)") }
    }

    func testFiveInARowFailTheSensorAndRaiseTheAlert() {
        let manager = makeManager()
        send(1430 ... 1434, empty, to: manager)
        XCTAssertEqual(manager.state.sensorFault, .signalImplausible)
        XCTAssertEqual(manager.sensorLifecycle, .failed)
        XCTAssertTrue(manager.raisedAlerts.contains(.sensorFailed))
        XCTAssertTrue(manager.isInoperable)
    }

    func testANormalReadingInBetweenStartsTheCountAgain() {
        let manager = makeManager()
        send(1420 ... 1423, empty, to: manager)
        send(1424 ... 1424, normal, to: manager)
        send(1425 ... 1428, empty, to: manager)
        XCTAssertNil(manager.state.sensorFault)
        send(1429 ... 1429, empty, to: manager)
        XCTAssertEqual(manager.state.sensorFault, .signalImplausible)
    }

    func testARecordSentAgainAfterAReconnectCountsOnce() {
        let manager = makeManager()
        send(1430 ... 1433, empty, to: manager)
        send(1433 ... 1433, empty, to: manager)
        send(1430 ... 1433, empty, historical: true, to: manager)
        XCTAssertNil(manager.state.sensorFault)
        send(1434 ... 1434, empty, to: manager)
        XCTAssertEqual(manager.state.sensorFault, .signalImplausible)
    }

    func testTheCountSurvivesARelaunch() throws {
        let manager = makeManager()
        send(1430 ... 1433, empty, to: manager)
        let restored = try XCTUnwrap(CGMManagerState(rawValue: manager.state.rawValue))
        XCTAssertEqual(restored.emptySensorRun, manager.state.emptySensorRun)
        XCTAssertEqual(restored.emptySensorRun.sequences, [1430, 1431, 1432, 1433])
    }

    func testAGS3IsLeftToItsOwnVerdict() {
        let manager = makeManager(.gs3)
        send(1430 ... 1436, empty, to: manager)
        XCTAssertNil(manager.state.sensorFault)
    }

    /// Pair New Sensor, a new session and pairing another transmitter all go
    /// through `resetSensorSession`.
    func testANewSessionClearsTheFailureAndTheCount() {
        let manager = makeManager()
        send(1430 ... 1434, empty, to: manager)
        var state = manager.state
        state.resetSensorSession()
        manager.setState(state)
        XCTAssertNil(manager.state.sensorFault)
        XCTAssertEqual(manager.state.emptySensorRun, SibionicsEmptySensorRun())
        XCTAssertFalse(manager.raisedAlerts.contains(.sensorFailed))
        send(60 ... 63, empty, to: manager)
        XCTAssertNil(manager.state.sensorFault, "the old session's records do not count")
    }

    /// A failed sensor's session still runs in the transmitter: Pair New
    /// Sensor does not end it, and nothing changes until End Sensor has.
    func testAFailedSensorCannotBeReplacedBeforeItIsEnded() async {
        let manager = makeManager()
        var state = manager.state
        state.sensors.update { $0.peripheralID = UUID() }
        manager.setState(state)
        send(1430 ... 1434, empty, to: manager)
        XCTAssertFalse(manager.state.noSession)
        let before = manager.state
        do {
            try await manager.startNewSensor()
            XCTFail("a session is still running")
        } catch {
            XCTAssertTrue(String(describing: error).contains("End it first"), "\(error)")
        }
        XCTAssertEqual(manager.state, before)
    }

    /// End Sensor stops waiting as soon as the link is down, and the kit then
    /// no longer counts it as up, so the reconnect can check the transmitter.
    func testEndingASessionNotesTheLinkAsDown() async throws {
        let manager = makeManager()
        manager.engineConnected = true
        manager.connectedAt = Date()
        var asked = 0
        let began = Date()
        try await manager.waitForSessionEnd(settle: 0) {
            asked += 1
            return asked > 2
        }
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
        XCTAssertFalse(manager.hasLiveLink)
        XCTAssertNil(manager.connectedAt)
    }

    func testForgettingTheTransmitterFilesTheSensorAsFailed() {
        let manager = makeManager()
        send(1430 ... 1434, empty, to: manager)
        manager.discardSensor()
        XCTAssertNil(manager.state.sensorFault)
        XCTAssertEqual(manager.state.sensors.previous?.endReason, .failed)
    }
}
#endif
