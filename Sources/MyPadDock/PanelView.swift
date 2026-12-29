import ServiceManagement
import SwiftUI

struct PanelView: View {
    @ObservedObject var pad: PadController

    @StateObject private var finder = PadFinder()
    @AppStorage(Prefs.host) private var host = ""
    @AppStorage(Prefs.followVolume) private var followVolume = true
    @AppStorage(Prefs.volume) private var volume = ""
    @AppStorage(Prefs.followSleep) private var followSleep = true
    @AppStorage(Prefs.delay) private var delay = 1.0
    @AppStorage(Prefs.syncPlugs) private var syncPlugs = false
    @AppStorage(Prefs.showCover) private var showCover = false
    /// Adresse affichée, différente de `host` tant qu'elle n'est pas activée.
    @State private var draft = Prefs.currentHost
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Button(action: openDustyPad) { Text("Ouvrir dustyPad").frame(maxWidth: .infinity) }
                .help("Affiche la fenêtre de dustyPad pour modifier les blocs")
            Divider()
            connection
            Divider()
            triggers
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 340)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            opensAtLogin = SMAppService.mainApp.status == .enabled
            draft = host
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
                Text("MyPadDock").font(.headline)
                Text(pad.status.label).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespaces) }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("iPad")
                TextField("Adresse de l'iPad", text: $draft, prompt: Text("Adresse IP"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(activate)
                Button { finder.search() } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.borderless)
                    .disabled(finder.isSearching)
                    .help("Chercher les iPad sur le réseau")
                    .accessibilityLabel("Chercher les iPad sur le réseau")
                addressButton
            }
            searchResults
            HStack {
                Button { pad.order(.sleep, reason: "Demande manuelle", attempts: 1) } label: {
                    Text("Endormir").frame(maxWidth: .infinity)
                }
                Button { pad.order(.wake, reason: "Demande manuelle", attempts: 1) } label: {
                    Text("Réveiller").frame(maxWidth: .infinity)
                }
            }
            .disabled(!PadClient.isValidHost(host))
        }
    }

    /// Une seule action à la fois : activer une nouvelle adresse, sinon configurer l'accès si besoin.
    @ViewBuilder private var addressButton: some View {
        if trimmedDraft != host || host.isEmpty {
            Button("Activer", action: activate)
                .disabled(!PadClient.isValidHost(trimmedDraft))
        } else {
            Button("Configurer…") { pad.configureAccess() }
                .disabled(pad.status != .needsAccess)
        }
    }

    private func activate() {
        guard PadClient.isValidHost(trimmedDraft) else { return }
        draft = trimmedDraft
        finder.clear()
        pad.activate(host: trimmedDraft)
    }

    @ViewBuilder private var searchResults: some View {
        if finder.isSearching {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Recherche…").foregroundStyle(.secondary)
            }
        } else if let results = finder.results {
            if results.isEmpty {
                Text("Aucun iPad trouvé. Vérifie qu'il est allumé et que le jailbreak est actif.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(results) { found in
                        Button {
                            draft = found.host
                            finder.clear()
                        } label: {
                            HStack {
                                Text(found.name ?? "Appareil inconnu")
                                Spacer()
                                Text(found.host).monospacedDigit().foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var triggers: some View {
        VStack(alignment: .leading, spacing: 10) {
            SwitchRow("Ouvrir au démarrage", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
            SwitchRow("Suivre la veille du Mac", isOn: $followSleep)
            SwitchRow("Synchroniser les prises", isOn: $syncPlugs)
                .help("Recale les boutons dustyPad sur l'état réel des prises de Domicile")
            if syncPlugs { PlugOptions(plugs: pad.plugSync) }
            SwitchRow("Pochette seule", isOn: $showCover)
                .help("Bloc « À l'écoute » : la pochette seule en 2×2 ou plus, le titre et l'artiste seuls sur une ligne")
                .onChange(of: showCover) { pad.coverRelay.update() }
            if showCover { CoverOptions(pad: pad, relay: pad.coverRelay) }
            SwitchRow("Suivre un volume", isOn: $followVolume)
            if followVolume { volumeOptions }
        }
        .onChange(of: delay) { delay = delay.rounded() }
    }

    private var volumeOptions: some View {
        VStack(alignment: .leading, spacing: 10) {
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
        .attachedToRowAbove()
    }

    /// Le volume choisi reste proposé même quand il est débranché.
    private var volumeChoices: [String] {
        volume.isEmpty || pad.volumes.contains(volume) ? pad.volumes : [volume] + pad.volumes
    }

    private var footer: some View {
        HStack {
            Button("Aide") { GuideWindow.show(pad: pad) }
            Button("Journal") { NSWorkspace.shared.open(PadController.logFile) }
            Spacer()
            Button("Quitter") { NSApp.terminate(nil) }
        }
    }

    /// Fonctionne aussi quand dustyPad tourne déjà : il réaffiche alors sa fenêtre.
    private func openDustyPad() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: DustyPad.bundleIdentifier) else {
            pad.log("dustyPad est introuvable")
            return
        }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { pad.log("Ouverture de dustyPad : \(error.localizedDescription)") }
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

/// Fréquence de lecture des prises, et mise à jour à la demande.
private struct PlugOptions: View {
    @ObservedObject var plugs: PlugSync
    @AppStorage(Prefs.autoSyncPlugs) private var auto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mise à jour")
                Spacer()
                Picker("Mise à jour", selection: $auto) {
                    Text("Manuelle").tag(false)
                    Text("Toutes les 10 s").tag(true)
                }
                .labelsHidden()
                .fixedSize()
                .help("Manuelle : aussi au démarrage, au réveil de l'iPad et au lancement de dustyPad")
            }
            HStack {
                Text(plugs.isRunning ? "Lecture…" : plugs.message ?? "Pas encore lu")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Actualiser") { plugs.update() }.disabled(plugs.isRunning)
            }
        }
        .attachedToRowAbove()
    }
}

/// Ouvre sur l'iPad la page à ajouter à l'écran d'accueil.
private struct CoverOptions: View {
    let pad: PadController
    @ObservedObject var relay: CoverRelay

    var body: some View {
        HStack {
            Text(relay.problem.map { "Échec : \($0)" } ?? (relay.isReady ? "Puis Partager > Sur l'écran d'accueil" : "Démarrage…"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Ouvrir sur l'iPad") { pad.order(.openPage, reason: "Ouverture de dustyPad eLe", attempts: 1) }
                .disabled(!relay.isReady)
                .help("Ouvre \(CoverRelay.address) dans Safari")
        }
        .attachedToRowAbove()
    }
}

private extension View {
    /// Le retrait et le trait rattachent ces lignes à l'option juste au-dessus.
    func attachedToRowAbove() -> some View {
        padding(.leading, 14)
            .overlay(alignment: .leading) { Capsule().fill(.quaternary).frame(width: 2) }
            .padding(.leading, 4)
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
