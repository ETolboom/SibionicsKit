import Foundation

/// One sensor this install has paired with.
public struct SibionicsSensorRecord: Equatable, Sendable, RawRepresentable, Identifiable {
    public typealias RawValue = [String: Any]

    public var deviceInfo: SibionicsDeviceInfo
    /// iOS's stable handle for the peripheral. Persisted so a reconnect never
    /// needs to scan.
    public var peripheralID: UUID?
    /// Written by us at activation and never correctable afterwards.
    public var activatedAt: Date?
    /// Product serial (`F0 0E`), shown in settings and matched against an
    /// applicator tag when one was scanned.
    public var serial: String?
    /// The exact 16 bytes last used in the auth frame, so a future app generation
    /// with a different registration string doesn't silently break old sensors.
    public var registrationKey: Data
    /// When this app paired it. A re-pair of the same sensor keeps the first.
    public var pairedAt: Date?
    /// When it stopped being the active sensor, and why. `nil` while active,
    /// and on records saved before this was kept.
    public var endedAt: Date?
    public var endReason: EndReason?

    /// How a sensor stopped being the active one.
    public enum EndReason: String, Sendable {
        /// A different sensor was paired.
        case replaced
        /// Ended in settings before its wear was up.
        case ended
        /// The driver had marked it failed.
        case failed
        /// Ended after its wear was up.
        case sessionEnded
    }

    public var id: String { deviceInfo.mac }

    public init(
        deviceInfo: SibionicsDeviceInfo,
        peripheralID: UUID? = nil,
        activatedAt: Date? = nil,
        serial: String? = nil,
        registrationKey: Data = SibionicsRegistrationKey.default,
        pairedAt: Date? = nil
    ) {
        self.deviceInfo = deviceInfo
        self.peripheralID = peripheralID
        self.activatedAt = activatedAt
        self.serial = serial
        self.registrationKey = registrationKey
        self.pairedAt = pairedAt
    }

    public init?(rawValue: RawValue) {
        guard let infoRaw = rawValue["deviceInfo"] as? [String: Any],
              let info = SibionicsDeviceInfo(rawValue: infoRaw) else { return nil }
        deviceInfo = info
        peripheralID = (rawValue["peripheralID"] as? String).flatMap(UUID.init(uuidString:))
        activatedAt = rawValue["activatedAt"] as? Date
        serial = rawValue["serial"] as? String
        registrationKey = (rawValue["registrationKey"] as? Data) ?? SibionicsRegistrationKey.default
        pairedAt = rawValue["pairedAt"] as? Date
        endedAt = rawValue["endedAt"] as? Date
        endReason = (rawValue["endReason"] as? String).flatMap(EndReason.init(rawValue:))
    }

    public var rawValue: RawValue {
        var raw: RawValue = [
            "deviceInfo": deviceInfo.rawValue,
            "registrationKey": registrationKey
        ]
        raw["peripheralID"] = peripheralID?.uuidString
        raw["activatedAt"] = activatedAt
        raw["serial"] = serial
        raw["pairedAt"] = pairedAt
        raw["endedAt"] = endedAt
        raw["endReason"] = endReason?.rawValue
        return raw
    }
}

/// The active sensor and the one sensor before it, persisted in `CGMManagerState`.
public struct SibionicsSensorStore: Equatable, Sendable, RawRepresentable {
    public typealias RawValue = [String: Any]

    public private(set) var active: SibionicsSensorRecord?
    /// The one sensor before the active one, for the Previous Sensor page. It
    /// outlives the pairing that replaced it, so ending a sensor and pairing
    /// the same one again still shows the ended session.
    public private(set) var previous: SibionicsSensorRecord?

    public var activeMAC: String? { active?.deviceInfo.mac }

    public init() {}

    /// Makes `record` the active sensor. A different sensor that was active
    /// becomes `previous`, marked replaced. When nothing was active, `previous`
    /// is left untouched. Pairing the sensor that is already `previous` keeps
    /// its first pairing date and leaves the new active record unended.
    public mutating func adopt(_ record: SibionicsSensorRecord, at now: Date = Date()) {
        var record = record
        let prior = active
        let earlierPrevious = previous
        if let current = prior, current.id != record.id {
            var ended = current
            ended.endedAt = now
            ended.endReason = .replaced
            previous = ended
        }
        if let earlier = prior, earlier.id == record.id {
            record.pairedAt = earlier.pairedAt ?? record.pairedAt
        } else if let earlier = earlierPrevious, earlier.id == record.id {
            record.pairedAt = earlier.pairedAt ?? record.pairedAt
        }
        record.endedAt = nil
        record.endReason = nil
        active = record
    }

    public mutating func update(_ body: (inout SibionicsSensorRecord) -> Void) {
        guard var record = active else { return }
        body(&record)
        active = record
    }

    /// Ends the active sensor. It becomes `previous` with when and why.
    public mutating func discardActive(reason: SibionicsSensorRecord.EndReason = .ended, at now: Date = Date()) {
        guard var current = active else { return }
        current.endedAt = now
        current.endReason = reason
        previous = current
        active = nil
    }

    public init?(rawValue: RawValue) {
        if let rawActive = rawValue["active"] as? [String: Any] {
            active = SibionicsSensorRecord(rawValue: rawActive)
        }
        if let rawPrevious = rawValue["previous"] as? [String: Any] {
            previous = SibionicsSensorRecord(rawValue: rawPrevious)
        } else if let rawHistory = rawValue["history"] as? [[String: Any]] {
            // Legacy state kept a history array instead of one `previous`
            // record. Keep the entry the Previous Sensor page would have shown.
            let records = rawHistory.compactMap(SibionicsSensorRecord.init(rawValue:))
            previous = records.first { $0.id != active?.id } ?? records.first
        }
    }

    public var rawValue: RawValue {
        var raw: RawValue = [:]
        raw["active"] = active?.rawValue
        raw["previous"] = previous?.rawValue
        return raw
    }
}
