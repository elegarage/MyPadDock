import AppKit
import ServiceManagement
import SwiftUI

/// Fenêtre Réglages : un onglet par sujet, pour tout ce qui ne sert pas au quotidien.
enum SettingsWindow {
    enum Tab: Int { case general, pad, sleep, extensions }

    private static var window: NSWindow?
    private static let tabs = NSTabViewController()
    /// Commune à tous les onglets, pour que la fenêtre ne change pas de taille ; au-delà, le contenu défile.
    private static let size = NSSize(width: 480, height: 340)

    /// Ouvre la fenêtre, sur l'onglet demandé ou sur le dernier affiché.
    static func show(pad: PadController, tab: Tab? = nil) {
        if window == nil {
            tabs.tabStyle = .toolbar
            // Dans l'ordre de `Tab`.
            add("Général", symbol: "gearshape", GeneralSettings(pad: pad))
            add("iPad", symbol: "ipad.landscape", PadSettings(pad: pad))
            add("Veille", symbol: "moon.zzz", SleepSettings(pad: pad))
            add("Extensions", symbol: "puzzlepiece.extension", ExtensionSettings(pad: pad))
            let new = NSWindow(contentViewController: tabs)
            new.styleMask = [.titled, .closable, .miniaturizable]
            new.toolbarStyle = .preference
            new.setContentSize(size)
            new.isReleasedWhenClosed = false
            new.center()
            window = new
        }
        if let tab { tabs.selectedTabViewItemIndex = tab.rawValue }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private static func add(_ title: String, symbol: String, _ view: some View) {
        let page = NSHostingController(rootView: view.formStyle(.grouped))
        page.sizingOptions = []
        page.preferredContentSize = size
        page.title = title // repris comme titre de la fenêtre
        let item = NSTabViewItem(viewController: page)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        tabs.addTabViewItem(item)
    }
}

/// Adresse de l'iPad, accès SSH et ouverture de la version custom.
struct PadSettings: View {
    @ObservedObject var pad: PadController

    @StateObject private var finder = PadFinder()
    @AppStorage(Prefs.host) private var host = ""
    @AppStorage(Prefs.showCover) private var showCover = false
    /// Adresse affichée, différente de `host` tant qu'elle n'est pas activée.
    @State private var draft = Prefs.currentHost

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Form {
            Section("Connexion") {
                HStack(spacing: 8) {
                    TextField("Adresse IP", text: $draft, prompt: Text("192.168.1.20"))
                        .onSubmit(activate)
                    Button { finder.search() } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless)
                        .disabled(finder.isSearching)
                        .help("Chercher les iPad sur le réseau")
                        .accessibilityLabel("Chercher les iPad sur le réseau")
                    if trimmedDraft != host || host.isEmpty {
                        Button("Activer", action: activate).disabled(!PadClient.isValidHost(trimmedDraft))
                    }
                }
                searchResults
                LabeledContent {
                    if pad.status == .needsAccess {
                        Button("Configurer…") { pad.configureAccess() }
                    } else {
                        Button("Vérifier") { pad.refresh() }.disabled(!PadClient.isValidHost(host))
                    }
                } label: {
                    PadStatusLabel(status: pad.status)
                }
            }
            Section("dustyPad eLe") {
                if showCover {
                    OpenRow(pad: pad, relay: pad.coverRelay)
                } else {
                    Text("Active d'abord « Affichage custom » dans l'onglet Extensions.").foregroundStyle(.secondary)
                }
            }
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
            }
            ForEach(results) { found in
                LabeledContent(found.name ?? "Appareil inconnu") {
                    Text(found.host).monospacedDigit()
                    Button("Choisir") {
                        draft = found.host
                        finder.clear()
                    }
                }
            }
        }
    }
}

private struct PadStatusLabel: View {
    let status: PadStatus

    var body: some View {
        Label { Text(status.label) } icon: {
            Image(systemName: status.symbol).foregroundStyle(status.color)
        }
    }
}

/// Ouvre la version custom sur l'iPad, déjà appairée.
private struct OpenRow: View {
    let pad: PadController
    @ObservedObject var relay: CoverRelay

