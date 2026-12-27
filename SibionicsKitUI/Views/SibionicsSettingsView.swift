import LoopKit
import LoopKitUI
import SibionicsKit
import SwiftUI

/// Laid out like DexKit's settings screen: sensor artwork and a lifecycle
/// summary, a status card saying whether the sensor is OK, then the latest
/// readings (as SyaiKit's Recent Readings), sensor information and the
/// settings. The list shows every record the sensor sent, including the ones
/// Trio did not take, which the home page cannot show.
///
/// Split into one `@ViewBuilder` per section — as a single expression the body
/// exceeds what SwiftUI's inference will type-check in reasonable time.
struct SibionicsSettingsView: View {
    @Environment(\.guidanceColors) private var guidanceColors

    @ObservedObject var model: SibionicsCGMState
    var debugEnabled = false
    /// Pushing is done by `SibionicsUIController`, which owns the navigation bar.
    var onShowAccountID: (() -> Void)?
    var onShowPreviousSensor: (() -> Void)?
    var onPairSensor: (() -> Void)?
    var onShowAllReadings: (() -> Void)?
    var onShowSample: ((GlucoseSample) -> Void)?

    @State private var pendingAction: ManagementAction?
    /// A GS1 Eco session change is running, and what went wrong if it failed.
    @State private var sessionBusy = false
    @State private var sessionError: String?
    @State private var shareURLs: [URL] = []
    @State private var showNFCDump = false

