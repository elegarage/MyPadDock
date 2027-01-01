import Foundation

/// Cherche les albums et les pochettes dans le catalogue public d'Apple. Seuls l'artiste et le titre sont envoyés.
enum VinylCatalog {
    private struct Answer: Decodable { let results: [Item] }

    private struct Item: Decodable {
        let collectionId: Int?
        let collectionName: String?
        let collectionArtistName: String?
        let artistName: String?
        let trackName: String?
        let trackCount: Int?
        let trackNumber: Int?
        let discNumber: Int?
        let trackTimeMillis: Double?
        let artworkUrl100: String?

        var track: VinylTrack? {
            guard let collectionId, let collectionName, let trackName, let trackNumber else { return nil }
            let album = VinylAlbum(
                id: collectionId, name: collectionName, trackCount: trackCount ?? 0,
                artwork: artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "800x800")) },
                isVarious: collectionArtistName.map { $0 != artistName } ?? false)
            return VinylTrack(album: album, title: trackName, disc: discNumber ?? 1, number: trackNumber,
                              duration: trackTimeMillis.map { $0 / 1000 })
        }
    }

    /// Albums sur lesquels figure le morceau.
    static func search(_ song: VinylSong) async throws -> [VinylTrack] {
        let items = try await items("search", ["term": "\(song.artist) \(song.title)", "entity": "song", "limit": "100"])
        return items.filter { song.hasArtist($0.artistName ?? "") && song.hasTitle($0.trackName ?? "") }.compactMap(\.track)
    }

    /// Premier titre trouvé, avec son album : c'est aussi celui que choisit Raccourcis pour la même recherche.
    static func first(_ term: String) async throws -> (song: VinylSong, album: String)? {
        guard let item = try await items("search", ["term": term, "entity": "song", "media": "music", "limit": "1"]).first,
              let artist = item.artistName, let title = item.trackName else { return nil }
        return (VinylSong(artist: artist, title: title), item.collectionName ?? "")
    }

    static func tracks(of album: VinylAlbum) async throws -> [VinylTrack] {
        try await items("lookup", ["id": String(album.id), "entity": "song", "limit": "200"]).compactMap(\.track)
    }

    static func cover(of album: VinylAlbum) async throws -> Data? {
        guard let url = album.artwork else { return nil }
        return try await load(url)
    }

    private static func items(_ path: String, _ query: [String: String]) async throws -> [Item] {
        var url = URLComponents(string: "https://itunes.apple.com/\(path)")!
        let country = Locale.current.region?.identifier ?? "FR"
        url.queryItems = query.merging(["country": country]) { $1 }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents laisse « + » tel quel, que le serveur lirait comme une espace.
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return try JSONDecoder().decode(Answer.self, from: try await load(url.url!)).results
    }

    private static func load(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
