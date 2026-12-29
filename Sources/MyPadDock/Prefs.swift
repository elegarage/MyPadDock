import Foundation

/// Réglages enregistrés dans UserDefaults (la fenêtre les modifie via @AppStorage).
enum Prefs {
    static let host = "host"
    static let followVolume = "followVolume"
    static let volume = "volume"
    static let followSleep = "followSleep"
    static let delay = "delay"
    static let syncPlugs = "syncPlugs"
    static let autoSyncPlugs = "autoSyncPlugs"
    static let showCover = "showCover"
    private static let names = "padNames"

    private static let store = UserDefaults.standard

    static func registerDefaults() {
        store.register(defaults: [
            host: "", followVolume: true, volume: "", followSleep: true, delay: 1.0, syncPlugs: false, autoSyncPlugs: false,
            showCover: false,
        ])
    }

    /// Noms des iPad déjà joints, par adresse.
    static var padNames: [String: String] {
        get { store.dictionary(forKey: names) as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: names) }
    }

    static var currentHost: String {
        (store.string(forKey: host) ?? "").trimmingCharacters(in: .whitespaces)
    }
    static var currentVolume: String? {
        guard store.bool(forKey: followVolume),
              let name = store.string(forKey: volume), !name.isEmpty else { return nil }
        return name
    }
    static var followsSleep: Bool { store.bool(forKey: followSleep) }
    static var syncsPlugs: Bool { store.bool(forKey: syncPlugs) }
    static var autoSyncsPlugs: Bool { store.bool(forKey: autoSyncPlugs) }
    static var showsCover: Bool { store.bool(forKey: showCover) }
    static var currentDelay: Double { min(max(store.double(forKey: delay), 0), 60) }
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
