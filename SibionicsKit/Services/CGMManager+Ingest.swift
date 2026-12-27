import Foundation
@preconcurrency import LoopKit

/// Readings from the engine into LoopKit.
///
/// The engine has already decided everything about a reading that every app
/// would decide the same way: its time, mg/dL value, trend, and whether it is
/// usable (`quality`: warm-up, past wear, implausible, flagged, sensor failed).
/// What is left is Trio/Loop policy: the 5-minute grid, the sync identifier,
/// batching backfill, and the manager's own state.
extension SibionicsCGMManager {
    /// Loop consumes a 5-minute cadence; which records qualify is decided by
    /// the sensor's own index, so live and backfilled readings share one grid.
    static let forwardGridStep: UInt16 = 5
    static func isOnForwardGrid(sequence: UInt16) -> Bool { sequence % forwardGridStep == 0 }

    /// `cgm_shared::Quality` bits (`FfiReading.quality`).
    enum Quality {
        static let warmup: UInt8 = 1 << 0
        static let expired: UInt8 = 1 << 1
        static let implausible: UInt8 = 1 << 2
        static let deviceFlagged: UInt8 = 1 << 3
        static let sensorFailed: UInt8 = 1 << 4
    }

    static func trend(_ trend: FfiTrend?) -> GlucoseSample.Trend {
        switch trend {
        case .fallingQuickly?: return .fallingQuickly
        case .falling?: return .falling
        case .stable?: return .stable
        case .rising?: return .rising
        case .risingQuickly?: return .risingQuickly
        case nil: return .notDetermined
        }
    }

    static func skipReason(quality: UInt8) -> String? {
        if quality & Quality.sensorFailed != 0 { return "Sensor failed" }
        if quality & Quality.implausible != 0 { return "Implausible data streak" }
        if quality & Quality.warmup != 0 { return "Warm-up" }
        if quality & Quality.expired != 0 { return "Past wear" }
        if quality & Quality.deviceFlagged != 0 { return "Flagged by the sensor" }
        return nil
    }

    /// How far back history is forwarded (GS1 Eco).
    static let historyHorizon: TimeInterval = 24 * 60 * 60

