import Combine
import Foundation

/// En mode Vinyle, remplace Music sur le pad par le disque qui tourne.
///
/// La reconnaissance passe par un raccourci qui écoute quelques secondes avec le micro du Mac, puis s'arrête.
/// Elle n'a lieu que si une page du pad est affichée : un iPad en veille ne demande plus rien.
final class VinylListener: ObservableObject {
    static let shortcut = "vinyl LISTEN"
    /// Début de la clé d'une pochette de vinyle, à la place du nom de l'app.
    static let artworkPrefix = "Vinyl|"

    /// Ce que le pad affiche en mode Vinyle.
    struct Display: Equatable {
        var title = "Platine vinyle"
        var artist = ""
        var artworkKey = ""
        /// Album supposé, pour retrouver la bonne version au catalogue.
        var album: String?
        /// Vrai si un morceau est reconnu : le disque tourne alors sur le pad.
        var isHeard = false
        /// Durée du morceau, en secondes.
        var duration: Int?
    }

    /// État affiché dans les réglages.
    @Published private(set) var message = ""
    /// Vrai si une écoute peut être demandée tout de suite.
    @Published private(set) var canSync = false

    /// Le pad interroge le Mac toutes les 4 s quand sa page est visible.
    private static let padTimeout = 30.0
    /// Attentes après une écoute sans résultat, de plus en plus longues.
    private static let missDelays = [30.0, 60, 120, 180, 180, 180, 180, 180, 180, 600]
    /// Écoutes sans résultat avant d'effacer le morceau affiché.
    private static let maxMisses = 3
    /// Une vraie écoute dure au moins 4 s : plus court, macOS l'a refusée.
    private static let refusalTime = 2.0
    /// Durée du blocage avant d'agir, pour ne pas couper une écoute lancée ailleurs : aucune ne dépasse 25 s.
    private static let refusalDelay = 28.0

    /// Range le morceau affiché dans une playlist.
    let adder = PlaylistAdder()

    private let lock = NSLock()
    private var display: Display?
    private var cover: (key: String, image: Data)?
    /// Vrai pendant une écoute, ou `nil` si la reconnaissance est désactivée.
    private var padSync: Bool?

    private var log: (String) -> Void = { _ in }
    private var modeWatcher: AnyCancellable?
    private var isVinyl = false
    private var record = VinylRecord()
    private var misses = 0
    private var hasFailed = false
    /// Date du premier refus de la série en cours.
    private var refusedSince: Date?
    /// Vrai après un déblocage, jusqu'à la prochaine écoute acceptée : un seul essai par série.
    private var hasUnblocked = false
    private var lastPadRequest = Date.distantPast
    private var isWaitingForPad = false
    /// Change à chaque arrêt : une écoute plus ancienne est alors ignorée.
    private var session = 0
    /// Change à chaque écoute programmée : seule la dernière compte.
    private var turn = 0
    private var isListening = false {
        didSet { updatePadSync() }
    }

    /// À appeler sur le thread principal. `log` est appelé sur ce même thread.
    func start(mode: Published<Bool>.Publisher, log: @escaping (String) -> Void) {
        self.log = log
        modeWatcher = mode.removeDuplicates().sink { [weak self] isOn in
            self?.isVinyl = isOn
            self?.settingChanged()
        }
    }

    /// Repart de zéro. À appeler sur le thread principal quand le mode ou l'option change.
    func settingChanged() {
        session += 1
        isListening = false
        record = VinylRecord()
        misses = 0
        hasFailed = false
        refusedSince = nil
        hasUnblocked = false
        isWaitingForPad = false
        let listens = isVinyl && Prefs.recognizesVinyl
        show(isVinyl ? Display(artist: listens ? "Écoute en cours…" : "") : nil, cover: nil)
        updatePadSync()
        message = listens ? "Écoute en cours…" : "Démarre avec le mode Vinyle"
        if listens { schedule(after: 5) } // le temps que Music se taise
    }

    // MARK: Réponses au pad, hors du thread principal