    var body: some View {
        List {
            sensorStatusSection
            recentReadingsSection
            // A GS1 Eco's sensor is the transmitter's session: with no
            // transmitter there is no sensor to show.
            if model.generation != .eco2 || model.mac != nil { sensorInformationSection }
            if model.generation == .eco2 { transmitterSection }
            if model.previousSensor != nil { previousSensorSection }
            if model.generation.usesAccountID { accountSection }
            if debugEnabled, model.generation == .gs3 { registrationKeySection }
            if debugEnabled { debugSection }
            managementSection
            deleteSection
        }
        .listStyle(InsetGroupedListStyle())
        // An alert, not a confirmation dialog: on recent iOS the dialog floats
        // in the middle of the list as a popover, and these two are explicit,
        // destructive confirmations.
        .alert(
            pendingAction?.title ?? "",
            isPresented: Binding(
                get: { pendingAction != nil },
                set: { if !$0 { pendingAction = nil } }
            ),
            presenting: pendingAction
        ) { action in
            switch action {
            case .endSensor:
                Button("End Sensor", role: .destructive) { model.endSensor() }
            case .forgetTransmitter:
                Button("Forget Transmitter", role: .destructive) { model.endSensor() }
            case .endSensorSession:
                Button("End Sensor", role: .destructive) { endSensorSession() }
            case .pairNewSensor:
                Button("Start") { startNewSensor() }
            case .deleteCGM:
                Button("Delete CGM", role: .destructive) { model.deleteCGM() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
        .sheet(isPresented: Binding(get: { !shareURLs.isEmpty }, set: { if !$0 { shareURLs = [] } })) {
            SibionicsShareSheet(items: shareURLs)
        }
        .sheet(isPresented: $showNFCDump) {
            SibionicsNFCDebugView()
        }
    }

    // MARK: - Recent readings

    /// The five newest readings and a link to the rest. Hidden until there is one.
    @ViewBuilder private var recentReadingsSection: some View {
        let samples = model.recentSamples
        if !samples.isEmpty {
            let showsRate = samples.contains { $0.rateOfChangeMgDLPerMinute != nil }
            Section {
                SibionicsReadingRowHeader(showsRate: showsRate)
                let visible = Array(samples.prefix(5))
                ForEach(visible.indices, id: \.self) { index in
                    Button(action: { onShowSample?(visible[index]) }) {
                        SibionicsReadingRow(sample: visible[index], showsRate: showsRate)
                    }
                }
                if samples.count > 5 {
                    Button(action: { onShowAllReadings?() }) {
                        HStack {
                            Text(String(
                                format: String(localized: "Show all %d", comment: "link to the full recent readings list"),
                                samples.count
                            ))
                                .foregroundColor(.accentColor)
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            } header: {
                Text("Recent Readings", comment: "recent readings section header")
            }
        }
    }

    // MARK: - Sensor status

    @ViewBuilder private var sensorStatusSection: some View {
        Section {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Image(imageName: "sensor")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 150)
                        .accessibilityHidden(true)
                    Spacer()
                }
                lifecycleRow.padding(.bottom, 8)
            }

            statusSummary
        }
    }

    @ViewBuilder private var lifecycleRow: some View {
        switch model.lifecycle {
        case .noSensor:
            HStack {
                Text("No sensor session running.").foregroundColor(.secondary)
                Spacer()
            }

        case let .warmup(progress, remaining):
            HStack(alignment: .lastTextBaseline) {
                Text("Warming up:").foregroundColor(.secondary)
                Spacer()
                Text("\(Int((remaining / 60).rounded(.up)))")
                    .font(.system(size: 28)).fontWeight(.heavy)
                Text("min remaining").foregroundColor(.secondary)
            }
            ProgressView(value: min(max(progress, 0), 1))
                .scaleEffect(x: 1, y: 4, anchor: .center).padding(.top, 7)

        case let .active(remaining, total):
            HStack(alignment: .lastTextBaseline) {
                Text("Sensor expires in:").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%.0f", remaining / 86400))
                    .font(.system(size: 28)).fontWeight(.heavy)
                Text("days").foregroundColor(.secondary)
                Text(String(format: "%.0f", remaining.truncatingRemainder(dividingBy: 86400) / 3600))
                    .font(.system(size: 28)).fontWeight(.heavy)
                Text("hrs").foregroundColor(.secondary)
            }
            ProgressView(value: min(max(1 - remaining / max(total, 1), 0), 1))
                .scaleEffect(x: 1, y: 4, anchor: .center).padding(.top, 7)
                .tint(remaining < 86400 ? guidanceColors.warning : .accentColor)

        case .expired:
            HStack {
                Text("Sensor expired!").foregroundColor(guidanceColors.critical)
                Spacer()
            }
            ProgressView(value: 1)
                .scaleEffect(x: 1, y: 4, anchor: .center).padding(.top, 7)
                .tint(guidanceColors.critical)

        case .signalLost:
            HStack {
                Text("Waiting for the sensor…").foregroundColor(.secondary)
                Spacer()
            }

        case .failed:
            // The status row below says it, with the cause.
            EmptyView()
        }
    }

    @ViewBuilder private var statusSummary: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: statusIcon)
                .foregroundStyle(statusColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle).fontWeight(.heavy).foregroundStyle(.primary)
                Text(statusMessage).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    /// Shown in place of the lifecycle summary, as the home screen's
    /// "Communication Error" does; a failed or expired sensor still wins.
    private var communicationError: String? {
        switch model.lifecycle {
        case .noSensor, .failed, .expired: return nil
        case .warmup, .active, .signalLost: return model.communicationError
        }
    }

    private var statusTitle: String {
        if communicationError != nil { return "Communication Error" }
        return switch model.lifecycle {
        case .noSensor: "No Sensor"
        case .warmup: "Warming Up"
        case .active: "Sensor OK"
        case .expired: "Sensor Expired"
        case .signalLost: "Signal Loss"
        case .failed: "Sensor Failed"
        }
    }

    private var statusMessage: String {
        if let communicationError { return communicationError }
        switch model.lifecycle {
        case .noSensor:
            return "Pair a sensor to start reading."
        case .warmup:
            return "The sensor is warming up; readings start automatically."
        case .active:
            return "Your sensor is functioning normally."
        case .expired:
            return "Your sensor has expired. End it, then pair a new one."
        case .signalLost:
            return model.isReconnecting
                ? "Reconnecting…"
                : "No readings recently. Keep the sensor in range."
        case .failed:
            return switch model.managerState.sensorFault {
            case .signalImplausible: "The readings are not plausible. The sensor may have come off. End it, then pair a new one."
            case .sensorReported, nil: "The sensor reported a problem and needs replacing."
            }
        }
    }

    private var statusIcon: String {
        if communicationError != nil { return "exclamationmark.circle.fill" }
        switch model.lifecycle {
        case .noSensor: return "sensor.fill"
        case .warmup: return "clock"
        case .active: return "checkmark.circle.fill"
        case .expired,
             .failed: return "exclamationmark.circle.fill"
        case .signalLost: return "antenna.radiowaves.left.and.right"
        }
    }

    private var statusColor: Color {
        if communicationError != nil { return guidanceColors.critical }
        switch model.lifecycle {
        case .active: return .green
        case .expired,
             .failed: return guidanceColors.critical
        case .signalLost: return guidanceColors.warning
        default: return .secondary
        }
    }

    // MARK: - Recent glucose

    // MARK: - Sensor information

    @ViewBuilder private var sensorInformationSection: some View {
        Section {
            // The sensor ID is shown in full: it identifies the sensor, and it
            // is printed on the packaging anyway. It is not the account id.
            if model.generation != .eco2 {
                SibionicsSensorIdentityRows(
                    model: model.sensorModel,
                    sensorID: model.mac,
                    serial: model.sensorSerial,
                    firmware: model.sensorFirmware
                )
            }
            SibionicsSectionItem(
                title: Text("Started at"),
                value: model.activatedAt.map { Self.dateTime.string(from: $0) } ?? "-"
            )
            SibionicsSectionItem(
                title: Text("Ends at"),
                value: model.expirationDate.map { Self.dateTime.string(from: $0) } ?? "-"
            )
            if model.generation == .eco2, model.mac != nil { eco2SessionRows }
        } header: {
            Text("Sensor")
        } footer: {
            if model.generation == .eco2, model.mac != nil, model.noSession {
                Text("The transmitter has no sensor session. Apply a new sensor, snap the transmitter onto it, then tap Pair New Sensor.")
            }
        }
    }

    /// GS1 Eco: the session lives in the transmitter (research §13), and exactly
    /// one action applies. While a session runs, also for an expired or failed
    /// sensor, "End Sensor" ends it for good. Only once it has ended does "Pair
    /// New Sensor" start the next, bold as in G7SensorKit.
    @ViewBuilder private var eco2SessionRows: some View {
        if model.noSession {
            Button {
                pendingAction = .pairNewSensor
            } label: {
                HStack {
                    Label("Pair New Sensor", systemImage: "plus.circle.fill")
                        .font(.headline)
                    Spacer()
                    if sessionBusy { ProgressView() }
                }
            }
            .disabled(sessionBusy)
        } else {
            Button(role: .destructive) {
                pendingAction = .endSensorSession
            } label: {
                HStack {
                    Text("End Sensor").foregroundColor(guidanceColors.critical)
                    Spacer()
                    if sessionBusy { ProgressView() }
                }
            }
            .disabled(sessionBusy)
        }
        if let sessionError {
            Text(sessionError)
                .font(.footnote)
                .foregroundColor(guidanceColors.critical)
        }
    }

    /// The GS1 Eco's transmitter, which outlives the sensors on it: its battery
    /// and identity. A GS3 has no separate transmitter.
    @ViewBuilder private var transmitterSection: some View {
        Section {
            if model.mac == nil {
                // Pairing a transmitter adopts the session it runs, if any.
                Button { onPairSensor?() } label: {
                    Label("Pair New Transmitter", systemImage: "plus.circle.fill")
                        .font(.headline)
                }
            } else {
                transmitterRows
            }
        } header: {
            Text("Transmitter")
        }
    }

    @ViewBuilder private var transmitterRows: some View {
            SibionicsSensorIdentityRows(
                model: model.sensorModel,
                sensorID: model.mac,
                serial: nil,
                firmware: model.sensorFirmware,
                idTitle: "Transmitter ID"
            )
            HStack {
                Text("Battery").foregroundColor(.primary)
                Spacer()
                if let level = model.transmitterBatteryLevel {
                    Text(level.title)
                        .foregroundColor(level == .high ? .secondary : .orange)
                } else {
                    Text("-").foregroundColor(.secondary)
                }
            }
            if model.transmitterBatteryLow { batteryLowRow }
            // Forgets the transmitter; its session keeps running in it, and
            // pairing it again adopts that session. No 0x10 here: ending a
            // session is End Sensor, on purpose.
            Button(role: .destructive) {
                pendingAction = .forgetTransmitter
            } label: {
                Text("Forget Transmitter").foregroundColor(guidanceColors.critical)
            }
    }

    /// Shown while the transmitter's battery has held low, as G6SensorKit
    /// does for its transmitter: not dismissible, since only a new battery
    /// fixes it.
    private var batteryLowRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "battery.0percent")
                .font(.title2)
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 4) {
                Text("Transmitter battery low", comment: "Settings warning title: the transmitter battery is low")
                    .font(.subheadline.weight(.semibold))
                Text(
                    "Readings may be missing or arrive late, and stop when the battery runs out. Replace the transmitter battery soon, and check your glucose with a fingerstick meter if readings stop.",
                    comment: "Settings warning body: the transmitter battery is low"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.red.opacity(0.12))
    }