    var body: some View {
        LabeledContent {
            Button("Ouvrir sur l'iPad") { pad.order(.openPage, reason: "Ouverture de dustyPad eLe", attempts: 1) }
                .disabled(!relay.isReady)
                .help("Pour ajouter l'icône à l'écran d'accueil : dans Safari, touche Partager > Sur l'écran d'accueil.")
        } label: {
            Text("Ouvrir la version custom")
            Text("Affiche dustyPad eLe sur l'iPad, dans Safari, sans code à saisir.")
        }
    }
}

/// Ce qui endort et réveille l'iPad.
struct SleepSettings: View {
    @ObservedObject var pad: PadController

    @AppStorage(Prefs.followSleep) private var followSleep = true
    @AppStorage(Prefs.followScreenSaver) private var followScreenSaver = false
    @AppStorage(Prefs.followVolume) private var followVolume = true
    @AppStorage(Prefs.volume) private var volume = ""

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    PadButton(pad: pad)
                } label: {
                    PadStatusLabel(status: pad.status)
                }
            }
            Section {
                Toggle(isOn: $followSleep) {
                    Text("Suivre la veille du Mac")
                    Text("L'iPad s'endort et se réveille avec le Mac.")
                }
                Toggle(isOn: $followScreenSaver) {
                    Text("Suivre l'économiseur d'écran")
                    Text("L'iPad s'endort quand l'économiseur démarre, et se réveille quand il s'arrête.")
                }
            }
            Section {
                Toggle(isOn: $followVolume) {
                    Text("Suivre un volume")
                    Text("L'iPad se réveille quand ce disque apparaît, et s'endort quand il disparaît.")
                }
                if followVolume {
                    Picker("Volume", selection: $volume) {
                        Text("Choisir…").tag("")
                        ForEach(volumeChoices, id: \.self) { Text($0).tag($0) }
                    }
                }
            }
        }
    }

    /// Le volume choisi reste proposé même quand il est débranché.
    private var volumeChoices: [String] {
        volume.isEmpty || pad.volumes.contains(volume) ? pad.volumes : [volume] + pad.volumes
    }
}

/// Fonctions que MyPadDock ajoute à dustyPad : une section par extension.
struct ExtensionSettings: View {
    let pad: PadController

    @AppStorage(Prefs.showCover) private var showCover = false
    @AppStorage(Prefs.syncPlugs) private var syncPlugs = false
    @AppStorage(Prefs.autoSyncPlugs) private var autoSyncPlugs = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $showCover) {
                    Text("Affichage custom")
                    Text("Pochette seule, titre et artiste sur une ligne, position du morceau chaque seconde. Uniquement dans dustyPad eLe.")
                }
                .onChange(of: showCover) { pad.coverRelay.update() }
                if showCover { RelayState(relay: pad.coverRelay) }
            }
            if showCover { BatterySection(batteries: pad.coverRelay.batteries) }
            Section {
                Toggle(isOn: $syncPlugs) {
                    Text("Synchroniser les prises")
                    Text("Recale les boutons dustyPad sur l'état réel des prises de Domicile.")
                }
                .onChange(of: syncPlugs) { pad.plugSync.settingChanged() }
                if syncPlugs {
                    Picker(selection: $autoSyncPlugs) {
                        Text("Manuelle").tag(false)
                        Text("Toutes les 10 s").tag(true)
                    } label: {
                        Text("Mise à jour")
                        Text("Manuelle : aussi à chaque appui sur le bouton d'une prise, au démarrage, au réveil de l'iPad et au lancement de dustyPad.")
                    }
                    PlugRow(plugs: pad.plugSync)
                }
            }
            AudioOutputSection(outputs: pad.audioOutputs)
            VinylSection(outputs: pad.audioOutputs, plugs: pad.plugSync, listener: pad.coverRelay.vinyl)
            if showCover { PlaylistSection(adder: pad.coverRelay.vinyl.adder) }
        }
    }
}

/// Batteries affichées dans le bloc « Système », avec le nom à montrer sur le pad.
private struct BatterySection: View {
    @ObservedObject var batteries: Batteries

