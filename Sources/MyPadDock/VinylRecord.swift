import Foundation

/// Morceau reconnu par Shazam.
struct VinylSong: Equatable {
    let artist: String
    let title: String

    init(artist: String, title: String) {
        self.artist = artist
        self.title = title
    }

    /// Lit « artiste - titre », ou renvoie `nil` si rien n'a été reconnu.
    init?(text: String) {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let separator = line.range(of: " - ") else { return nil }
        self.init(artist: String(line[..<separator.lowerBound]), title: String(line[separator.upperBound...]))
        guard !artist.isEmpty, !title.isEmpty else { return nil }
    }

    func isSame(as other: VinylSong) -> Bool { hasTitle(other.title) && hasArtist(other.artist) }

    func hasTitle(_ other: String) -> Bool { Self.simplify(title) == Self.simplify(other) }

    /// Un artiste peut être crédité seul ou avec d'autres, selon la source.
    func hasArtist(_ other: String) -> Bool {
        let mine = Self.letters(artist), theirs = Self.letters(other)
        return mine.contains(theirs) || theirs.contains(mine)
    }

    /// Ignore les accents, la ponctuation et les mentions du type « (Remastered 2011) » ou « - Live ».
    private static func simplify(_ text: String) -> String {
        let short = text.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]| - .*$"#, with: "", options: .regularExpression)
        let result = letters(short)
        return result.isEmpty ? letters(text) : result
    }

    private static func letters(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        let kept = String(folded.unicodeScalars.filter(CharacterSet.alphanumerics.contains))
        return kept.isEmpty ? folded : kept
    }
}

/// Album du catalogue d'Apple.
struct VinylAlbum: Equatable {
    let id: Int
    let name: String
    let trackCount: Int
    let artwork: URL?
    /// Vrai si l'album réunit plusieurs artistes.
    let isVarious: Bool

    /// Plus c'est bas, plus l'album a de chances d'être le disque : album, puis compilation ou concert, puis single.
    var rank: Int {
        if trackCount < 5 { return 2 }
        let pattern = #"\b(best of|greatest|hits|anthology|collection|compilation|essential|essentials|int[ée]grale|live)\b"#
        let isSelection = name.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        return isVarious || isSelection ? 1 : 0
    }
}

/// Place d'un morceau sur un album.
struct VinylTrack: Equatable {
    let album: VinylAlbum
    let title: String
    let disc: Int
    let number: Int
    let duration: TimeInterval?
}

/// Déduit l'album qui tourne à partir des morceaux entendus, et prévoit quand écouter de nouveau.
///
/// Un seul morceau donne un album probable. Un deuxième le confirme ou le corrige : on garde l'album où les deux se suivent.
/// Une fois confirmé, l'album ne change qu'après deux écoutes de suite qui n'en font pas partie.
struct VinylRecord {
    /// Écart entre deux écoutes quand la fin du morceau est inconnue.
    static let usualDelay = 75.0

    private(set) var song: VinylSong?
    private(set) var album: VinylAlbum?
    private(set) var isConfirmed = false
    /// Morceaux de l'album, à fournir après chaque changement d'album.
    var tracks: [VinylTrack] = []

    private var lastMatches: [VinylTrack] = []
    private var hasStranger = false
    private(set) var duration: TimeInterval?
    /// Le morceau a commencé entre ces deux instants. Inconnu pour le premier.
    private var start: ClosedRange<Date>?
    private var lastHeard = Date.distantPast

    /// Faux si le morceau se trouve sur l'album déjà confirmé : inutile alors d'interroger le catalogue.
    func needsSearch(_ heard: VinylSong) -> Bool {
        if let song, song.isSame(as: heard) { return album == nil }
        return !(isConfirmed && track(heard) != nil)
    }

    /// `matches` : places du morceau dans le catalogue. `time` : début et fin de l'écoute.
    mutating func hear(_ heard: VinylSong, matches: [VinylTrack], during time: ClosedRange<Date>) {
        if let song, song.isSame(as: heard) {
            if album == nil { guess(matches) }
            hasStranger = false
            lastHeard = time.lowerBound
            return
        }
        if isConfirmed {
            if let track = track(heard) {
                move(to: heard, duration: track.duration, during: time)
            } else if song != nil, !hasStranger {
                hasStranger = true // une seule erreur de Shazam ne doit pas changer le disque
            } else {
                restart(heard, matches, during: time)
            }
            return
        }
        if let pair = Self.bestPair(lastMatches, matches, current: album) {
            album = pair.album
            isConfirmed = true
            lastMatches = matches
            move(to: heard, duration: pair.duration, during: time)
        } else if let track = track(heard) {
            isConfirmed = true
            move(to: heard, duration: track.duration, during: time)
        } else {
            restart(heard, matches, during: time)
        }
    }

    /// Plus rien n'est reconnu. L'album reste en mémoire : ce peut être un changement de face.
    mutating func lose() {
        song = nil
        start = nil
        duration = nil
        hasStranger = false
    }

    /// Le prochain morceau étranger à l'album changera le disque, sans attendre une deuxième écoute.
    mutating func expectChange() { hasStranger = true }

    /// Secondes à attendre avant la prochaine écoute.
    func delay(at now: Date) -> TimeInterval {
        if hasStranger { return 20 }
        guard song != nil, let duration, let start,
              start.upperBound.timeIntervalSince(start.lowerBound) <= 60,
              now < start.upperBound.addingTimeInterval(duration + 60) else { return Self.usualDelay }
        let wait = start.lowerBound.addingTimeInterval(duration).timeIntervalSince(now)
        // Plafonné, pour remarquer un disque changé en cours de morceau.
        return wait > 0 ? min(max(wait + 3, 20), 180) : 25
    }

    private func track(_ song: VinylSong) -> VinylTrack? { tracks.first { song.hasTitle($0.title) } }

    private mutating func restart(_ heard: VinylSong, _ matches: [VinylTrack], during time: ClosedRange<Date>) {
        album = nil
        isConfirmed = false
        guess(matches)
        move(to: heard, duration: duration, during: time)
    }

    /// Album probable d'après un seul morceau. À égalité, l'ordre du catalogue est conservé.
    private mutating func guess(_ matches: [VinylTrack]) {
        let best = matches.enumerated().min { ($0.element.album.rank, $0.offset) < ($1.element.album.rank, $1.offset) }?.element
        lastMatches = matches
        album = best?.album
        duration = best?.duration
    }

    private mutating func move(to heard: VinylSong, duration: TimeInterval?, during time: ClosedRange<Date>) {
        start = song == nil ? nil : min(lastHeard, time.upperBound)...time.upperBound
        song = heard
        self.duration = duration
        hasStranger = false
        lastHeard = time.lowerBound
    }

    /// Place du second morceau sur l'album commun le plus plausible : d'abord celui où les deux se suivent de près,
    /// puis un vrai album, puis l'édition la plus courte, souvent celle d'origine, et à égalité celle déjà affichée.
    private static func bestPair(_ first: [VinylTrack], _ second: [VinylTrack], current guess: VinylAlbum?) -> VinylTrack? {
        var best: (track: VinylTrack, score: (Int, Int, Int, Int))?
        for track in second {
            for previous in first where previous.album.id == track.album.id {
                let gap = track.number - previous.number
                let isNear = track.disc == previous.disc && (1...2).contains(gap)
                let score = (isNear ? 0 : 1, track.album.rank, track.album.trackCount, track.album.id == guess?.id ? 0 : 1)
                if let current = best, current.score <= score { continue }
                best = (track, score)
            }
        }
        return best?.track
    }
}
