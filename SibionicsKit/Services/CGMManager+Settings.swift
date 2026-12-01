import Foundation

public extension SibionicsCGMManager {
    /// Which registration-key constant to present. A sensor activated by a
    /// different Sibionics app build may want a different one, and that is the
    /// second thing to try if the account id is right but auth still fails.
    @MainActor func setRegistrationKey(_ key: Data) {
        guard key.count == 16 else { return }
        var updated = state
        updated.registrationKey = key
        updated.sensors.update { $0.registrationKey = key }
        setState(updated)
        reauthenticateAfterCredentialChange()
    }

    /// Picks the product line, at the start of onboarding. A manager with a
    /// sensor keeps its generation: change it only after the sensor is
    /// discarded, because the engine variant and the stored session follow it.
    @MainActor func setGeneration(_ generation: SibionicsSensorGeneration) {
        guard state.generation != generation, state.mac == nil else { return }
        var updated = state
        updated.generation = generation
        setState(updated)
        // The engine was built for the other variant.
        engine?.stop()
        engine?.disconnect()
        engine = nil
    }
}
