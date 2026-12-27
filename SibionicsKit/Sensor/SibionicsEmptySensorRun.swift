import Foundation

/// Spots a GS1 Eco sensor that has come off: the transmitter keeps sending
/// 0.1 mmol/L every minute, and nothing in the records says why.
///
/// Keeps the indices of the last few records at 0.1. The sensor counts as
/// failed when a live record and the four records right before it are all at
/// 0.1. Working from the indices, not a counter, means a record sent again
/// changes nothing, and any other record breaks the run by its index being
/// absent.
///
/// A record from history fills a gap a dropped link left, but never decides on
/// its own: a run in the past, before readings came back, says nothing about
/// the sensor now.
public struct SibionicsEmptySensorRun: Equatable, Sendable {
    /// Records in a row at 0.1 mmol/L that mean the sensor has failed.
    public static let failedAfter = 5
    /// 0.1 mmol/L in the wire's own unit, 0.1 mmol/L.
    public static let emptyTenths: UInt16 = 1

    /// Newest last, at most `failedAfter`.
    public private(set) var sequences: [UInt16]

    public init(sequences: [UInt16] = []) {
        self.sequences = Array(Set(sequences).sorted().suffix(Self.failedAfter))
    }

    /// Notes one record; true when it completes a run of `failedAfter`.
    public mutating func note(sequence: UInt16, mmolTenths: UInt16, isHistorical: Bool) -> Bool {
        guard mmolTenths == Self.emptyTenths else { return false }
        var noted = Set(sequences)
        noted.insert(sequence)
        if !isHistorical {
            // The live record is the newest there is.
            noted = noted.filter { $0 <= sequence }
        }
        sequences = Array(noted.sorted().suffix(Self.failedAfter))
        guard !isHistorical, sequences.count == Self.failedAfter, let first = sequences.first else { return false }
        return Int(sequence) - Int(first) == Self.failedAfter - 1
    }
}