    /// Remplace la réponse de dustyPad en mode Vinyle, sinon renvoie `nil`.
    func nowPlaying() -> Data? {
        let (display, sync) = lock.withLock { (self.display, self.padSync) }
        guard let display else { return nil }
        DispatchQueue.main.async { self.padAsked() }
        var answer: [String: Any] = [
            "app": VinylScript.appName, "playing": display.isHeard || sync == nil, "track": display.title, "artist": display.artist, "artKey": display.artworkKey,
            VinylScript.heardField: display.isHeard,
        ]
        answer[VinylScript.durationField] = display.duration
        answer[VinylScript.syncField] = sync
        if display.isHeard {
            let song = VinylSong(artist: display.artist, title: display.title)
            answer[PlaylistScript.stateField] = adder.state(of: song)?.rawValue
        }
        return try? JSONSerialization.data(withJSONObject: ["now_playing": answer])
    }

    /// Ajoute le morceau reconnu à la playlist. Sans effet si aucun morceau n'est reconnu.
    func addToPlaylist() {
        guard let display = lock.withLock({ self.display }), display.isHeard else { return }
        adder.add(VinylSong(artist: display.artist, title: display.title), album: display.album)
    }

    /// Retire le morceau reconnu de la playlist. Sans effet si le disque est passé à un autre titre depuis la confirmation.
    func removeFromPlaylist(_ title: String) {
        guard let display = lock.withLock({ self.display }), display.isHeard, display.title == title else { return }
        adder.remove(VinylSong(artist: display.artist, title: display.title))
    }

    /// Écoute tout de suite, à la demande du pad ou des réglages. Sans effet si une écoute est déjà en cours.
    func sync() {
        DispatchQueue.main.async { [self] in
            guard isVinyl, Prefs.recognizesVinyl, !isListening else { return }
            lastPadRequest = Date()
            isWaitingForPad = false
            misses = 0
            record.expectChange()
            isListening = true // dès maintenant, pour que le pad le montre sans attendre
            schedule(after: 0)
        }
    }

    /// Pochette du disque, si la clé demandée est bien la sienne.
    func artwork(key: String) -> Data? {
        lock.withLock { cover?.key == key ? cover?.image : nil }
    }

    private func updatePadSync() {
        let state = isVinyl && Prefs.recognizesVinyl ? isListening : nil
        lock.withLock { padSync = state }
        canSync = state == false
    }

    private func show(_ new: Display?, cover newCover: (key: String, image: Data)?) {
        lock.withLock {
            display = new
            cover = newCover
        }
    }

    // MARK: Écoutes, sur le thread principal

    private func padAsked() {
        lastPadRequest = Date()
        guard isWaitingForPad else { return }
        isWaitingForPad = false
        schedule(after: 0)
    }

