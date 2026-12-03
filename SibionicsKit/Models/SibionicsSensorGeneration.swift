import Foundation

/// Which Sibionics product line a sensor belongs to. Both advertise the same
/// `FF30` service, so the line is told apart by the advertised name, and the
/// choice also picks the driver variant, the pairing path and the readings'
/// shape.
public enum SibionicsSensorGeneration: String, CaseIterable, Sendable, Identifiable {
    /// GS3: NFC applicator tag, account id, trend arrow, battery-less.
    case gs3
    /// GS1 Eco (GS1-ECO2): printed connection code, no NFC, no account, no trend.
    case eco2

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gs3: return "Sibionics GS3"
        case .eco2: return "Sibionics GS1 Eco"
        }
    }

    /// The `variants()` id of the Rust engine for a sensor of this generation.
    /// A GS3 has several, chosen by its registration key; see
    /// `SibionicsCGMManager.variant(for:)`.
    public var engineVariant: String? {
        switch self {
        case .gs3: return nil
        case .eco2: return "eco2"
        }
    }

    /// The sensor sends its own trend. A GS1 Eco's is derived by the kit
    /// (`SibionicsTrendEstimator`).
    public var hasTrend: Bool { self == .gs3 }
    public var usesAccountID: Bool { self == .gs3 }
    public var usesNFC: Bool { self == .gs3 }

    /// A GS1-ECO2 advertises its printed connection code: `P`, five digits,
    /// three upper-case letters and a digit. Anything else on `FF30` is the GS3
    /// line.
    public static func isEco2(advertisedName name: String?) -> Bool {
        guard let name, name.utf8.count == 10 else { return false }
        let bytes = Array(name.utf8)
        func digit(_ b: UInt8) -> Bool { (0x30 ... 0x39).contains(b) }
        func upper(_ b: UInt8) -> Bool { (0x41 ... 0x5A).contains(b) }
        return bytes[0] == UInt8(ascii: "P")
            && bytes[1 ... 5].allSatisfy(digit)
            && bytes[6 ... 8].allSatisfy(upper)
            && digit(bytes[9])
    }

    /// How many characters of the connection code the user types: the last
    /// four (`MZR1` of `P42607MZR1`), as the official app asks for them.
    public static let eco2CodeSuffixLength = 4

    /// What the user typed, reduced to what can be part of a code: letters
    /// upper-cased, anything that is not a letter or digit dropped, at most
    /// four characters.
    public static func normalizedEco2CodeSuffix(_ input: String) -> String {
        String(
            input.uppercased()
                .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
                .prefix(eco2CodeSuffixLength)
        )
    }

    /// A complete suffix in the shape of the name's tail: three capitals and a
    /// digit.
    public static func isValidEco2CodeSuffix(_ code: String) -> Bool {
        isEco2(advertisedName: "P00000" + code)
    }

    /// Whether a transmitter advertising `name` is the one whose printed code
    /// ends in `suffix`. The scan matches on this alone: the name pattern
    /// matches every GS1 Eco in range, and while the official app holds the
    /// user's transmitter it stops advertising, so without the code the one
    /// that answers can be someone else's.
    public static func eco2(advertisedName name: String?, matchesCodeSuffix suffix: String) -> Bool {
        guard let name, isEco2(advertisedName: name), isValidEco2CodeSuffix(suffix) else { return false }
        return name.hasSuffix(suffix)
    }

    /// The full connection code (`P42607MZR1`) in a scanned code's payload.
    /// The QR on the transmitter carries exactly that; the box's code may wrap
    /// it in more, so the code is looked for anywhere in the payload.
    public static func eco2ConnectionCode(inScanned payload: String) -> String? {
        let bytes = Array(payload.uppercased().utf8)
        guard bytes.count >= 10 else { return nil }
        for start in 0 ... bytes.count - 10 {
            let candidate = String(decoding: bytes[start ..< start + 10], as: UTF8.self)
            if isEco2(advertisedName: candidate) { return candidate }
        }
        return nil
    }

    /// Whether a transmitter advertising `name` is the one the user named:
    /// by the full code when it was scanned, by its last four characters when
    /// they were typed.
    public static func eco2(advertisedName name: String?, matchesCode code: String) -> Bool {
        if isEco2(advertisedName: code) { return name == code }
        return eco2(advertisedName: name, matchesCodeSuffix: code)
    }

    /// A code the scan can look for: a full connection code or its last four.
    public static func isValidEco2Code(_ code: String) -> Bool {
        isEco2(advertisedName: code) || isValidEco2CodeSuffix(code)
    }

    /// Whether a sensor advertising `name` belongs to this generation.
    public func matches(advertisedName name: String?) -> Bool {
        switch self {
        case .eco2: return Self.isEco2(advertisedName: name)
        case .gs3: return !Self.isEco2(advertisedName: name)
        }
    }

    /// A GS1-ECO2's record ordinal, one a minute from activation: warm-up is
    /// below 60 (the engine refuses those records) and the sensor ends past
    /// 20160.
    public static let eco2WarmupOrdinals: UInt16 = 60
    public static let eco2LastOrdinal: UInt16 = 20160

    /// The auth key the GS1-ECO2 sends in the clear in its `0x01` frame. It is
    /// the same vendor constant a GS3 sends, so it is not stored anywhere but
    /// here (`eco2-to-confirm.md` item 1: one account so far; a different key
    /// on another account fails loudly as `.keyRejected`).
    public static var eco2AuthKey: Data { SibionicsRegistrationKey.gs3 }
}
