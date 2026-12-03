import SibionicsKit
import SwiftUI

struct SibionicsOnboardingView: View {
    @ObservedObject var model: SibionicsCGMState
    var onFinish: () -> Void
    var onCancel: () -> Void

    @State private var accountID: String = ""
    /// Off by default: Trio generates a random account id. On only for a
    /// sensor the official app already activated.
    @State private var useExistingAccountID = false
    @State private var candidates: [SibionicsBLECentral.DiscoveredSensor] = []
    @State private var selected: UUID?
    @State private var busy = false
    @State private var status: String?
    @State private var error: String?
    @State private var showPlacement = false
    /// The generation choice comes first, then the landing page, then the
    /// pairing form.
    @State private var chosenGeneration = false
    @State private var showPairing = false
    @State private var expectedSerial: String?
    @State private var tagStatus: String?
    /// GS1 Eco: the last four characters of the transmitter's printed code.
    @State private var codeSuffix = ""

    var body: some View {
        Group {
            if !chosenGeneration {
                SibionicsGenerationSelectionView(
                    initialValue: model.generation,
                    onConfirm: { generation in
                        model.setGeneration(generation)
                        withAnimation { chosenGeneration = true }
                    },
                    onCancel: onCancel
                )
            } else if showPairing {
                pairingForm
            } else {
                SibionicsOnboardingLandingView(
                    generation: model.generation,
                    onShowPlacement: { showPlacement = true },
                    onContinue: { withAnimation { showPairing = true } }
                )
            }
        }
        .navigationTitle("Add Sibionics sensor")
        .toolbar {
            // Cancel leaves onboarding from the landing page; the pairing stage
            // goes back to the landing page instead.
            if !chosenGeneration {
                // The selection view brings its own Cancel.
            } else if !showPairing {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        withAnimation { chosenGeneration = false }
                    } label: {
                        Image(systemName: "chevron.backward")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Back")
                }
            } else {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        withAnimation { showPairing = false }
                    } label: {
                        Image(systemName: "chevron.backward")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Back")
                }
            }
        }
        .sheet(isPresented: $showPlacement) {
            SibionicsSensorPlacementView()
        }
        .onAppear {
            accountID = model.accountID ?? ""
        }
    }

    private var pairingForm: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    Image(imageName: "sensor")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 150)
                        .accessibilityHidden(true)
                    Spacer()
                }
            }

            if model.generation == .eco2 {
                eco2Sections
            } else {
            Section {
                Toggle("Use an existing account ID", isOn: $useExistingAccountID.animation())
                if useExistingAccountID {
                    TextField("Account ID", text: $accountID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.numberPad)
                        .font(.system(.body, design: .monospaced))
                }
            } header: {
                Text("Account ID")
            } footer: {
                Text(
                    useExistingAccountID
                        ?
                        "Only enter an account ID if you know what it is and where to find it. A sensor the official app already activated will only answer that app's account ID."
                        :
                        "Trio generates a random account ID for this sensor. Only turn this on if you know your account ID and where to find it."
                )
            }
            }

            if let status {
                Section { Text(status).font(.footnote).foregroundStyle(.secondary) }
            }
            if let error {
                Section { Text(error).font(.footnote).foregroundStyle(.red) }
            }
        }
        .safeAreaInset(edge: .bottom) { scanPrompt }
    }

    /// The normal path: tap the applicator tag and let that start pairing, the
    /// way the official app does. The Bluetooth list above stays for when NFC is
    /// unavailable or the tag cannot be read.
    private var scanPrompt: some View {
        VStack(spacing: 8) {
            if model.generation == .eco2 {
                eco2Prompt
            } else {
            Button {
                Task { await scanTagAndPair() }
            } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView().tint(.white) }
                    Image(systemName: "wave.3.right")
                    Text("Scan sensor")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.opacity(SibionicsNFCReader.isAvailable && !busy ? 1 : 0.4))
                )
                .foregroundColor(.white)
                .font(.headline)
            }
            .buttonStyle(.plain)
            .disabled(!SibionicsNFCReader.isAvailable || busy)
            }
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    /// GS1 Eco: no tag and no account. The transmitter advertises its printed
    /// connection code as its name, and every GS1 Eco in range matches the
    /// pattern, so the user types the code's last four characters, as in the
    /// official app, and only the transmitter whose name ends in them is
    /// paired. Without the code, a neighbour's transmitter could answer while
    /// the official app holds the user's own (it stops advertising then).
    @ViewBuilder private var eco2Sections: some View {
        Section {
            Text("Enter the last four characters of the code on the back of your transmitter, for example MZR1 in P42607MZR1.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SibionicsConnectionCodeField(code: $codeSuffix) { _ in
                Task { await findAndPairEco2() }
            }
            .padding(.vertical, 6)
            .disabled(busy)
            .onChange(of: codeSuffix) { _, _ in
                candidates = []
                selected = nil
                error = nil
            }
        } header: {
            Text("Transmitter code")
        } footer: {
            Text("Force-quit the Sibionics app first: while it is connected, the transmitter cannot be found. Trio connects with the vendor's fixed key; there is no account to enter. Readings start an hour after the sensor was started.")
        }

        // Only when two transmitters in range end in the same four characters.
        if candidates.count > 1 {
            Section {
                ForEach(candidates, id: \.peripheralID) { sensor in
                    Button {
                        selected = sensor.peripheralID
                    } label: {
                        HStack {
                            Text(sensor.displayName).foregroundColor(.primary)
                            Spacer()
                            if selected == sensor.peripheralID {
                                Image(systemName: "checkmark").foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            } header: {
                Text("Choose your transmitter")
            }
        }
    }

    private var eco2CodeIsValid: Bool { SibionicsSensorGeneration.isValidEco2CodeSuffix(codeSuffix) }

    private var eco2Prompt: some View {
        Button {
            Task { await findAndPairEco2() }
        } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                Image(systemName: "dot.radiowaves.left.and.right")
                Text("Connect")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.accentColor.opacity(busy || !eco2CodeIsValid ? 0.4 : 1))
            )
            .foregroundColor(.white)
            .font(.headline)
        }
        .buttonStyle(.plain)
        .disabled(busy || !eco2CodeIsValid)
    }

    /// Scans for the transmitter whose name ends in the typed code, then pairs
    /// with it. Two that end alike (rare) are listed for the user to choose.
    private func findAndPairEco2() async {
        guard !busy, eco2CodeIsValid else { return }
        let code = codeSuffix
        if candidates.count > 1 {
            guard let selected, candidates.contains(where: { $0.peripheralID == selected }) else {
                status = "Choose your transmitter, then tap Connect."
                return
            }
            await pair()
            return
        }
        busy = true
        error = nil
        status = "Looking for the transmitter ending in \(code)…"
        do {
            candidates = try await model.discover(codeSuffix: code)
        } catch {
            self.error = error.localizedDescription
            status = nil
            busy = false
            return
        }
        busy = false
        // The code may have changed while the scan ran.
        guard code == codeSuffix else { return }
        switch candidates.count {
        case 0:
            status = nil
            error = "No transmitter ending in \(code) was found. Check the code, force-quit the Sibionics app, move closer and try again."
        case 1:
            selected = candidates[0].peripheralID
            status = "Found \(candidates[0].displayName)."
            await pair()
        default:
            selected = nil
            status = "More than one transmitter ends in \(code). Choose yours, then tap Connect."
        }
    }

    /// The official app's flow: read the applicator tag, use it to identify the
    /// sensor, then verify the sensor that answers is the one on the tag.
    private func scanTagAndPair() async {
        busy = true
        error = nil
        status = "Hold the top of your iPhone near the sensor's tag…"
        do {
            let dump = try await SibionicsNFCReader().read()
            guard let record = dump.bestRecord, let serial = record.serial else {
                error = "That tag has no product serial this driver recognises."
                status = nil
                busy = false
                return
            }
            expectedSerial = serial
            tagStatus = "Tag serial \(serial)"
            status = "Looking for \(serial)…"

            if candidates.isEmpty { await scan() }
            if candidates.count == 1, let only = candidates.first {
                selected = only.peripheralID
                await pair()
                busy = false
                return
            }
            status = candidates.isEmpty
                ? "Tag read, but no sensor is advertising. Move closer and scan again."
                : "Tag read, but more than one sensor is advertising. Move closer to yours and scan again."
        } catch let caught {
            // `error` here is the @State property; the caught value shadows it.
            error = caught is SibionicsNFCReader.ReaderError
                ? String(describing: caught)
                : caught.localizedDescription
            status = nil
        }
        busy = false
    }

    private func scan() async {
        busy = true
        error = nil
        status = "Scanning…"
        do {
            candidates = try await model.discover()
            status = candidates.isEmpty
                ? "No sensors advertising. Move closer and try again."
                : "Found \(candidates.count) sensor(s)."
            if selected == nil { selected = candidates.first?.peripheralID }
        } catch {
            self.error = error.localizedDescription
            status = nil
        }
        busy = false
    }

    private func pair() async {
        guard let selected else { return }
        busy = true
        error = nil
        do {
            // With the toggle off the driver generates one; a value is only
            // supplied for a sensor the official app activated.
            if useExistingAccountID, !accountID.isEmpty {
                try model.setAccountID(accountID)
            }
            try await model.pair(
                peripheralID: selected,
                mac: nil,
                expectedSerial: expectedSerial
            ) { stage in
                Task { @MainActor in
                    status = Self.describe(stage)
                }
            }
            onFinish()
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }

    static func describe(_ stage: SibionicsPairingStage) -> String {
        switch stage {
        case .discovering: return "Looking for the sensor…"
        case .connecting: return "Connecting…"
        case .readingDeviceInfo: return "Reading device information…"
        case .authenticating: return "Authenticating…"
        case .activating: return "Activating…"
        case .confirmingActivation: return "Confirming activation…"
        case .startingSession: return "Starting session…"
        }
    }
}