    private func schedule(after delay: TimeInterval) {
        let id = session
        turn += 1
        let order = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, id == self.session, order == self.turn else { return }
            guard Date().timeIntervalSince(self.lastPadRequest) < Self.padTimeout else {
                self.isWaitingForPad = true
                self.isListening = false
                self.message = "En pause : le pad n'est pas affiché"
                return
            }
            Task { @MainActor in await self.listen(id) }
        }
    }

    @MainActor private func listen(_ id: Int) async {
        isListening = true
        let begin = Date()
        let result = await Self.runShortcut()
        let end = Date()
        guard id == session else { return }
        defer { if id == session { isListening = false } }

        guard case .success(let text) = result, let song = VinylSong(text: text) else {
            if case .failure(let error) = result {
                failed(error.message)
                if end.timeIntervalSince(begin) < Self.refusalTime {
                    if await unblock(since: begin) {
                        if id == session { schedule(after: 1) }
                        return
                    }
                    guard id == session else { return }
                    missed()
                    return
                }
            }
            accepted()
            missed()
            return
        }
        accepted()
        misses = 0
        hasFailed = false

        var next = record
        let matches = next.needsSearch(song) ? (try? await VinylCatalog.search(song)) ?? [] : []
        next.hear(song, matches: matches, during: begin...end)
        if next.album?.id != record.album?.id { next.tracks = [] }
        if let album = next.album, next.tracks.isEmpty { next.tracks = (try? await VinylCatalog.tracks(of: album)) ?? [] }
        let image = await cover(for: next.album)
        guard id == session else { return }

        report(from: record, to: next)
        record = next
        if let song = next.song {
            show(Display(title: song.title, artist: song.artist, artworkKey: image?.key ?? "", album: next.album?.name,
                         isHeard: true, duration: next.duration.map { Int($0) }), cover: image)
        }
        schedule(after: next.delay(at: Date()))
    }

    private func accepted() {
        refusedSince = nil
        hasUnblocked = false
    }

    /// Redémarre le service de reconnaissance de macOS s'il refuse les écoutes depuis un moment.
    ///
    /// Il lui arrive de croire sans fin qu'une écoute est en cours. Il ignore alors un arrêt normal, d'où l'arrêt forcé ;
    /// macOS le relance à l'écoute suivante. Renvoie vrai s'il faut réessayer.
    @MainActor private func unblock(since begin: Date) async -> Bool {
        let first = refusedSince ?? begin
        refusedSince = first
        guard !hasUnblocked, begin.timeIntervalSince(first) >= Self.refusalDelay else { return false }
        let isDone = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                // Un raccourci supprimé échoue aussi vite : le service n'y est pour rien.
                let names = Self.output("/usr/bin/shortcuts", ["list"])?.components(separatedBy: "\n") ?? []
                continuation.resume(returning: names.contains(Self.shortcut)
                    && Self.output("/usr/bin/killall", ["-9", "shazamd"]) != nil)
            }
        }
        guard isDone else { return false }
        hasUnblocked = true
        refusedSince = nil
        log("Platine vinyle : reconnaissance bloquée, service shazamd redémarré")
        return true
    }

    /// Bloquant. Renvoie la sortie de la commande, ou `nil` si elle a échoué.
    private static func output(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    private func cover(for album: VinylAlbum?) async -> (key: String, image: Data)? {
        guard let album else { return nil }
        let key = Self.artworkPrefix + String(album.id)
        if let image = artwork(key: key) { return (key, image) }
        return (try? await VinylCatalog.cover(of: album)).flatMap { $0 }.map { (key, $0) }
    }

    private func missed() {
        misses += 1
        if misses == Self.maxMisses {
            record.lose()
            show(Display(artist: "Disque non reconnu"), cover: nil)
        }
        if !hasFailed, misses >= Self.maxMisses { message = "Rien de reconnu" }
        schedule(after: Self.missDelays[min(misses, Self.missDelays.count) - 1])
    }

    /// Avec « Erreur si non reconnu », le raccourci échoue aussi pendant un silence : une seule ligne par série.
    private func failed(_ problem: String) {
        message = "Échec : \(problem)"
        if !hasFailed { log("Platine vinyle : \(problem)") }
        hasFailed = true
    }

    private func report(from old: VinylRecord, to new: VinylRecord) {
        guard let song = new.song else { return }
        message = [song.artist, song.title, new.album?.name].compactMap { $0 }.joined(separator: " · ")
        if let found = new.album, found.id != old.album?.id || new.isConfirmed != old.isConfirmed {
            log("Platine vinyle : album \(new.isConfirmed ? "confirmé" : "probable"), \(found.name)")
        }
    }

    // MARK: Raccourci

    private static func runShortcut() async -> Result<String, PlugError> {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: readShortcut()) }
        }
    }

    /// Bloquant, de 15 à 25 s : plus long quand rien n'est reconnu.
    private static func readShortcut() -> Result<String, PlugError> {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("paddock-vinyle-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", shortcut, "-o", file.path, "--output-type", "public.plain-text"]
        process.standardInput = FileHandle.nullDevice // sinon le raccourci attend une entrée
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        guard (try? process.run()) != nil else { return .failure(PlugError("Raccourcis est introuvable")) }
        if done.wait(timeout: .now() + 45) == .timedOut {
            process.terminate()
            return .failure(PlugError("« \(shortcut) » ne répond pas"))
        }
        guard process.terminationStatus == 0 else {
            return .failure(PlugError("« \(shortcut) » a échoué ou n'a rien reconnu"))
        }
        // Sans résultat, aucun fichier n'est créé.
        return .success((try? String(contentsOf: file, encoding: .utf8)) ?? "")
    }
}
