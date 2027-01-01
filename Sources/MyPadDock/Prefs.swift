import Foundation

/// Réglages enregistrés dans UserDefaults (la fenêtre les modifie via @AppStorage).
enum Prefs {
    static let host = "host"
    static let followVolume = "followVolume"
    static let volume = "volume"
    static let followSleep = "followSleep"
    static let followScreenSaver = "followScreenSaver"
    static let syncPlugs = "syncPlugs"
    static let autoSyncPlugs = "autoSyncPlugs"
    static let showCover = "showCover"
    static let ampPlug = "ampPlug"
    static let recognizeVinyl = "recognizeVinyl"
    static let vinylPlaylist = "vinylPlaylist"
    static let musicPlaylist = "musicPlaylist"
    private static let ampUID = "ampOutput"
    private static let ampLabel = "ampOutputName"
    private static let vinyl = "vinylMode"
    private static let names = "padNames"
    private static let announced = "announcedDustyPad"
    private static let excluded = "excludedOutputs"
    private static let batteryNames = "batteryLabels"
    private static let batteriesOff = "hiddenBatteries"

    private static let store = UserDefaults.standard

    static func registerDefaults() {
        store.register(defaults: [
            host: "", followVolume: true, volume: "", followSleep: true, syncPlugs: false, autoSyncPlugs: false,
            showCover: false, followScreenSaver: false, ampPlug: "",
            recognizeVinyl: false, vinylPlaylist: "", musicPlaylist: "",
        ])
    }

    /// Noms des iPad déjà joints, par adresse.
    static var padNames: [String: String] {
        get { store.dictionary(forKey: names) as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: names) }
    }

    /// Noms des sorties audio à ne jamais utiliser, par identifiant Core Audio.
    static var excludedOutputs: [String: String] {
        get { store.dictionary(forKey: excluded) as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: excluded) }
    }

    /// Sortie audio reliée à l'ampli, évitée en mode Vinyle.
    static var ampOutput: (uid: String, name: String)? {
        get { store.string(forKey: ampUID).map { ($0, store.string(forKey: ampLabel) ?? $0) } }
        set {
            store.set(newValue?.uid, forKey: ampUID)
            store.set(newValue?.name, forKey: ampLabel)
        }
    }

    /// Conservé pour retrouver le mode après un redémarrage de MyPadDock.
    static var isVinyl: Bool {
        get { store.bool(forKey: vinyl) }
        set { store.set(newValue, forKey: vinyl) }
    }

    /// Nom de la prise de l'ampli dans « home STATUS », ou `nil` si elle n'est pas choisie.
    static var currentAmpPlug: String? {
        store.string(forKey: ampPlug).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Identifiant de la playlist où ranger les morceaux dans ce mode, ou `nil` si elle n'est pas choisie.
    static func playlist(isVinyl: Bool) -> String? {
        store.string(forKey: isVinyl ? vinylPlaylist : musicPlaylist).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Noms choisis pour les batteries affichées sur le pad, par nom d'appareil.
    static var batteryLabels: [String: String] {
        get { store.dictionary(forKey: batteryNames) as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: batteryNames) }
    }

    /// Appareils dont la batterie ne doit pas apparaître sur le pad.
    static var hiddenBatteries: [String] {
        get { store.stringArray(forKey: batteriesOff) ?? [] }
        set { store.set(newValue, forKey: batteriesOff) }
    }

    /// Dernière version de dustyPad annoncée par une notification.
    static var announcedDustyPad: String? {
        get { store.string(forKey: announced) }
        set { store.set(newValue, forKey: announced) }
    }

    /// Version fictive à annoncer, pour voir le rendu. Donnée au lancement (`-simulateUpdate 1.11.0`), jamais enregistrée.
    static var simulatedUpdate: String? { store.string(forKey: "simulateUpdate") }

    static var currentHost: String {
        (store.string(forKey: host) ?? "").trimmingCharacters(in: .whitespaces)
    }
    static var currentVolume: String? {
        guard store.bool(forKey: followVolume),
              let name = store.string(forKey: volume), !name.isEmpty else { return nil }
        return name
    }
    static var followsSleep: Bool { store.bool(forKey: followSleep) }
    static var followsScreenSaver: Bool { store.bool(forKey: followScreenSaver) }
    static var syncsPlugs: Bool { store.bool(forKey: syncPlugs) }
    static var autoSyncsPlugs: Bool { store.bool(forKey: autoSyncPlugs) }
    static var showsCover: Bool { store.bool(forKey: showCover) }
    static var recognizesVinyl: Bool { store.bool(forKey: recognizeVinyl) }
}

enum Volumes {
    /// Noms des volumes montés, sans le disque système.
    static func mounted() -> [String] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
        return urls.filter { $0.path.hasPrefix("/Volumes/") }.map(\.lastPathComponent).sorted()
    }

    static func isMounted(_ name: String) -> Bool { mounted().contains(name) }
}
