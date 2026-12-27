import ServiceManagement
import SwiftUI

struct PanelView: View {
    @ObservedObject var pad: PadController

    @AppStorage(Prefs.host) private var host = ""
    @AppStorage(Prefs.followVolume) private var followVolume = true
    @AppStorage(Prefs.volume) private var volume = ""
    @AppStorage(Prefs.followSleep) private var followSleep = true
    @AppStorage(Prefs.delay) private var delay = 1.0
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            connection
            Divider()
            triggers
            Divider()
            history
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 340)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            opensAtLogin = SMAppService.mainApp.status == .enabled
            pad.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: pad.status.symbol)
                .font(.title2)
                .foregroundStyle(pad.status.color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("PadDock").font(.headline)
                Text(pad.status.label).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button { pad.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help("Vérifier la connexion")
                .accessibilityLabel("Vérifier la connexion")
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Adresse de l'iPad")
                Spacer()
                TextField("Adresse de l'iPad", text: $host, prompt: Text("192.168.1.20"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                    .onSubmit { pad.refresh() }
            }
            HStack {
                Button("Endormir") { pad.order(.sleep, reason: "Demande manuelle", attempts: 1) }
                Button("Réveiller") { pad.order(.wake, reason: "Demande manuelle", attempts: 1) }
                Spacer()
                Button("Configurer l'accès…") { pad.configureAccess() }
            }
            .disabled(!PadClient.isValidHost(host.trimmingCharacters(in: .whitespaces)))
        }
    }

    private var triggers: some View {
        VStack(alignment: .leading, spacing: 10) {
            SwitchRow("Suivre un volume", isOn: $followVolume)
            if followVolume {
                HStack {
                    Text("Volume")
                    Spacer()
                    Picker("Volume", selection: $volume) {
                        Text("Choisir…").tag("")
                        ForEach(volumeChoices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                HStack {
                    Text("Délai avant la veille")
                    Slider(value: $delay, in: 0...60)
                        .accessibilityLabel("Délai avant la veille")
                    Text("\(Int(delay.rounded())) s").monospacedDigit().frame(width: 36, alignment: .trailing)
                }
            }
            SwitchRow("Suivre la veille du Mac", isOn: $followSleep)
            SwitchRow("Ouvrir au démarrage", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
        }
        .onChange(of: delay) { delay = delay.rounded() }
    }

    /// Le volume choisi reste proposé même quand il est débranché.
    private var volumeChoices: [String] {
        volume.isEmpty || pad.volumes.contains(volume) ? pad.volumes : [volume] + pad.volumes
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Derniers événements").font(.subheadline.weight(.medium))
            if pad.events.isEmpty {
                Text("Rien pour l'instant").foregroundStyle(.secondary)
            }
            ForEach(pad.events.prefix(6)) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.date, format: .dateTime.hour().minute().second())
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(entry.text).lineLimit(1).truncationMode(.tail)
                }
            }
        }
        .font(.callout)
    }

    private var footer: some View {
        HStack {
            Button("Ouvrir le journal") { NSWorkspace.shared.open(PadController.logFile) }
            Spacer()
            Button("Quitter") { NSApp.terminate(nil) }
        }
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            pad.log("Ouverture au démarrage : \(error.localizedDescription)")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// Libellé à gauche, interrupteur aligné à droite.
private struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch)
            .controlSize(.small)
    }
}

extension PadStatus {
    var label: String {
        switch self {
        case .unknown: "Vérification…"
        case .awake: "iPad allumé"
        case .asleep: "iPad en veille"
        case .failed(let message): message
        }
    }

    var symbol: String {
        switch self {
        case .unknown, .awake: "ipad.landscape"
        case .asleep: "moon.zzz"
        case .failed: "exclamationmark.triangle"
        }
    }

    var color: Color {
        switch self {
        case .unknown: .secondary
        case .awake: .green
        case .asleep: .indigo
        case .failed: .orange
        }
    }
}
