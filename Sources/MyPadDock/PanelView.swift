import SwiftUI

/// Panneau de la barre des menus : l'état de l'iPad et les gestes du quotidien. Le reste est dans `SettingsWindow`.
struct PanelView: View {
    @ObservedObject var pad: PadController

    @AppStorage(Prefs.syncPlugs) private var syncPlugs = false
    @AppStorage(Prefs.showCover) private var showCover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: pad.status.symbol)
                    .font(.title2)
                    .foregroundStyle(pad.status.color)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("MyPadDock").font(.headline)
                    Text(pad.status.label)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                PadButton(pad: pad)
            }
            if showCover { RelayProblem(relay: pad.coverRelay) }
            UpdateNotice(updates: pad.updates)
            Divider()
            Button { pad.openDustyPad() } label: { Text("Ouvrir dustyPad").frame(maxWidth: .infinity) }
                .help("Affiche la fenêtre de dustyPad pour modifier les blocs")
            if syncPlugs { PlugRefresh(plugs: pad.plugSync) }
            Divider()
            HStack {
                Button("Réglages…") { SettingsWindow.show(pad: pad) }
                Spacer()
                Button("Quitter") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 300)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            pad.refresh()
        }
    }
}

/// Endort ou réveille l'iPad : une seule action, celle qui a du sens dans l'état actuel.
struct PadButton: View {
    @ObservedObject var pad: PadController
    @AppStorage(Prefs.host) private var host = ""

    var body: some View {
        if !PadClient.isValidHost(host) || pad.status == .needsAccess {
            Button("Configurer…") { SettingsWindow.show(pad: pad, tab: .pad) }
        } else {
            switch pad.status {
            case .unknown, .awake:
                Button("Endormir") { pad.order(.sleep, reason: "Demande manuelle", attempts: 1) }
                    .disabled(pad.status == .unknown)
            case .asleep:
                Button("Réveiller") { pad.order(.wake, reason: "Demande manuelle", attempts: 1) }
            case .failed:
                Button("Réessayer") { pad.refresh() }
            }
        }
    }
}

/// Lecture des prises à la demande, avec le résultat de la dernière.
private struct PlugRefresh: View {
    @ObservedObject var plugs: PlugSync

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { plugs.update() } label: { Text("Actualiser les prises").frame(maxWidth: .infinity) }
                .disabled(plugs.isRunning)
            Text(plugs.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Signale un affichage custom en panne ; vide quand tout va bien.
private struct RelayProblem: View {
    @ObservedObject var relay: CoverRelay

    var body: some View {
        if let problem = relay.problem {
            Label("Affichage custom : \(problem)", systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Annonce une nouvelle version de dustyPad, ou une version pas encore testée ; vide sinon.
private struct UpdateNotice: View {
    @ObservedObject var updates: DustyPadUpdates

    var body: some View {
        if let release = updates.available {
            HStack {
                Label("dustyPad \(release.version) disponible", systemImage: "arrow.down.circle").foregroundStyle(.orange)
                Spacer()
                Button("Voir") { updates.openPage() }
            }
            .font(.subheadline)
        } else if updates.isUntested, let version = updates.installed {
            Label("dustyPad \(version) : extensions pas encore testées", systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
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
