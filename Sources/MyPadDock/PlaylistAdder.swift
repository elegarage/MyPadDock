import Combine
import Foundation

/// Ajoute le morceau affiché sur le pad à une playlist de Music, sur ce Mac.
///
/// Music n'ajoute que le morceau sélectionné dans son lecteur. En mode Vinyle, un raccourci cherche donc le titre reconnu
/// dans le catalogue et le glisse après le morceau en pause. Une fois ajouté, le morceau de départ est glissé à son tour :
/// Music y revient en avançant, et le titre ne reste pas dans la file d'attente, comme s'il avait été lu.
/// Ce n'est pas possible si d'autres titres attendaient déjà, ou si le morceau de départ n'est pas au catalogue :
/// Music revient alors en arrière, et le titre resté dans la file est sauté quand son tour arrive.
final class PlaylistAdder: ObservableObject {
    /// Glisse un titre dans la file d'attente, après le morceau en pause.
    static let nextShortcut = "vinyl NEXT"
    /// Lance un titre quand Music n'a aucun morceau en pause.
    static let playShortcut = "vinyl PLAY"

    struct Playlist: Identifiable, Equatable {
        /// Identifiant de Music, conservé quand la playlist est renommée.
        let id: String
        let name: String
    }

    /// État du bouton, envoyé tel quel à la page du pad.
    enum State: String {
        case ready, busy, done, failed
    }

    /// Playlists modifiables, pour les réglages.
    @Published private(set) var playlists: [Playlist] = []

    private let lock = NSLock()
    /// Morceau dont l'ajout ou le retrait est en cours ou a échoué, avec sa playlist.
    private var last: (song: VinylSong, playlist: String, state: State)?
    /// Contenu d'une playlist, relu à chaque nouveau morceau affiché.
    private var members: (playlist: String, tracks: [Track])?
    /// Dernier morceau affiché pour lequel la playlist a été relue.
    private var checked: (song: VinylSong, playlist: String)?
    private let queue = DispatchQueue(label: "paddock.playlist", qos: .userInitiated)
    private var log: (String) -> Void = { _ in }
    /// Titres laissés dans la file d'attente, et morceau qui les précède. Sur le thread principal.
    private var leftovers: [VinylSong] = []
    private var anchor: VinylSong?
    /// Autres morceaux attendus avant d'oublier `leftovers`.
    private var patience = 0
    private var trackWatcher: AnyCancellable?

    private struct Track {
        let id: String
        let song: VinylSong
    }

    /// Morceau sélectionné dans Music, avec son album.
    private struct Current: Equatable {
        let song: VinylSong
        let album: String
    }