    var body: some View {
        Section {
            ForEach(batteries.connected, id: \.name) { row($0.name, detail: "\($0.percent) %") }
            ForEach(batteries.disconnected, id: \.self) { row($0, detail: "Déconnecté") }
        } header: {
            Text("Batteries")
            Text("Appareils affichés dans le bloc « Système » de dustyPad eLe. Choisis un nom court : la place est limitée.")
        }
        .onAppear { batteries.refresh() }
    }

    private func row(_ name: String, detail: String) -> some View {
        HStack {
            Toggle(isOn: Binding(get: { !batteries.hidden.contains(name) },
                                 set: { batteries.setShown($0, name: name) })) {
                Text(name)
                Text(detail)
            }
            .toggleStyle(.checkbox)
            Spacer()
            TextField("Nom sur le pad", text: Binding(get: { batteries.labels[name] ?? "" },
                                                       set: { batteries.setLabel($0, name: name) }), prompt: Text(name))
                .labelsHidden()
                .frame(width: 130)
                .disabled(batteries.hidden.contains(name))
        }
    }
}

/// Sorties audio autorisées, avec celles qui sont exclues mais débranchées.
private struct AudioOutputSection: View {
    @ObservedObject var outputs: AudioOutputs

    var body: some View {
        Section {
            ForEach(outputs.available) { row($0.uid, $0.name, isConnected: true) }
            ForEach(disconnected, id: \.key) { row($0.key, $0.value, isConnected: false) }
        } header: {
            Text("Sorties audio")
            Text("Une sortie décochée n'est jamais utilisée : le bouton « Sortie audio » de dustyPad la saute, et le Mac la quitte aussitôt.")
        }
    }

    private var disconnected: [(key: String, value: String)] {
        outputs.excluded.filter { item in !outputs.available.contains { $0.uid == item.key } }.sorted { $0.value < $1.value }
    }

    private func row(_ uid: String, _ name: String, isConnected: Bool) -> some View {
        Toggle(isOn: Binding(get: { outputs.isAllowed(uid) },
                             set: { outputs.setAllowed($0, uid: uid, name: name) })) {
            Text(name)
            if !isConnected { Text("Débranchée") }
        }
        .toggleStyle(.checkbox)
        .disabled(outputs.isAllowed(uid) && !outputs.canExclude(uid))
    }
}

/// Mode Vinyle, avec la sortie et la prise de l'ampli.
private struct VinylSection: View {
    @ObservedObject var outputs: AudioOutputs
    let plugs: PlugSync
    @ObservedObject var listener: VinylListener

    @AppStorage(Prefs.showCover) private var showCover = false
    @AppStorage(Prefs.recognizeVinyl) private var recognizeVinyl = false
    @AppStorage(Prefs.syncPlugs) private var syncPlugs = false
    @AppStorage(Prefs.ampPlug) private var ampPlug = ""
    @State private var plugNames: [String] = []

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { outputs.isVinyl }, set: { isOn in
                outputs.setVinyl(isOn)
                plugs.update()
            })) {
                Text("Mode Vinyle")
                Text("Met Music en pause et envoie le son du Mac ailleurs que sur l'ampli : casque Bluetooth connecté, sinon haut-parleurs.")
            }
            .disabled(outputs.amp == nil)
            Picker("Sortie de l'ampli", selection: Binding(
                get: { outputs.amp?.uid ?? "" },
                set: { uid in outputs.setAmp(outputs.available.first { $0.uid == uid }) })) {
                Text("Choisir…").tag("")
                ForEach(outputs.available) { Text($0.name).tag($0.uid) }
                if let amp = outputs.amp, !outputs.available.contains(where: { $0.uid == amp.uid }) {
                    Text("\(amp.name) (débranchée)").tag(amp.uid)
                }
            }
            .disabled(outputs.isVinyl)
            if syncPlugs {
                Picker(selection: $ampPlug) {
                    Text("Aucune").tag("")
                    ForEach(plugChoices, id: \.self) { Text($0).tag($0) }
                } label: {
                    Text("Prise de l'ampli")
                    Text("L'éteindre quitte le mode Vinyle.")
                }
            }
            if showCover {
                Toggle(isOn: $recognizeVinyl) {
                    Text("Reconnaître le disque")
                    Text("Affiche le titre et la pochette dans dustyPad eLe. Le micro du Mac écoute quelques secondes de temps en temps, avec le raccourci « \(VinylListener.shortcut) ».")
                }
                .onChange(of: recognizeVinyl) { listener.settingChanged() }
                if recognizeVinyl {
                    LabeledContent("Disque", value: listener.message)
                }
            }
        } header: {
            Text("Platine vinyle")
        }
        .onAppear { plugNames = ((try? DustyPad.load().plugs) ?? []).map(\.name).filter { $0 != PlugSync.vinylName } }
    }

    /// La prise choisie reste proposée même si son bouton a disparu de dustyPad.
    private var plugChoices: [String] {
        ampPlug.isEmpty || plugNames.contains(ampPlug) ? plugNames : [ampPlug] + plugNames
    }
}

