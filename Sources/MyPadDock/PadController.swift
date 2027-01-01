import AppKit

/// Traduit les événements du Mac en ordres pour l'iPad.
final class PadController: ObservableObject {
    static let shared = PadController()

    @Published private(set) var status = PadStatus.unknown
    @Published private(set) var volumes = Volumes.mounted()

    static let logFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MyPadDock.log")

    private static let logDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private let queue = DispatchQueue(label: "paddock.orders") // un seul ordre à la fois
    private let lock = NSLock()
    private var latestOrder = 0
    private var checking = false
    private var screenSaverIsRunning = false
    /// Vrai si c'est l'économiseur qui a endormi l'iPad : lui seul doit alors le réveiller.
    private var sleptByScreenSaver = false
    private let activity: NSObjectProtocol
    let plugSync = PlugSync()
    let coverRelay = CoverRelay()
    let updates = DustyPadUpdates()
    let audioOutputs = AudioOutputs()
    private let shazam = ShazamApp()

    init() {
        Prefs.registerDefaults()
        // Sans cela, macOS peut ralentir une app en arrière-plan et retarder les ordres.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Suivi du dock et de la veille")
        observe(NSWorkspace.didMountNotification) { [weak self] in self?.volumeChanged($0, mounted: true) }
        observe(NSWorkspace.didUnmountNotification) { [weak self] in self?.volumeChanged($0, mounted: false) }
        observe(NSWorkspace.willSleepNotification) { [weak self] _ in self?.macWillSleep("Veille du Mac") }
        observe(NSWorkspace.willPowerOffNotification) { [weak self] _ in self?.macWillSleep("Arrêt du Mac") }
        observe(NSWorkspace.didWakeNotification) { [weak self] _ in self?.macDidWake() }
        observe(NSWorkspace.screensDidWakeNotification) { [weak self] _ in self?.wakeAfterScreenSaver() }
        observeScreenSaver("didstart") { [weak self] in self?.screenSaverDidStart() }
        observeScreenSaver("didstop") { [weak self] in
            self?.screenSaverIsRunning = false
            self?.wakeAfterScreenSaver()
        }

        // Au redémarrage, dustyPad oublie l'état de ses boutons.
        observe(NSWorkspace.didLaunchApplicationNotification) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == DustyPad.bundleIdentifier {
                self?.plugSync.update(after: 5, attempts: 3)
                self?.updates.check() // sa version a pu changer
            }
        }
        plugSync.start(isPaused: { [weak self] in self?.status == .asleep },
                       vinylState: { [weak self] plugs in
                           guard let self else { return false }
                           if let name = Prefs.currentAmpPlug, let isOn = plugs[name] {
                               self.audioOutputs.ampPlugRead(isOn: isOn)
                           }
                           return self.audioOutputs.isVinyl
                       },
                       log: { [weak self] in self?.log($0) })

        coverRelay.start(log: { [weak self] in self?.log($0) })
        updates.start(log: { [weak self] in self?.log($0) })
        audioOutputs.start(log: { [weak self] in self?.log($0) })
        shazam.start(mode: audioOutputs.$isVinyl, log: { [weak self] in self?.log($0) })
        coverRelay.vinyl.adder.start(log: { [weak self] in self?.log($0) })
        coverRelay.vinyl.start(mode: audioOutputs.$isVinyl, log: { [weak self] in self?.log($0) })

