import CoreBluetooth
import Foundation
import SibionicsKit

/// One GS1 Eco pairing attempt for the pairing screen: look for the
/// transmitter with the given code until it answers, then pair with it.
///
/// The search keeps going in rounds (each a Bluetooth scan that ends when the
/// transmitter answers or after 20 s) for up to `searchLimit`, because a
/// transmitter the official app has just let go of can take a while to start
/// advertising again.
@MainActor
final class SibionicsPairingRun: ObservableObject {
    enum State: Equatable {
        case idle
        case searching
        /// Found, and the engine is pairing; the detail is its current stage.
        case pairing(transmitter: String, stage: String?)
        case succeeded(transmitter: String)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var startedAt: Date?

    let code: String
    private let model: SibionicsCGMState
    private var task: Task<Void, Never>?

    static let searchLimit: TimeInterval = 5 * 60

    init(code: String, model: SibionicsCGMState) {
        self.code = code
        self.model = model
    }

    var isWorking: Bool {
        switch state {
        case .searching, .pairing: return true
        case .idle, .succeeded, .failed: return false
        }
    }

    /// Whether the user may still walk away: only while searching. A pairing
    /// that has reached the transmitter takes seconds and is left to finish.
    var canCancel: Bool { state == .searching }

    /// The transmitter, as the screen names it: by its whole code when that
    /// was scanned, by how the code ends when four characters were typed.
    var transmitterDescription: String {
        SibionicsSensorGeneration.isEco2(advertisedName: code)
            ? String(format: String(localized: "the transmitter %@"), code)
            : String(format: String(localized: "the transmitter ending in %@"), code)
    }

    func start() {
        guard !isWorking else { return }
        task?.cancel()
        startedAt = Date()
        state = .searching
        task = Task { [weak self] in await self?.run() }
    }

    func cancel() {
        guard canCancel else { return }
        task?.cancel()
        task = nil
        SibionicsBLECentral.shared.cancelDiscovery()
        state = .idle
    }

    private func run() async {
        let deadline = Date().addingTimeInterval(Self.searchLimit)
        var found: [SibionicsBLECentral.DiscoveredSensor] = []
        while found.isEmpty, Date() < deadline {
            do {
                found = try await model.discover(code: code)
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed(Self.describe(error))
                return
            }
            guard !Task.isCancelled else { return }
        }
        // Two transmitters whose codes end alike are about one in 175,000;
        // the stronger signal is the nearer one, and the list comes sorted so.
        guard let transmitter = found.first else {
            state = .failed(String(
                format: String(localized: "Could not find %@. Check the code, make sure the Sibionics app is force-quit, and keep your phone near the transmitter."),
                transmitterDescription
            ))
            return
        }
        let name = transmitter.displayName
        state = .pairing(transmitter: name, stage: nil)
        do {
            try await model.pair(peripheralID: transmitter.peripheralID, mac: nil) { stage in
                Task { @MainActor [weak self] in
                    guard let self, case .pairing = self.state else { return }
                    self.state = .pairing(transmitter: name, stage: Self.describe(stage))
                }
            }
            state = .succeeded(transmitter: name)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    static func describe(_ error: Error) -> String {
        if case let SibionicsBLECentral.BLEError.bluetoothUnavailable(radio) = error {
            switch radio {
            case .poweredOff:
                return String(localized: "Bluetooth is off. Turn it on in Settings or Control Center to pair.")
            case .unauthorized:
                return String(localized: "Bluetooth access is not allowed. Turn it on for this app in Settings › Privacy & Security › Bluetooth.")
            default:
                break
            }
        }
        return error.localizedDescription
    }

    static func describe(_ stage: SibionicsPairingStage) -> String? {
        switch stage {
        case .discovering, .connecting: return String(localized: "Connecting to the transmitter…")
        case .readingDeviceInfo: return String(localized: "Reading the transmitter…")
        case .authenticating: return String(localized: "Pairing…")
        case .activating, .confirmingActivation, .startingSession: return String(localized: "Starting the session…")
        }
    }
}