/// Playlists où le bouton + du pad range les morceaux.
private struct PlaylistSection: View {
    @ObservedObject var adder: PlaylistAdder

    @AppStorage(Prefs.vinylPlaylist) private var vinylPlaylist = ""
    @AppStorage(Prefs.musicPlaylist) private var musicPlaylist = ""

    var body: some View {
        Section {
            picker("En mode Vinyle", detail: "Le morceau est ajouté à la playlist suivante.", selection: $vinylPlaylist)
            picker("Hors mode Vinyle", detail: "Le morceau lu dans Music est ajouté à la playlist suivante.", selection: $musicPlaylist)
        } header: {
            Text("Ajouter à une playlist")
            Text("Avec le bouton + de l'iPad.")
        }
        .onAppear { adder.refresh() }
    }

    private func picker(_ title: String, detail: String, selection: Binding<String>) -> some View {
        Picker(selection: selection) {
            Text("Aucune").tag("")
            ForEach(adder.playlists) { Text($0.name).tag($0.id) }
            if !selection.wrappedValue.isEmpty, !adder.playlists.contains(where: { $0.id == selection.wrappedValue }) {
                Text(adder.playlists.isEmpty ? "Lecture des playlists…" : "Playlist introuvable").tag(selection.wrappedValue)
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

private struct PlugRow: View {
    @ObservedObject var plugs: PlugSync

    var body: some View {
        LabeledContent {
            Button("Actualiser") { plugs.update() }.disabled(plugs.isRunning)
        } label: {
            Text(plugs.summary).foregroundStyle(.secondary)
        }
    }
}

private struct RelayState: View {
    @ObservedObject var relay: CoverRelay

    var body: some View {
        LabeledContent("État", value: relay.problem.map { "Échec : \($0)" } ?? (relay.isReady ? "Actif" : "Démarrage…"))
    }
}

/// Version de dustyPad installée, et nouvelle version éventuelle.
private struct UpdateRow: View {
    @ObservedObject var updates: DustyPadUpdates

    var body: some View {
        LabeledContent {
            if updates.available != nil { Button("Voir") { updates.openPage() } }
            Button("Vérifier") { updates.check() }.disabled(updates.isChecking)
        } label: {
            Text("dustyPad \(updates.installed ?? "")")
            if let release = updates.available {
                Text("Version \(release.version) disponible. À installer à la main, après avoir vérifié les extensions.")
            } else {
                Text(updates.isChecking ? "Recherche…" : "\(updates.message). Recherche une nouvelle version chaque jour, sans l'installer.")
            }
            if updates.isUntested { Text("Extensions testées avec la version \(DustyPadUpdates.testedVersion).") }
        }
    }
}

struct GeneralSettings: View {
    let pad: PadController

    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle("Ouvrir au démarrage", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
            }
            Section { UpdateRow(updates: pad.updates) }
            Section {
                LabeledContent("Guide de configuration de l'iPad") {
                    Button("Ouvrir") { GuideWindow.show(pad: pad) }
                }
                LabeledContent("Journal") {
                    Button("Ouvrir") { NSWorkspace.shared.open(PadController.logFile) }
                }
                LabeledContent("Version de MyPadDock", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            opensAtLogin = SMAppService.mainApp.status == .enabled // modifiable aussi dans Réglages Système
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