    @MainActor func ingest(_ reading: FfiReading) {
        let sequence = UInt16(clamping: reading.sequence)
        if state.noSession { noteSession(running: true) }
        let watermarkBefore = state.lastIngestedSequence
        // Every index counts toward the watermark, including the four in five
        // that carry no value (`0xFF01`), so they are not asked for again.
        noteRecordSeen(sequence, isHistorical: reading.historical)
        if state.sensorNeedsReplacement {
            logger.debug("sensor marked for replacement; dropping seq=\(sequence)")
            return
        }
        guard let mgdl = reading.mgdl else { return }

        // A GS1-ECO2 replays its backlog on every reconnect. The watermark
        // already counted these live records; one at or below it is a resend,
        // and the sync identifier would drop it downstream anyway.
        if state.generation == .eco2, !reading.historical, sequence <= (watermarkBefore ?? 0) {
            logGlucose(reading, date: Date(timeIntervalSince1970: TimeInterval(reading.timeMs) / 1000), decision: "dropped: below the watermark")
            return
        }

        let date = Date(timeIntervalSince1970: TimeInterval(reading.timeMs) / 1000)
        // History older than a day is not forwarded. Pairing a GS1 Eco
        // transmitter mid-session sweeps its whole backlog (up to 20,160
        // records); a day is all Trio uses.
        if state.generation == .eco2, reading.historical,
           date < Date().addingTimeInterval(-Self.historyHorizon)
        {
            olderHistorySkipped += 1
            if olderHistorySkipped == 1 || olderHistorySkipped % 1000 == 0 {
                logger.debug("history older than 24 h not forwarded: \(olderHistorySkipped) so far (seq=\(sequence))")
            }
            return
        }
        let value = Double(mgdl)
        var trend = Self.trend(reading.trend)
        var rate = reading.rateDeciMgdlPerMin.map { Double($0) / 10 }
        // A GS1 Eco sends no trend; derive one from its one-minute readings.
        var derivedTrend: SibionicsTrendEstimator.Estimate?
        if reading.trend == nil, state.generation == .eco2 {
            derivedTrend = SibionicsTrendEstimator.estimate(
                newest: (date: date, mgdl: value),
                earlier: recentSamples.map { (date: $0.date, mgdl: $0.valueMgDL) }
            )
            if let derivedTrend {
                trend = derivedTrend.trend
                rate = derivedTrend.rateMgDLPerMinute
            }
        }

        // The sensor sends its latest record again when another app (the
        // official one) connects, and once more on every reconnect. The same
        // record has the same time, so a time already forwarded is a resend.
        if alreadyForwarded(date, sequence: sequence) {
            logGlucose(reading, date: date, decision: "dropped: already forwarded")
            return
        }
        let sample = GlucoseSample(
            date: date,
            valueMgDL: value,
            trend: trend,
            rateOfChangeMgDLPerMinute: rate,
            sequence: sequence,
            rawDisplayMgDL: value,
            elapsedSeconds: state.activatedAt.map { date.timeIntervalSince($0) },
            source: reading.historical ? .historicalBackfill : .realtime
        )
        let outsideWear = reading.quality & (Quality.warmup | Quality.expired) != 0
        if !outsideWear { recordSample(sample) }

        var updated = state
        if !reading.historical, sequence >= (updated.lastIngestedSequence ?? 0) {
            updated.latestReadingTimestamp = Date()
            updated.lastIngestedSequence = sequence
        }
        setState(updated)

        if let reason = Self.skipReason(quality: reading.quality) {
            if reading.quality & Quality.implausible != 0 {
                // A GS1 Eco flags only the empty-sensor floor (below 1.0 mmol/L,
                // research §13): no sensor current, most often a sensor that
                // is not snapped in.
                updateStatusDetail(state.generation == .eco2
                    ? LocalizedString(
                        "No sensor signal, readings paused. Check that the transmitter is snapped onto the sensor.",
                        comment: "Status: GS1 Eco reading at the empty-sensor floor"
                    )
                    : LocalizedString(
                        "Sensor data looks wrong, readings paused — if this persists, replace the sensor",
                        comment: "Status: implausible streak"
                    ))
            }
            if !outsideWear {
                recordForwardingOutcome(forSequence: sequence, wasForwarded: false, skipReason: reason)
            }
            logGlucose(reading, date: date, decision: "not forwarded: \(reason)", derived: derivedTrend)
            noteEmptySensor(reading, sequence: sequence)
            return
        }
        guard Self.isOnForwardGrid(sequence: sequence) else {
            recordForwardingOutcome(forSequence: sequence, wasForwarded: false, skipReason: "Off the 5-min grid")
            logGlucose(reading, date: date, decision: "not forwarded: off the 5-min grid", derived: derivedTrend)
            return
        }

        let newSample = NewGlucoseSample(
            date: date,
            quantity: LoopQuantity(unit: .milligramsPerDeciliter, doubleValue: value),
            condition: nil,
            trend: SibionicsGlucoseDisplay.mapTrend(trend),
            trendRate: sample.rateOfChangeMgDLPerMinute.map {
                LoopQuantity(unit: .milligramsPerDeciliterPerMinute, doubleValue: $0)
            },
            isDisplayOnly: false,
            wasUserEntered: false,
            // Unchanged from the Swift driver, so Trio deduplicates across the switch.
            syncIdentifier: "sibionics-\(state.mac ?? "unknown")-\(sequence)",
            syncVersion: 1,
            device: device
        )

        logGlucose(reading, date: date, decision: "forwarded", derived: derivedTrend)
        var stamped = state
        stamped.noteForwarded(sequence)
        if !reading.historical {
            stamped.latestSample = sample.withForwardingOutcome(wasForwarded: true, skipReason: nil)
        }
        setState(stamped)
        recordForwardingOutcome(forSequence: sequence, wasForwarded: true, skipReason: nil)

        if reading.historical {
            pendingBackfillSamples.append(newSample)
        } else {
            flushPendingBackfill()
            delegateQueue?.async { [weak self] in
                guard let self else { return }
                self.cgmManagerDelegate?.cgmManager(self, hasNew: .newData([newSample]))
            }
        }
        updateStatusDetail(nil)
    }

    /// A GS1 Eco whose sensor has come off reads 0.1 mmol/L every minute. Five
    /// in a row mark the sensor as failed; only a new session clears that.
    @MainActor func noteEmptySensor(_ reading: FfiReading, sequence: UInt16) {
        guard state.generation == .eco2, let mgdl = reading.mgdl else { return }
        var run = state.emptySensorRun
        let failed = run.note(
            sequence: sequence,
            mmolTenths: Self.eco2Tenths(mgdl: mgdl),
            isHistorical: reading.historical
        )
        if run != state.emptySensorRun {
            var updated = state
            updated.emptySensorRun = run
            setState(updated)
        }
        guard failed else { return }
        markSensorFailed(SibionicsSensorFault(kind: .signalImplausible))
    }

    @MainActor func flushPendingBackfill() {
        guard !pendingBackfillSamples.isEmpty else { return }
        let batch = pendingBackfillSamples
        pendingBackfillSamples.removeAll()
        logger.debug("flushing \(batch.count) backfilled sample(s) in one batch")
        delegateQueue?.async { [weak self] in
            guard let self else { return }
            self.cgmManagerDelegate?.cgmManager(self, hasNew: .newData(batch))
        }
    }

