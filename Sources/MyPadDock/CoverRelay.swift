import Foundation
import Network

/// Sert dustyPad sur un second port, en ajoutant le style « pochette seule » à sa page
/// et en faisant avancer chaque seconde le temps du bloc « Piste ».
///
/// Il écarte aussi les pochettes périmées, complète les batteries du bloc « Système » et affiche le disque
/// en mode Vinyle ; tout le reste passe tel quel. dustyPad n'est pas modifié et reste joignable sur son port habituel.
final class CoverRelay: ObservableObject {
    static let port: NWEndpoint.Port = 7342
    static let address = "http://dustypad.local:\(port)"

    /// Vrai quand l'iPad peut se connecter.
    @Published private(set) var isReady = false
    /// Raison pour laquelle le relais ne démarre pas.
    @Published private(set) var problem: String?

    private static let maxHeadSize = 64 * 1024
    private static let iconPath = "/pad/icon-mypaddock.png"
    private static let headEnd = Data("\r\n\r\n".utf8)

    /// Bloc « À l'écoute » d'au moins 2×2 : la pochette seule, ou une icône discrète s'il n'y en a pas.
    /// Sur une ligne (2×1 et plus) : le titre et l'artiste, sous « Lecture en cours » ou « En pause ».
    /// Bloc « Système » : les appareils ont le même espacement et la même largeur de barre que les autres lignes.
    /// La colonne des pourcentages suit la police du thème : juste la place de « 100% ».
    /// Le point de charge se place dans la marge, et le haut du bloc reste libre pour le titre.
    private static let style = """
    <style>
    .t-nowplaying.shape-big { padding: 0 !important; background: none !important; border: 0 !important; \
    box-shadow: none !important; overflow: hidden; }
    .t-nowplaying.shape-big:before, .t-nowplaying.shape-big:after, .t-nowplaying.shape-big .tag, \
    .t-nowplaying.shape-big .np-text, .t-nowplaying.shape-big .np-eq { display: none !important; }
    .t-nowplaying.shape-big .np-art { position: absolute; left: 0; top: 0; width: 100%; height: 100%; \
    margin: 0; border: 0; border-radius: 0; }
    .t-nowplaying.shape-big .np-icon { position: absolute; left: 50%; top: 50%; width: 64px; height: 64px; \
    margin: -32px 0 0 -32px; opacity: .4; }
    .t-nowplaying.shape-wide .np-art, .t-nowplaying.shape-wide .np-icon, \
    .t-nowplaying.shape-wide .np-app, .t-nowplaying.shape-wide .np-eq { display: none !important; }
    .t-nowplaying.shape-wide .tag { font-size: 0; }
    .t-nowplaying.shape-wide .tag:before, .t-nowplaying.shape-wide .tag:after { font-size: 11px; letter-spacing: .2em; }
    .t-nowplaying.shape-wide .tag:after { content: "En pause"; }
    .t-nowplaying.shape-wide.playing .tag:after { content: "Lecture en cours"; }
    .t-system.shape-big { padding-top: 30px; }
    .t-system .sys-row { margin: 0; padding: 4px 0; }
    .t-system .sys-row .bl-name, .t-system .sys-row .acc-name { width: 40%; max-width: 110px; }
    .t-system .sys-row .rain { margin-right: 4px; }
    .t-system .sys-row .bl-val:not(.net-val) { position: relative; width: calc(4.7ch + .4em); \
    white-space: nowrap; }
    .t-system .sys-row .bl-val.charging:after { position: absolute; left: 100%; top: 50%; margin: -3px 0 0 3px; }
    \(VinylScript.style)
    \(TitleScript.style)
    \(PlaylistScript.style)
    </style>
    """

    let batteries = Batteries()
    let vinyl = VinylListener()
    private let queue = DispatchQueue(label: "paddock.relay", qos: .userInitiated)
    private var listener: NWListener?
    private var log: (String) -> Void = { _ in }
    private var lastProblem: String?
    private var musicIsUnreachable = false
    private let musicLock = NSLock()
    /// Dernier morceau de Music montré au pad : c'est lui que le bouton + ajoute.
    private var musicSong: VinylSong?
    /// Appareils dont la page a déjà été rechargée : une seule fois chacun, pour ne jamais boucler.
    private var reloaded: Set<String> = []

    /// `log` est appelé sur le thread principal.
    func start(log: @escaping (String) -> Void) {
        self.log = log
        update()
    }

    /// Ouvre ou ferme le relais selon le réglage.
    func update() {
        queue.async { [self] in
            if Prefs.showsCover {
                if listener == nil {
                    listen()
                    // Fait apparaître la demande d'accès à Music dès l'activation, pas au premier morceau.
                    checkArtwork(timeout: 60) { _ in }
                }
            } else {
                listener?.cancel()
                listener = nil
                report(ready: false, problem: nil)
            }
        }
    }

