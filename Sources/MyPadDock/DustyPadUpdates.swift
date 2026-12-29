import AppKit
import UserNotifications

/// Surveille les nouvelles versions de dustyPad sur GitHub et prévient, sans jamais rien télécharger ni installer.
final class DustyPadUpdates: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    /// Dernière version de dustyPad avec laquelle les extensions ont été testées. À changer après chaque adaptation.
    static let testedVersion = "1.10.2"

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    @Published private(set) var installed: String?
    /// Version plus récente que celle installée.
    @Published private(set) var available: Release?
    @Published private(set) var isChecking = false
    /// Résultat de la dernière recherche, affiché dans les réglages.
    @Published private(set) var message = "Pas encore vérifié"

    /// Vrai si dustyPad a changé de version depuis le dernier test des extensions.
    var isUntested: Bool { installed != nil && installed != Self.testedVersion }

    private static let releases = "https://github.com/mknarciso/dustypad-releases/releases"
    private static let latest = URL(string: "https://api.github.com/repos/mknarciso/dustypad-releases/releases/latest")!
    private static let interval = 24 * 3600.0
    private var lastSuccess: Date?
    private var log: (String) -> Void = { _ in }

    /// `log` est appelé sur le thread principal.
    func start(log: @escaping (String) -> Void) {
        self.log = log
        installed = Self.installedVersion()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.check() }
        // Passage chaque heure : une recherche manquée (Mac endormi, réseau absent) est vite rattrapée.
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            guard let self, Date().timeIntervalSince(self.lastSuccess ?? .distantPast) >= Self.interval else { return }
            self.check()
        }
    }

    /// Cherche la dernière version publiée. À appeler sur le thread principal.
    func check() {
        guard !isChecking else { return }
        installed = Self.installedVersion()
        guard let installed else {
            available = nil
            message = "dustyPad est introuvable"
            return
        }
        if let known = available, !Self.isNewer(known.version, than: installed) { available = nil } // installée entre-temps
        isChecking = true
        if let version = Prefs.simulatedUpdate, let page = URL(string: Self.releases) {
            finish(Release(version: version, page: page), installed: installed)
            return
        }
        var request = URLRequest(url: Self.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("update-check", forHTTPHeaderField: "User-Agent") // GitHub en exige un ; rien de personnel
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let isValid = (response as? HTTPURLResponse)?.statusCode == 200
            let release = isValid ? data.flatMap(Self.parse) : nil
            DispatchQueue.main.async { self.finish(release, installed: installed) }
        }.resume()
    }

    /// Ouvre la page de la nouvelle version, ou la liste des versions.
    func openPage() {
        NSWorkspace.shared.open(available?.page ?? URL(string: Self.releases)!)
    }

    private func finish(_ release: Release?, installed: String) {
        isChecking = false
        guard let release else {
            message = "Vérification impossible"
            return
        }
        lastSuccess = Date()
        message = "Vérifié à \(Date().formatted(date: .omitted, time: .shortened))"
        available = Self.isNewer(release.version, than: installed) ? release : nil
        guard let available else { return }
        if Prefs.simulatedUpdate != nil {
            notify(available) // sans la retenir comme annoncée
            return
        }
        guard Prefs.announcedDustyPad != available.version else { return }
        Prefs.announcedDustyPad = available.version // une seule annonce par version
        log("dustyPad \(available.version) est disponible (\(installed) installé)")
        notify(available)
    }

    private func notify(_ release: Release) {
        let content = UNMutableNotificationContent()
        content.title = "dustyPad \(release.version) est disponible"
        content.body = "Vérifie que les extensions de MyPadDock sont compatibles avant de l'installer."
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "dustypad-\(release.version)", content: content, trigger: nil))
    }

    // MARK: Notifications

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { self.openPage() }
        completionHandler()
    }

    // MARK: Versions

    /// Lue dans le fichier : `Bundle` garderait l'ancienne valeur en mémoire après une mise à jour.
    private static func installedVersion() -> String? {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: DustyPad.bundleIdentifier),
              let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    static func parse(_ data: Data) -> Release? {
        struct Answer: Decodable { let tag_name: String, html_url: String }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        let version = answer.tag_name.hasPrefix("v") ? String(answer.tag_name.dropFirst()) : answer.tag_name
        guard version.range(of: #"^\d+(\.\d+)+$"#, options: .regularExpression) != nil else { return nil }
        // N'ouvrir que la page officielle, quoi que contienne la réponse.
        let page = answer.html_url.hasPrefix(releases + "/") ? answer.html_url : releases
        return URL(string: page).map { Release(version: version, page: $0) }
    }

    static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }
}