    /// Fetches what the sensor holds after `after`. One request at a time: a
    /// second would interleave two batches on the shared notify characteristic.
    @MainActor func backfill(after: UInt16?) {
        guard let after, pendingBackfillFrom == nil else { return }
        pendingBackfillFrom = after &+ 1
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.pendingBackfillFrom = nil }
            do {
                let outcome = try await self.run(.readReadings(after: UInt32(after)))
                guard case let .completed(.readings(readings)) = outcome else {
                    self.logger.debug("backfill: \(Self.describe(outcome))")
                    if case .refused(.notRunning) = outcome {
                        self.noteSession(running: false)
                    }
                    return
                }
                // A GS1-ECO2 engine already sent every record of the batch as
                // a `Reading` event, which `handle` ingested; its outcome repeats
                // them. Ingesting them again forwarded one reading twice
                // (2026-12-02 00:09). A GS3 engine sends history only here.
                if self.state.generation != .eco2 {
                    for reading in readings { self.ingest(reading) }
                }
                self.flushPendingBackfill()
            } catch {
                self.logger.debug("backfill failed: \(error)")
            }
        }
    }

    /// Checks the in-memory samples (up to 100), not the 12 persisted in
    /// `state`: a 16-record backfill pushes its oldest out of those 12, and
    /// that is how one reading was forwarded twice on 2026-12-02. After a
    /// relaunch the in-memory list is those 12 again, so the persisted indices
    /// of the last day's forwarded readings are checked too (2026-12-03 11:37).
    @MainActor func alreadyForwarded(_ date: Date, sequence: UInt16) -> Bool {
        if state.latestSample?.date == date { return true }
        if state.forwardedSequences.contains(sequence) { return true }
        return recentSamples.contains { $0.date == date && $0.wasForwarded }
    }

    // MARK: - Glucose log

    /// Local minute, as the official app's export prints it
    /// (`20-11-2026 11:48 GMT+1`), so the two can be lined up.
    static let glucoseTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    /// The sensor's own value: record bytes 6-7, mmol/L x 10, little-endian
    /// (`cgm-sibionics` `protocol/record.rs`). Diagnostics only.
    static func mmolTenths(raw: Data) -> UInt16? {
        guard raw.count >= 8 else { return nil }
        let bytes = [UInt8](raw)
        let tenths = UInt16(bytes[6]) | UInt16(bytes[7]) << 8
        return tenths < 0xFF00 ? tenths : nil
    }

    /// A GS1-ECO2's value is the wire byte in 0.1 mmol/L, and its mg/dL is that
    /// x 18.0182 rounded, so dividing back recovers it exactly.
    static func eco2Tenths(mgdl: UInt16) -> UInt16 {
        UInt16((Double(mgdl) / 18.0182 * 10).rounded())
    }

    /// One greppable line per reading with a value, whatever happens to it:
    /// `glucose time=… seq=… mmol=… mgdl=… trend=… rate=… q=… src=… -> decision`.
    @MainActor func logGlucose(
        _ reading: FfiReading,
        date: Date,
        decision: String,
        derived: SibionicsTrendEstimator.Estimate? = nil
    ) {
        // The raw layout is a GS3 record's.
        let tenths: UInt16? = state.generation == .gs3
            ? Self.mmolTenths(raw: reading.raw)
            : reading.mgdl.map(Self.eco2Tenths(mgdl:))
        let mmol = tenths.map { "\($0 / 10).\($0 % 10)" } ?? "?"
        let mgdl = reading.mgdl.map(String.init) ?? "none"
        // A derived trend is marked, so it is not mistaken for the sensor's.
        let trend = derived.map { "\($0.trend)(derived)" } ?? reading.trend.map { "\($0)" } ?? "none"
        let rate = derived.map { String(format: "%+.1f", $0.rateMgDLPerMinute) }
            ?? reading.rateDeciMgdlPerMin.map { String(format: "%+.1f", Double($0) / 10) } ?? "none"
        let time = Self.glucoseTimeFormatter.string(from: date)
        let offset = TimeZone.current.secondsFromGMT(for: date) / 3600
        logger.debug(
            "glucose time=\(time) GMT\(offset >= 0 ? "+" : "")\(offset) seq=\(reading.sequence) mmol=\(mmol) "
                + "mgdl=\(mgdl) trend=\(trend) rate=\(rate) q=\(reading.quality) "
                + "src=\(reading.historical ? "history" : "live") -> \(decision)"
        )
    }

    /// Only the live stream moves the watermark; history is always behind it.
    @MainActor func noteRecordSeen(_ index: UInt16, isHistorical: Bool) {
        guard !isHistorical, index > (state.lastIngestedSequence ?? 0) else { return }
        var updated = state
        updated.lastIngestedSequence = index
        setState(updated)
    }
}