    // MARK: Écoute

    private func listen() {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true // libère les connexions d'un iPad qui s'est endormi
        tcp.keepaliveIdle = 60
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.allowLocalEndpointReuse = true
        // dustyPad n'écoute qu'en IPv4.
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4

        guard let new = try? NWListener(using: parameters, on: Self.port) else {
            retry(after: "port \(Self.port) indisponible")
            return
        }
        listener = new
        new.newConnectionHandler = { [weak self] client in self?.accept(client) }
        new.stateUpdateHandler = { [weak self, weak new] state in
            guard let self, let new, self.listener === new else { return }
            switch state {
            case .ready:
                self.report(ready: true, problem: nil)
            case .failed(let error), .waiting(let error):
                new.cancel()
                self.listener = nil
                self.retry(after: error == .posix(.EADDRINUSE)
                    ? "port \(Self.port) déjà utilisé" : error.localizedDescription)
            default:
                break
            }
        }
        new.start(queue: queue)
    }

    private func retry(after problem: String) {
        report(ready: false, problem: problem)
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in self?.update() }
    }

    private func report(ready: Bool, problem: String?) {
        let isNew = problem != lastProblem
        lastProblem = problem
        DispatchQueue.main.async {
            self.isReady = ready
            self.problem = problem
            if isNew, let problem { self.log("Affichage custom : \(problem)") }
        }
    }

    // MARK: Connexions

    private func accept(_ client: NWConnection) {
        client.start(queue: queue)
        readHead(from: client, received: Data())
    }

    private func readHead(from client: NWConnection, received: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: Self.maxHeadSize) { [weak self] data, _, isDone, error in
            guard let self else { client.cancel(); return }
            let all = received + (data ?? Data())
            if let end = all.range(of: Self.headEnd) {
                self.handle(client, head: all[..<end.lowerBound], rest: all[end.upperBound...])
            } else if isDone || error != nil || all.count > Self.maxHeadSize {
                client.cancel()
            } else {
                self.readHead(from: client, received: all)
            }
        }
    }

    private func handle(_ client: NWConnection, head: Data, rest: Data) {
        // ISO Latin 1 conserve chaque octet à l'identique.
        guard let text = String(data: head, encoding: .isoLatin1), let port = try? DustyPad.load().port else {
            respond(to: client, status: "502 Bad Gateway", body: Data("dustyPad est introuvable.".utf8))
            return
        }
        var lines = text.components(separatedBy: "\r\n")
        let request = lines.removeFirst().split(separator: " ").map(String.init)
        guard request.count == 3 else { client.cancel(); return }

        if request[0] == "GET", ["/pad/", "/pad/index.html"].contains(request[1].components(separatedBy: "?")[0]) {
            sendPage(to: client, target: request[1], port: port)
            return
        }
        if request[0] == "GET", request[1].components(separatedBy: "?")[0] == "/pad/pad.js" {
            send(to: client, target: request[1], port: port, type: "application/javascript; charset=utf-8") {
                let script = SeekScript.apply(to: $0) ?? $0
                let vinyl = VinylScript.apply(to: script) ?? script
                let title = TitleScript.apply(to: vinyl) ?? vinyl
                let playlist = PlaylistScript.apply(to: title) ?? title
                return PageVersion.apply(to: playlist) ?? playlist
            }
            return
        }

        if request[0] == "GET", request[1].components(separatedBy: "?")[0] == Self.iconPath {
            respond(to: client, status: "200 OK", type: "image/png", body: PadIcon.png)
            return
        }
        if request[0] == "GET", request[1].components(separatedBy: "?")[0] == "/api/pad/system" {
            sendEdited(to: client, request: request, headers: lines, rest: rest, port: port) { [batteries] in
                batteries.apply(to: $0)
            }
            return
        }
        if request[0] == "GET", request[1].components(separatedBy: "?")[0] == "/api/pad/nowplaying" {
            sendEdited(to: client, request: request, headers: lines, rest: rest, port: port) { [self] in
                vinyl.nowPlaying() ?? withPlaylist($0)
            }
            return
        }
        if request[1].components(separatedBy: "?")[0] == PageVersion.eventsPath, !PageVersion.isCurrent(request[1]),
           case .hostPort(let device, _) = client.endpoint, !reloaded.contains("\(device)"),
           let answer = PageVersion.reloadAnswer(to: lines) {
            reloaded.insert("\(device)")
            DispatchQueue.main.async { self.log("Affichage custom : page du pad rechargée après une mise à jour") }
            client.send(content: answer, completion: .contentProcessed { _ in })
            queue.asyncAfter(deadline: .now() + 15) { client.cancel() } // la page coupe d'elle-même en se rechargeant
            return
        }
        if request[0] == "POST", request[1].components(separatedBy: "?")[0] == VinylScript.syncPath {
            guard let token = Self.token(in: lines), (try? DustyPad.load().accepts(token)) == true else {
                respond(to: client, status: "401 Unauthorized", body: Data())
                return
            }
            vinyl.sync()
            respond(to: client, status: "200 OK", type: "application/json", body: Data("{}".utf8))
            return
        }
        if request[0] == "POST", [PlaylistScript.addPath, PlaylistScript.removePath].contains(request[1].components(separatedBy: "?")[0]) {
            guard let token = Self.token(in: lines), (try? DustyPad.load().accepts(token)) == true else {
                respond(to: client, status: "401 Unauthorized", body: Data())
                return
            }
            let removes = request[1].hasPrefix(PlaylistScript.removePath)
            if !vinyl.changePlaylist(removes: removes), let song = musicLock.withLock({ musicSong }) {
                if removes { vinyl.adder.remove(song, isVinyl: false) } else { vinyl.adder.add(song, isVinyl: false) }
            }
            respond(to: client, status: "200 OK", type: "application/json", body: Data("{}".utf8))
            return
        }
        if request[0] == "GET", let key = Self.artworkKey(request[1]), key.hasPrefix(VinylListener.artworkPrefix) {
            if Self.hasToken(request[1]), let image = vinyl.artwork(key: key) {
                respond(to: client, status: "200 OK", type: "image/jpeg", body: image)
            } else {
                respond(to: client, status: "404 Not Found", body: Data())
            }
            return
        }
        if request[0] == "GET", Self.isMusicArtwork(request[1]) {
            checkArtwork(timeout: 5) { [self] answer in
                if answer == .available {
                    forward(client, request: request, headers: lines, rest: rest, port: port)
                } else {
                    // La page affiche alors son icône de musique.
                    respond(to: client, status: "404 Not Found", body: Data())
                }
            }
            return
        }
        forward(client, request: request, headers: lines, rest: rest, port: port)
    }

    /// Ajoute l'état du bouton + à la réponse de dustyPad, ou renvoie `nil` si Music ne lit rien ou qu'aucune playlist n'est choisie.
    private func withPlaylist(_ data: Data) -> Data? {
        var song: VinylSong?
        defer { musicLock.withLock { musicSong = song } }
        guard var answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var playing = answer["now_playing"] as? [String: Any], playing["app"] as? String == "Music",
              let title = playing["track"] as? String, let artist = playing["artist"] as? String, !title.isEmpty else { return nil }
        let current = VinylSong(artist: artist, title: title)
        guard let state = vinyl.adder.state(of: current, isVinyl: false) else { return nil }
        song = current
        playing[PlaylistScript.stateField] = state.rawValue
        answer["now_playing"] = playing
        return try? JSONSerialization.data(withJSONObject: answer)
    }

    /// Vrai pour la pochette d'un morceau lu dans Music ; celles de Spotify sont toujours à jour.
    private static func isMusicArtwork(_ target: String) -> Bool {
        artworkKey(target)?.hasPrefix("Music|") == true
    }

    /// Clé de la pochette demandée, ou `nil` si la requête porte sur autre chose.
    private static func artworkKey(_ target: String) -> String? {
        guard let url = URLComponents(string: target), url.path == "/api/pad/artwork" else { return nil }
        return url.queryItems?.first { $0.name == "k" }?.value
    }

    /// Clé d'accès envoyée par la page dans les en-têtes.
    private static func token(in headers: [String]) -> String? {
        let key = "x-pad-token:"
        return headers.first { $0.lowercased().hasPrefix(key) }.map { $0.dropFirst(key.count).trimmingCharacters(in: .whitespaces) }
    }

    /// Vrai si l'adresse contient la clé d'accès à dustyPad.
    private static func hasToken(_ target: String) -> Bool {
        guard let token = URLComponents(string: target)?.queryItems?.first(where: { $0.name == "token" })?.value else { return false }
        return (try? DustyPad.load().accepts(token)) == true
    }

    /// Interroge Music hors de la file du relais, puis répond dessus.
    private func checkArtwork(timeout: Double, then: @escaping (MusicArtwork.Answer) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let answer = MusicArtwork.check(timeout: timeout)
            queue.async { [self] in
                let isUnreachable = answer == .unknown
                if isUnreachable, !musicIsUnreachable {
                    DispatchQueue.main.async {
                        self.log("Pochette : Music ne répond pas (vérifier Confidentialité et sécurité > Automatisation)")
                    }
                }
                musicIsUnreachable = isUnreachable
                then(answer)
            }
        }
    }

    private func forward(_ client: NWConnection, request: [String], headers: [String], rest: Data, port: Int) {
        var lines = headers
        func name(_ line: String) -> String { line.prefix { $0 != ":" }.lowercased() }
        if !lines.contains(where: { name($0) == "upgrade" }) {
            // Une requête par connexion : inutile de découper les suivantes.
            lines.removeAll { ["connection", "keep-alive"].contains(name($0)) }
            lines.append("Connection: close")
        }
        let newHead = ([request.joined(separator: " ")] + lines).joined(separator: "\r\n")
        tunnel(client, to: port, first: Data(newHead.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }) + Self.headEnd + rest)
    }

    private func sendPage(to client: NWConnection, target: String, port: Int) {
        send(to: client, target: target, port: port, type: "text/html; charset=utf-8") {
            // Icône et nom proposés par « Sur l'écran d'accueil », pour distinguer les deux versions.
            $0.replacingOccurrences(of: "href=\"icon-180.png\"", with: "href=\"\(Self.iconPath)\"")
                .replacingOccurrences(of: "content=\"dustyPad\"", with: "content=\"dustyPad eLe\"")
                .replacingOccurrences(of: "</head>", with: Self.style + "\n</head>")
        }
    }

    /// Envoie un fichier texte de dustyPad après l'avoir modifié.
    private func send(to client: NWConnection, target: String, port: Int, type: String, edit: @escaping (String) -> String) {
        guard let url = URL(string: "http://127.0.0.1:\(port)\(target)") else { client.cancel(); return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        URLSession.shared.dataTask(with: request) { [self] data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else {
                respond(to: client, status: "502 Bad Gateway", body: Data("dustyPad ne répond pas.".utf8))
                return
            }
            respond(to: client, status: "200 OK", type: type, body: Data(edit(String(decoding: data, as: UTF8.self)).utf8))
        }.resume()
    }

    /// Modifie une réponse de dustyPad, qui vérifie d'abord l'accès. Si `edit` renvoie `nil`, elle passe telle quelle.
    private func sendEdited(to client: NWConnection, request: [String], headers: [String], rest: Data, port: Int,
                            edit: @escaping (Data) -> Data?) {
        guard let url = URL(string: "http://127.0.0.1:\(port)\(request[1])") else { client.cancel(); return }
        var query = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        if let token = Self.token(in: headers) { query.setValue(token, forHTTPHeaderField: "X-Pad-Token") }
        URLSession.shared.dataTask(with: query) { [self] data, response, _ in
            if let data, (response as? HTTPURLResponse)?.statusCode == 200, let body = edit(data) {
                respond(to: client, status: "200 OK", type: "application/json; charset=utf-8", body: body)
            } else {
                queue.async { self.forward(client, request: request, headers: headers, rest: rest, port: port) }
            }
        }.resume()
    }

    private func respond(to client: NWConnection, status: String, type: String = "text/html; charset=utf-8", body: Data) {
        let head = """
        HTTP/1.1 \(status)\r
        Content-Type: \(type)\r
        Content-Length: \(body.count)\r
        Cache-Control: no-store\r
        Connection: close\r
        \r\n
        """
        client.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true,
                    completion: .contentProcessed { _ in client.cancel() })
    }

    private func tunnel(_ client: NWConnection, to port: Int, first: Data) {
        // Passer par l'adresse que l'iPad a jointe : en 127.0.0.1, dustyPad ne le compterait pas comme connecté.
        var host = NWEndpoint.Host.ipv4(.loopback)
        if case .hostPort(let local, _)? = client.currentPath?.localEndpoint { host = local }
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { client.cancel(); return }

        let server = NWConnection(host: host, port: port, using: .tcp)
        server.stateUpdateHandler = { state in
            switch state {
            case .failed, .waiting: // dustyPad fermé
                server.cancel()
                client.cancel()
            case .cancelled:
                server.stateUpdateHandler = nil
            default:
                break
            }
        }
        server.start(queue: queue)
        server.send(content: first, completion: .contentProcessed { _ in })
        Self.pipe(from: client, to: server)
        Self.pipe(from: server, to: client)
    }

    /// Copie jusqu'à la fermeture d'un côté, puis ferme les deux.
    private static func pipe(from source: NWConnection, to target: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isDone, error in
            let isOver = isDone || error != nil
            guard let data, !data.isEmpty else {
                if isOver { source.cancel(); target.cancel() } else { pipe(from: source, to: target) }
                return
            }
            target.send(content: data, completion: .contentProcessed { sendError in
                if isOver || sendError != nil { source.cancel(); target.cancel() } else { pipe(from: source, to: target) }
            })
        }
    }
}