    /// `log` est appelé sur le thread principal.
    func start(log: @escaping (String) -> Void) {
        self.log = log
        trackWatcher = DistributedNotificationCenter.default().publisher(for: .init("com.apple.Music.playerInfo"))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let name = $0.userInfo?["Name"] as? String else { return }
                self?.trackChanged(to: VinylSong(artist: $0.userInfo?["Artist"] as? String ?? "", title: name))
            }
    }

    /// Passe un titre laissé par un ajout, ou les oublie tous si Music est passé à autre chose.
    private func trackChanged(to song: VinylSong) {
        guard !leftovers.isEmpty, song != anchor else { return }
        let isLeftover = leftovers.contains(song)
        queue.async { [self] in
            // Une annonce peut dater d'un ajout qui vient de finir : seul le morceau actuel compte.
            guard Self.current()?.song == song else { return }
            if isLeftover { guard case .success = Self.music(Self.nextScript) else { return } }
            DispatchQueue.main.async {
                if let index = self.leftovers.firstIndex(of: song) {
                    self.leftovers.remove(at: index)
                    self.log("Playlist : \(song.title) sauté dans la file d'attente, il y restait après son ajout")
                } else {
                    self.patience -= 1
                    if self.patience < 0 { self.leftovers = [] }
                }
            }
        }
    }

    /// État du bouton pour ce morceau, ou `nil` si aucune playlist n'est choisie pour ce mode.
    func state(of song: VinylSong, isVinyl: Bool) -> State? {
        guard let playlist = Prefs.playlist(isVinyl: isVinyl) else { return nil }
        let (state, isNew) = lock.withLock { () -> (State, Bool) in
            let isNew = checked?.song != song || checked?.playlist != playlist
            checked = (song, playlist)
            if let last, last.song == song, last.playlist == playlist { return (last.state, isNew) }
            if last?.state == .failed { last = nil }
            let isMember = members?.playlist == playlist && members?.tracks.contains { song.isSame(as: $0.song) } == true
            return (isMember ? .done : .ready, isNew)
        }
        if isNew { queue.async { _ = self.readMembers(of: playlist) } }
        return state
    }

    /// Ajoute le morceau. Sans effet pendant un autre ajout, ou s'il est déjà dans la playlist.
    func add(_ song: VinylSong, album: String? = nil, isVinyl: Bool) {
        change(song, isVinyl: isVinyl) { [self] playlist in
            if case .success(let tracks) = readMembers(of: playlist), tracks.contains(where: { song.isSame(as: $0.song) }) {
                return .success("déjà présent")
            }
            return isVinyl ? addFromLibrary(song, to: playlist) ?? addFromCatalog(song, album: album, to: playlist)
                : addCurrent(song, to: playlist)
        }
    }

    /// Retire le morceau de la playlist, sans toucher à la bibliothèque.
    func remove(_ song: VinylSong, isVinyl: Bool) {
        change(song, isVinyl: isVinyl) { [self] playlist in
            readMembers(of: playlist).flatMap { tracks in
                guard let track = Self.best(song, in: tracks) else { return .success("déjà absent") }
                return Self.music(Self.removeScript, playlist, track.id)
            }
        }
    }

    private func change(_ song: VinylSong, isVinyl: Bool, _ work: @escaping (String) -> Result<String, PlugError>) {
        guard let playlist = Prefs.playlist(isVinyl: isVinyl) else { return }
        let isFree = lock.withLock { () -> Bool in
            if last?.state == .busy { return false }
            last = (song, playlist, .busy)
            return true
        }
        guard isFree else { return }
        queue.async { [self] in
            let result = work(playlist)
            _ = readMembers(of: playlist)
            let line: String
            switch result {
            case .success(let answer):
                lock.withLock { last = nil }
                line = "\(answer), \(song.artist) - \(song.title)"
            case .failure(let error):
                lock.withLock { last = (song, playlist, .failed) }
                line = "échec, \(song.artist) - \(song.title) : \(error.message)"
            }
            DispatchQueue.main.async { self.log("Playlist : \(line)") }
        }
    }

    /// Relit la liste des playlists de Music.
    func refresh() {
        queue.async { [self] in
            guard case .success(let text) = Self.music(Self.listScript) else { return }
            let found = text.components(separatedBy: "\n").compactMap { line -> Playlist? in
                let parts = line.components(separatedBy: "\t")
                return parts.count == 2 ? Playlist(id: parts[0], name: parts[1]) : nil
            }
            DispatchQueue.main.async { self.playlists = found }
        }
    }

    // MARK: Ajout, hors du thread principal

    private func readMembers(of playlist: String) -> Result<[Track], PlugError> {
        let result = Self.tracks(Self.membersScript, playlist)
        if case .success(let tracks) = result { lock.withLock { members = (playlist, tracks) } }
        return result
    }

    private static func tracks(_ script: String, _ arguments: String...) -> Result<[Track], PlugError> {
        run("/usr/bin/osascript", ["-e", script] + arguments, timeout: 30).flatMap { text in
            // Identifiants, titres, puis artistes.
            let columns = text.components(separatedBy: "\u{1E}").map { $0.components(separatedBy: "\u{1F}") }
            guard columns.count == 3, columns[0].count == columns[1].count, columns[0].count == columns[2].count else {
                return .failure(PlugError("liste des morceaux illisible"))
            }
            return .success(columns[0].indices.filter { !columns[0][$0].isEmpty }.map {
                Track(id: columns[0][$0], song: VinylSong(artist: columns[2][$0], title: columns[1][$0]))
            })
        }
    }

    /// Le même titre à l'identique, sinon une autre version.
    private static func best(_ song: VinylSong, in tracks: [Track]) -> Track? {
        let found = tracks.filter { song.isSame(as: $0.song) }
        return found.first { $0.song.title == song.title } ?? found.first
    }

    /// Ajoute le morceau sans rien lire s'il est déjà dans la bibliothèque. Renvoie `nil` s'il n'y est pas.
    private func addFromLibrary(_ song: VinylSong, to playlist: String) -> Result<String, PlugError>? {
        switch Self.tracks(Self.libraryScript) {
        case .success(let tracks): return Self.best(song, in: tracks).map { Self.music(Self.copyScript, playlist, $0.id) }
        case .failure(let error): return .failure(error)
        }
    }

    /// Sélectionne le titre dans Music sans le son, l'ajoute, puis remet Music comme avant.
    private func addFromCatalog(_ song: VinylSong, album: String?, to playlist: String) -> Result<String, PlugError> {
        // Le raccourci prend le premier résultat : autant vérifier lequel avant de toucher à la file.
        let terms = [album.map { "\(song.artist) \(song.title) \($0)" }, "\(song.artist) \(song.title)"].compactMap { $0 }
        guard let term = terms.first(where: { Self.firstResult($0).map { song.isSame(as: $0.song) } == true }) else {
            return .failure(PlugError("introuvable dans le catalogue"))
        }
        let before: [String]
        switch Self.music(Self.muteScript) {
        case .success(let text): before = text.components(separatedBy: "\n")
        case .failure(let error): return .failure(error)
        }
        defer { _ = Self.music(Self.restoreScript, before[0]) }
        // Volume, puis position, artiste, titre et album du morceau en pause s'il y en a un.
        guard before.count == 5 else {
            if let error = Self.runShortcut(Self.playShortcut, with: term) { return .failure(error) }
            for _ in 1...10 where Self.current().map({ song.isSame(as: $0.song) }) != true { Thread.sleep(forTimeInterval: 1) }
            return addCurrent(song, to: playlist)
        }
        let paused = Current(song: VinylSong(artist: before[2], title: before[3]), album: before[4])

        if let error = Self.runShortcut(Self.nextShortcut, with: term) { return .failure(error) }
        // Le titre se place derrière ceux qui attendaient déjà.
        var steps = 0, found: Current?
        while steps < Self.maxSteps, found == nil {
            steps += 1
            found = Self.goNext().flatMap { song.isSame(as: $0.song) ? $0 : nil }
        }
        guard let found else {
            _ = goBack(to: paused, at: before[1])
            return .failure(PlugError("titre introuvable dans la file d'attente"))
        }
        var result = addCurrent(song, to: playlist)
        if case .failure = result {
            // Un titre jamais lu peut être refusé : il est lu un instant, toujours sans le son.
            _ = Self.music(Self.playScript)
            result = addCurrent(song, to: playlist)
        }
        if steps == 1, returnForward(to: paused, at: before[1]) { return result }
        if goBack(to: paused, at: before[1]) {
            DispatchQueue.main.async {
                if self.anchor != paused.song { self.leftovers = [] }
                self.anchor = paused.song
                self.leftovers.append(found.song)
                self.patience = steps
            }
        }
        return result
    }

    /// Titres passés au plus dans la file d'attente pour trouver celui qui vient d'y être glissé.
    private static let maxSteps = 10

    /// Revient au morceau de départ en le glissant après le titre ajouté. Renvoie faux si le catalogue n'a pas la même version.
    private func returnForward(to paused: Current, at position: String) -> Bool {
        let song = paused.song
        let terms = ["\(song.artist) \(song.title) \(paused.album)", "\(song.artist) \(song.title)"]
        guard let term = terms.first(where: { Self.firstResult($0) == paused }),
              Self.runShortcut(Self.nextShortcut, with: term) == nil, Self.goNext() == paused else { return false }
        return goBack(to: paused, at: position)
    }

    /// Revient au morceau de départ par les titres précédents, puis à sa position.
    private func goBack(to paused: Current, at position: String) -> Bool {
        if case .success = Self.music(Self.backScript, paused.song.title, paused.song.artist, paused.album, position) { return true }
        DispatchQueue.main.async { self.log("Playlist : Music n'est pas revenu à \(paused.song.title)") }
        return false
    }

    private static func goNext() -> Current? {
        Thread.sleep(forTimeInterval: 1) // le temps que la file ou le morceau change
        _ = music(nextScript)
        Thread.sleep(forTimeInterval: 0.7)
        return current()
    }

    /// Premier titre du catalogue pour cette recherche, le même que celui du raccourci.
    private static func firstResult(_ term: String) -> Current? {
        let done = DispatchSemaphore(value: 0)
        var answer: (song: VinylSong, album: String)?
        Task {
            answer = try? await VinylCatalog.first(term)
            done.signal()
        }
        done.wait()
        return answer.map { Current(song: $0.song, album: $0.album) }
    }

    private static func runShortcut(_ name: String, with text: String) -> PlugError? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("paddock-playlist-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        guard (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil else { return PlugError("écriture impossible") }
        if case .failure(let error) = run("/usr/bin/shortcuts", ["run", name, "-i", file.path], timeout: 30) {
            return PlugError("« \(name) » : \(error.message)")
        }
        return nil
    }

    /// Ajoute le morceau sélectionné, après avoir vérifié que c'est bien celui-ci.
    private func addCurrent(_ song: VinylSong, to playlist: String) -> Result<String, PlugError> {
        guard let current = Self.current()?.song, song.isSame(as: current) else {
            return .failure(PlugError("Music est sur un autre morceau"))
        }
        return Self.music(Self.addScript, playlist, current.title, current.artist)
    }

    /// Morceau sélectionné dans Music, en lecture ou en pause.
    private static func current() -> Current? {
        guard case .success(let text) = music(currentScript) else { return nil }
        let parts = text.components(separatedBy: "\n")
        return parts.count == 3 ? Current(song: VinylSong(artist: parts[0], title: parts[1]), album: parts[2]) : nil
    }

    // MARK: Scripts

    private static let listScript = """
    tell application "Music"
      set answer to ""
      repeat with p in (get user playlists whose smart is false)
        set answer to answer & (persistent ID of p) & tab & (name of p) & linefeed
      end repeat
      return answer
    end tell
    """

    private static let membersScript = """
    on run {listID}
      tell application "Music"
        set found to (every user playlist whose persistent ID is listID)
        if found is {} then error "playlist introuvable"
        set target to item 1 of found
        set columns to {persistent ID of every track of target, name of every track of target, artist of every track of target}
      end tell
      set text item delimiters to character id 31
      set rows to {}
      repeat with column in columns
        set end of rows to (contents of column) as text
      end repeat
      set text item delimiters to character id 30
      return rows as text
    end run
    """

    private static let libraryScript = """
    on run
      tell application "Music"
        set columns to {persistent ID of every track of library playlist 1, name of every track of library playlist 1, artist of every track of library playlist 1}
      end tell
      set text item delimiters to character id 31
      set rows to {}
      repeat with column in columns
        set end of rows to (contents of column) as text
      end repeat
      set text item delimiters to character id 30
      return rows as text
    end run
    """

    private static let removeScript = """
    on run {listID, trackID}
      tell application "Music"
        set target to first user playlist whose persistent ID is listID
        delete (first track of target whose persistent ID is trackID)
        repeat 5 times
          if (count of (every track of target whose persistent ID is trackID)) is 0 then return "retiré"
          delay 1
        end repeat
        error "toujours dans la playlist"
      end tell
    end run
    """

    private static let copyScript = """
    on run {listID, trackID}
      tell application "Music"
        set target to first user playlist whose persistent ID is listID
        set total to count of tracks of target
        duplicate (first track of library playlist 1 whose persistent ID is trackID) to target
        repeat 5 times
          if (count of tracks of target) > total then return "ajouté depuis la bibliothèque"
          delay 1
        end repeat
        error "absent de la playlist après l'ajout"
      end tell
    end run
    """

    private static let currentScript = """
    tell application "Music" to return (artist of current track) & linefeed & (name of current track) & linefeed & (album of current track)
    """

    private static let muteScript = """
    tell application "Music"
      if player state is playing then error "Music est déjà en lecture"
      set answer to (sound volume as text)
      if player state is paused then
        set answer to answer & linefeed & player position & linefeed & (artist of current track) & linefeed & (name of current track) & linefeed & (album of current track)
      end if
      set sound volume to 0
      return answer
    end tell
    """

    private static let nextScript = """
    tell application "Music" to next track
    """

    private static let playScript = """
    tell application "Music"
      play
      delay 2
      pause
    end tell
    """

    private static let backScript = """
    on run {songName, songArtist, songAlbum, songPosition}
      tell application "Music"
        pause
        repeat 12 times
          if name of current track is songName and artist of current track is songArtist and album of current track is songAlbum then
            set player position to (songPosition as real)
            return "revenu"
          end if
          previous track
          delay 0.7
        end repeat
        error "morceau introuvable"
      end tell
    end run
    """

    private static let restoreScript = """
    on run argv
      tell application "Music"
        pause
        delay 0.5
        set sound volume to ((item 1 of argv) as integer)
      end tell
    end run
    """

    /// Un titre en streaming doit d'abord entrer dans la bibliothèque, où il apparaît après quelques secondes.
    private static let addScript = """
    on run {listID, songName, songArtist}
      tell application "Music"
        set found to (every user playlist whose persistent ID is listID)
        if found is {} then error "playlist introuvable"
        set target to item 1 of found
        if (count of (every track of target whose name is songName and artist is songArtist)) > 0 then return "déjà présent"
        if name of current track is not songName then error "Music est passé au morceau suivant"
        set songAlbum to album of current track
        try
          duplicate current track to target
        on error
          duplicate current track to (first source whose kind is library)
          set matches to {}
          repeat 10 times
            set matches to (every track of library playlist 1 whose name is songName and artist is songArtist and album is songAlbum)
            if matches is not {} then exit repeat
            delay 1
          end repeat
          if matches is {} then error "absent de la bibliothèque après l'ajout"
          duplicate (item 1 of matches) to target
        end try
        repeat 5 times
          if (count of (every track of target whose name is songName and artist is songArtist)) > 0 then return "ajouté"
          delay 1
        end repeat
        error "absent de la playlist après l'ajout"
      end tell
    end run
    """

    private static func music(_ script: String, _ arguments: String...) -> Result<String, PlugError> {
        run("/usr/bin/osascript", ["-e", script] + arguments, timeout: 30)
    }

    /// Bloquant. Renvoie la sortie, ou la dernière ligne d'erreur.
    private static func run(_ path: String, _ arguments: [String], timeout: Double) -> Result<String, PlugError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let output = Pipe(), errors = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        guard (try? process.run()) != nil else { return .failure(PlugError("lancement impossible")) }
        // Lue pendant l'exécution : une longue réponse remplirait le tampon et bloquerait le script.
        var answer = Data()
        let isRead = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            answer = output.fileHandleForReading.readDataToEndOfFile()
            isRead.signal()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            return .failure(PlugError("pas de réponse"))
        }
        func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines) }
        guard process.terminationStatus == 0 else {
            return .failure(PlugError(text(errors.fileHandleForReading.readDataToEndOfFile()).components(separatedBy: "\n").last ?? ""))
        }
        guard isRead.wait(timeout: .now() + 2) == .success else { return .failure(PlugError("réponse incomplète")) }
        return .success(text(answer))
    }
}