    /// Unheaded, as in G7SensorKit: the sensor before this one, a page apart.
    @ViewBuilder private var previousSensorSection: some View {
        Section {
            Button(action: { onShowPreviousSensor?() }) {
                HStack {
                    Text("Previous Sensor").foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    // MARK: - Settings

    @ViewBuilder private var accountSection: some View {
        Section {
            Button(action: { onShowAccountID?() }) {
                HStack {
                    Text("Account ID").foregroundColor(.primary)
                    Spacer()
                    // Shown in full: it is the user's own id, and checking it
                    // against the one the sensor was activated with is the whole
                    // point of the row. It stays out of the shared logs, where
                    // `SibionicsRedact.account` still reduces it.
                    Text(model.accountID ?? "Not set")
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.secondary)
                }
            }
        } header: {
            Text("Account")
        }
    }

    @ViewBuilder private var registrationKeySection: some View {
        Section("Registration key") {
            Picker("Key", selection: Binding(
                get: { model.registrationKey },
                set: { model.setRegistrationKey($0) }
            )) {
                ForEach(SibionicsRegistrationKey.known) { entry in
                    Text(entry.verified ? "\(entry.label) ✓" : entry.label).tag(entry.key)
                }
            }
            Text(
                "A per-app constant, not per-sensor. Change it only if the account id is right and auth is still refused — that makes the key the next suspect."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    /// Debug-only: the NFC reader and the raw-transport switch are both
    /// diagnostic tools, so they live together and away from the everyday rows.
    @ViewBuilder private var debugSection: some View {
        Section("Debug") {
            Button {
                showNFCDump = true
            } label: {
                Label("Read NFC tag and dump it", systemImage: "wave.3.right")
            }
            .disabled(!SibionicsNFCReader.isAvailable)

            Toggle("Verbose BLE logging", isOn: Binding(
                get: { SibionicsDiagnostics.verboseBLELogging },
                set: { SibionicsDiagnostics.verboseBLELogging = $0 }
            ))
            Text(
                "Reads the applicator tag and shows its raw NDEF payloads; verbose logging records every GATT write and notify, including ciphertext. Both are for a bug report or a capture you are about to decode."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    /// Laid out like DexKit's Manage section: share the logs, then the one
    /// sensor action that applies — pair one when nothing is paired, end it
    /// when something is. Ending is destructive-looking but not destructive to
    /// the app.
    @ViewBuilder private var managementSection: some View {
        Section {
            // The onboarding flow is the pairing UI, and it is otherwise only
            // reachable when no manager exists yet. Only one of the two rows is
            // ever present, so there is never a dead action to tap.
            if model.generation == .eco2 {
                // The GS1 Eco's pairing and session actions live in the
                // Sensor and Transmitter sections above.
                EmptyView()
            } else if model.mac == nil {
                Button("Pair Sensor") { onPairSensor?() }
            } else {
                Button(role: .destructive) {
                    pendingAction = .endSensor
                } label: {
                    Text("End Sensor").foregroundColor(guidanceColors.critical)
                }
            }

            Button("Share Sibionics logs") {
                shareURLs = model.logFiles()
            }
            .disabled(model.logFiles().isEmpty)
        } header: {
            Text("Manage")
        }
    }

    /// Headerless, at the very bottom, like DexKit: removing the CGM entirely is
    /// a step apart from managing a sensor.
    @ViewBuilder private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                pendingAction = .deleteCGM
            } label: {
                Text("Delete CGM").foregroundColor(guidanceColors.critical)
            }
        }
    }

    private func startNewSensor() {
        runSessionChange { try await model.startNewSensor() }
    }

    private func endSensorSession() {
        runSessionChange { try await model.endSensorSession() }
    }

    private func runSessionChange(_ change: @escaping @MainActor () async throws -> Void) {
        sessionBusy = true
        sessionError = nil
        Task { @MainActor in
            defer { sessionBusy = false }
            do {
                try await change()
            } catch {
                sessionError = String(describing: error)
            }
        }
    }

    // MARK: - Management

    /// One dialog for both destructive actions: two `confirmationDialog`s on the
    /// same list fight over presentation.
    private enum ManagementAction: Int, Identifiable {
        case endSensor
        case forgetTransmitter
        case endSensorSession
        case pairNewSensor
        case deleteCGM

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .endSensor: return String(localized: "End this sensor?")
            case .forgetTransmitter: return String(localized: "Forget this transmitter?")
            case .endSensorSession: return String(localized: "End this sensor?")
            case .pairNewSensor: return String(localized: "Pair a new sensor?")
            case .deleteCGM: return String(localized: "Delete this CGM?")
            }
        }

        var message: String {
            switch self {
            case .endSensor:
                return String(
                    localized: "This stops reading and forgets the pairing. It does not deactivate the sensor; the sensor's own wear continues."
                )
            case .forgetTransmitter:
                return String(
                    localized: "Trio stops reading this transmitter and moves the current sensor to Previous Sensor. The sensor's session keeps running in the transmitter: pairing it again picks the session up, with the last 24 hours of readings. To end the session itself, use End Sensor."
                )
            case .endSensorSession:
                return String(
                    localized: "The transmitter ends this sensor's session, and it cannot be resumed. Trio stops reading until you pair a new sensor."
                )
            case .pairNewSensor:
                return String(
                    localized: "Use a new, unused sensor: the transmitter starts a fresh 14 days on whatever is attached, and cannot tell whether a sensor is attached at all. First: 1. put a new battery in the transmitter, 2. apply the new sensor, 3. snap the transmitter onto it (you should hear a click). The new session starts with a 60-minute warm-up."
                )
            case .deleteCGM:
                return String(
                    localized: "Removes the Sibionics CGM from Trio entirely, including the saved sensor. You will need to pair again to use it."
                )
            }
        }
    }

    // MARK: - Helpers

    private static let dateTime: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