        // Volume déjà là au lancement : aucun montage ne sera signalé.
        if let volume = Prefs.currentVolume, Volumes.isMounted(volume) {
            order(.wake, reason: "\(volume) déjà présent")
        } else {
            refresh()
            plugSync.update(after: 3, attempts: 3)
        }
    }

    private func observe(_ name: Notification.Name, _ action: @escaping (Notification) -> Void) {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: name, object: nil, queue: .main, using: action)
    }

    /// Notifications envoyées par macOS, non documentées par Apple.
    private func observeScreenSaver(_ event: String, _ action: @escaping () -> Void) {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screensaver.\(event)"), object: nil, queue: .main) { _ in action() }
    }

    // MARK: Événements du Mac

    private func volumeChanged(_ note: Notification, mounted: Bool) {
        volumes = Volumes.mounted()
        guard let volume = Prefs.currentVolume,
              let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL,
              url.path == "/Volumes/\(volume)" else { return }
        if mounted {
            order(.wake, reason: "\(volume) branché")
        } else {
            order(.sleep, reason: "\(volume) débranché", attempts: 3)
        }
    }

    /// Bloque volontairement : le Mac attend la fin de cet appel pour s'endormir.
    private func macWillSleep(_ reason: String) {
        guard Prefs.followsSleep else { return }
        _ = newOrder()
        log(reason)
        let result = queue.sync { PadClient.run(.sleep, timeout: 6) }
        finish(.sleep, result)
    }

    private func macDidWake() {
        guard Prefs.followsSleep else { return }
        if let volume = Prefs.currentVolume, !Volumes.isMounted(volume) { return }
        order(.wake, reason: "Réveil du Mac", after: 2) // le temps que le Wi-Fi revienne
    }

    /// Vérifie d'abord l'état réel : un iPad déjà endormi à la main ne doit pas être réveillé ensuite.
    private func screenSaverDidStart() {
        screenSaverIsRunning = true
        guard Prefs.followsScreenSaver else { return }
        queue.async {
            let result = PadClient.run(.check)
            DispatchQueue.main.async {
                guard self.screenSaverIsRunning else { return }
                if case .success(.asleep) = result {
                    self.status = .asleep
                    return
                }
                self.sleptByScreenSaver = true
                self.order(.sleep, reason: "Économiseur d'écran", attempts: 3)
            }
        }
    }

    /// Attend que l'écran du Mac soit rallumé : l'économiseur peut aussi s'arrêter parce que l'écran s'éteint.
    private func wakeAfterScreenSaver() {
        guard sleptByScreenSaver, !screenSaverIsRunning, CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        sleptByScreenSaver = false
        if let volume = Prefs.currentVolume, !Volumes.isMounted(volume) { return }
        order(.wake, reason: "Fin de l'économiseur d'écran")
    }

    // MARK: Ordres

    /// Envoie un ordre, en réessayant toutes les 3 s ; un ordre plus récent le remplace.
    func order(_ command: PadClient.Command, reason: String, after delay: Double = 0, attempts: Int = 10) {
        let id = newOrder()
        log(reason)
        attempt(command, id: id, left: attempts, after: delay)
    }

    /// Exécute l'ordre d'une adresse `mypaddock://`. Seuls la veille et le mode Vinyle sont acceptés :
    /// n'importe quelle app peut en ouvrir une.
    func open(_ url: URL) {
        switch (url.scheme?.lowercased(), url.host(), url.path()) {
        case ("mypaddock", "sleep", _): order(.sleep, reason: "Demande depuis un raccourci", attempts: 1)
        case ("mypaddock", "vinyl", "/on"): audioOutputs.setVinyl(true)
        case ("mypaddock", "vinyl", "/off"): audioOutputs.setVinyl(false)
        default: log("Adresse inconnue ignorée")
        }
    }

    private func attempt(_ command: PadClient.Command, id: Int, left: Int, after delay: Double) {
        queue.asyncAfter(deadline: .now() + delay) { [self] in
            guard isLatest(id) else { return }
            let result = PadClient.run(command)
            if case .failure(let error) = result, error.retryable, left > 1 {
                DispatchQueue.main.async { self.status = .failed(error.message) }
                attempt(command, id: id, left: left - 1, after: 3)
            } else {
                DispatchQueue.main.async { self.finish(command, result) }
            }
        }
    }

    private func finish(_ command: PadClient.Command, _ result: Result<PadStatus, PadError>) {
        switch result {
        case .success(let newStatus):
            status = newStatus
            switch command {
            case .sleep: log("iPad en veille")
            case .openPage: log("Page ouverte dans Safari, sur l'iPad")
            case .check, .wake: log("iPad réveillé")
            }
            if command == .wake { plugSync.update(after: 3, attempts: 3) } // les prises ont pu changer entre-temps
        case .failure(let error):
            status = .failed(error.message)
            log("Échec : \(error.message)")
        }
    }

    /// Relit l'état de l'iPad sans le modifier ni annuler un ordre en attente.
    func refresh() {
        guard !checking else { return }
        checking = true
        volumes = Volumes.mounted()
        queue.async {
            let result = PadClient.run(.check)
            DispatchQueue.main.async {
                self.checking = false
                switch result {
                case .success(let status): self.status = status
                case .failure(let error): self.status = .failed(error.message)
                }
            }
        }
    }

    /// Enregistre l'adresse choisie et vérifie aussitôt la connexion.
    func activate(host: String) {
        UserDefaults.standard.set(host, forKey: Prefs.host)
        status = .unknown
        log("Adresse activée : \(host)")
        refresh()
    }

    /// Fonctionne aussi quand dustyPad tourne déjà : il réaffiche alors sa fenêtre.
    func openDustyPad() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: DustyPad.bundleIdentifier) else {
            log("dustyPad est introuvable")
            return
        }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { self.log("Ouverture de dustyPad : \(error.localizedDescription)") }
        }
    }

    func configureAccess() {
        do {
            try PadClient.configureAccess()
            log("Configuration de l'accès dans le Terminal")
        } catch {
            log("Échec : \((error as? PadError)?.message ?? error.localizedDescription)")
        }
    }

    private func newOrder() -> Int { lock.withLock { latestOrder += 1; return latestOrder } }
    private func isLatest(_ id: Int) -> Bool { lock.withLock { id == latestOrder } }

    // MARK: Journal

    /// À appeler sur le thread principal.
    func log(_ text: String) {
        let line = "\(Self.logDate.string(from: Date()))  \(text)\n"
        if let file = try? FileHandle(forWritingTo: Self.logFile) {
            defer { try? file.close() }
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: Data(line.utf8))
        } else {
            try? line.write(to: Self.logFile, atomically: true, encoding: .utf8)
        }
    }
}
