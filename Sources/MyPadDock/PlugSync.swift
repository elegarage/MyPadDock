import Foundation

/// Recale les boutons marche/arrêt de dustyPad sur l'état réel des prises de Domicile.
///
/// Une prise est suivie quand son bouton dustyPad alterne entre les raccourcis « nom ON » et « nom OFF »,
/// et que le raccourci « home STATUS » renvoie une ligne « nom=1 » ou « nom=0 ».
/// Le bouton du mode Vinyle suit la même règle, avec « vinyl ON » et « vinyl OFF » : son état vient de MyPadDock.
final class PlugSync: ObservableObject {
    static let statusShortcut = "home STATUS"
    static let vinylName = "vinyl"
    private static let interval = 10.0

    @Published private(set) var isRunning = false
    /// Résultat de la dernière mise à jour, affiché dans l'onglet Extensions.
    @Published private(set) var message: String?
    /// État à afficher à côté du bouton d'actualisation.
    var summary: String { isRunning ? "Lecture…" : message ?? "Pas encore lu" }

    private let queue = DispatchQueue(label: "paddock.plugs", qos: .utility)
    private let presses = PressWatcher()
    private var isPaused: () -> Bool = { false }
    private var vinylState: ([String: Bool]) -> Bool = { _ in false }
    private var log: (String) -> Void = { _ in }
    private var lastProblem: String?

    /// `vinylState` reçoit l'état des prises et renvoie celui du mode Vinyle.
    /// `isPaused`, `vinylState` et `log` sont appelés sur le thread principal.
    func start(isPaused: @escaping () -> Bool, vinylState: @escaping ([String: Bool]) -> Bool,
               log: @escaping (String) -> Void) {
        self.isPaused = isPaused
        self.vinylState = vinylState
        self.log = log
        scheduleNext()
        presses.start { [weak self] in self?.update() }
    }

    /// À appeler quand la synchronisation est activée ou désactivée.
    func settingChanged() { presses.update() }

    /// Mise à jour ponctuelle, dans les deux modes ; lancée aussi à chaque appui sur le bouton d'une prise.
    /// Réessaie si dustyPad ou Domicile ne sont pas encore prêts.
    func update(after delay: Double = 0, attempts: Int = 1) {
        guard Prefs.syncsPlugs else { return }
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, Prefs.syncsPlugs else { return }
            if !self.sync(), attempts > 1 { self.update(after: 5, attempts: attempts - 1) }
        }
    }

    /// Mode automatique. Reprogrammé après chaque passage : deux lectures ne se chevauchent jamais.
    private func scheduleNext() {
        queue.asyncAfter(deadline: .now() + Self.interval) { [weak self] in
            guard let self else { return }
            if Prefs.syncsPlugs, Prefs.autoSyncsPlugs, !DispatchQueue.main.sync(execute: self.isPaused) {
                _ = self.sync()
            }
            self.scheduleNext()
        }
    }

    private func sync() -> Bool {
        DispatchQueue.main.async { self.isRunning = true }
        do {
            let pad = try DustyPad.load()
            guard !pad.plugs.isEmpty else {
                throw PlugError("aucun bouton dustyPad n'alterne entre « nom ON » et « nom OFF »")
            }
            var wrong = try mismatches(pad)
            if !wrong.isEmpty {
                // Relire évite d'annuler un geste fait pendant la première lecture.
                Thread.sleep(forTimeInterval: 1)
                let again = try mismatches(pad)
                wrong = wrong.filter { again[$0.key] == $0.value }
            }
            for (plug, isOn) in wrong {
                presses.ignore(plug.id, isOn: isOn, for: 60)
                defer { presses.ignore(plug.id, isOn: isOn, for: 2) }
                try pad.press(plug)
                report(plug.name == Self.vinylName
                    ? "Bouton \(plug.label) recalé : mode Vinyle \(isOn ? "activé" : "désactivé")"
                    : "Bouton \(plug.label) recalé : prise \(isOn ? "allumée" : "éteinte")")
            }
            if lastProblem != nil { report("Prises : lecture rétablie") }
            lastProblem = nil
            finish("À jour à \(Date().formatted(date: .omitted, time: .shortened))")
            return true
        } catch {
            let problem = (error as? PlugError)?.message ?? error.localizedDescription
            if problem != lastProblem { report("Prises : \(problem)") }
            lastProblem = problem
            finish("Échec : \(problem)")
            return false
        }
    }

    private func finish(_ text: String) {
        DispatchQueue.main.async {
            self.isRunning = false
            self.message = text
        }
    }

    /// Prises dont le bouton est faux, avec leur état réel.
    private func mismatches(_ pad: DustyPad) throws -> [DustyPad.Plug: Bool] {
        var real = try Self.readPlugs()
        real[Self.vinylName] = DispatchQueue.main.sync { vinylState(real) }
        let lit = try pad.litButtons()
        var result: [DustyPad.Plug: Bool] = [:]
        for plug in pad.plugs {
            if let isOn = real[plug.name], isOn != lit.contains(plug.id) { result[plug] = isOn }
        }
        return result
    }

    private func report(_ text: String) {
        DispatchQueue.main.async { self.log(text) }
    }

    private static func readPlugs() throws -> [String: Bool] {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("paddock-prises-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", statusShortcut, "-o", file.path, "--output-type", "public.plain-text"]
        process.standardInput = FileHandle.nullDevice // sinon le raccourci attend une entrée
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        if done.wait(timeout: .now() + 15) == .timedOut {
            process.terminate()
            throw PlugError("« \(statusShortcut) » ne répond pas")
        }
        guard process.terminationStatus == 0, let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw PlugError("« \(statusShortcut) » a échoué")
        }
        return parse(text)
    }

    static func parse(_ text: String) -> [String: Bool] {
        var plugs: [String: Bool] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, ["0", "1"].contains(parts[1]) else { continue }
            plugs[parts[0]] = parts[1] == "1"
        }
        return plugs
    }
}

struct PlugError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// Accès local à dustyPad. Interface interne et non documentée : elle peut changer à une mise à jour.
struct DustyPad {
    static let bundleIdentifier = "com.dustypad.app"

    struct Plug: Hashable {
        let id: String, label: String, name: String
    }

    let plugs: [Plug]
    let port: Int
    private let token: String

    /// Relu à chaque passage : les boutons peuvent changer dans dustyPad.
    static func load() throws -> DustyPad {
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/dustyPad/config.json")
        guard let data = try? Data(contentsOf: file),
              let config = try? JSONDecoder().decode(Config.self, from: data) else {
            throw PlugError("réglages de dustyPad illisibles")
        }
        let plugs = config.layout.buttons.compactMap { button -> Plug? in
            guard button.action.type == "shortcut", button.alt?.action.type == "shortcut",
                  let on = button.action.name, on.hasSuffix(" ON") else { return nil }
            let name = String(on.dropLast(3))
            guard button.alt?.action.name == name + " OFF" else { return nil }
            return Plug(id: button.id, label: button.label, name: name)
        }
        return DustyPad(plugs: plugs, port: config.port, token: config.token)
    }

    /// Vrai si c'est bien la clé d'accès à dustyPad.
    func accepts(_ key: String) -> Bool { key == token }

    /// Page custom avec la clé d'accès : l'iPad n'a pas de code à saisir. À ne jamais écrire dans le journal.
    var pairedPage: String {
        let key = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? token
        return "\(CoverRelay.address)/pad/?token=\(key)"
    }

    /// Canal des changements d'état de dustyPad, à ouvrir avec `resume()`.
    func events() throws -> URLSessionWebSocketTask {
        guard let url = URL(string: "ws://127.0.0.1:\(port)/api/events?token=\(token)") else {
            throw PlugError("réglages de dustyPad illisibles")
        }
        return URLSession.shared.webSocketTask(with: url)
    }

    /// Boutons allumés selon un message du canal, ou `nil` s'il parle d'autre chose.
    static func litButtons(in message: URLSessionWebSocketTask.Message) -> Set<String>? {
        guard case .string(let text) = message,
              let state = try? JSONDecoder().decode(State.self, from: Data(text.utf8)), state.type == "state" else { return nil }
        return Set(state.on.filter(\.value).keys)
    }

    /// Boutons allumés. dustyPad envoie l'état complet à chaque nouvelle connexion.
    func litButtons() throws -> Set<String> {
        let socket = try events()
        let done = DispatchSemaphore(value: 0)
        let box = Box<Set<String>?>(nil)
        func receive() {
            socket.receive { result in
                guard case .success(let message) = result else { done.signal(); return }
                if let lit = Self.litButtons(in: message) {
                    box.value = lit
                    done.signal()
                } else {
                    receive()
                }
            }
        }
        receive()
        socket.resume()
        let answered = done.wait(timeout: .now() + 5) == .success
        socket.cancel(with: .normalClosure, reason: nil)
        guard answered, let lit = box.value else { throw PlugError("dustyPad ne répond pas") }
        return lit
    }

    /// Équivaut à un appui sur l'iPad : lance l'ordre déjà en vigueur et corrige l'aspect du bouton.
    func press(_ plug: Plug) throws {
        guard let url = URL(string: "http://127.0.0.1:\(port)/api/pad/press/\(plug.id)") else {
            throw PlugError("réglages de dustyPad illisibles")
        }
        var request = URLRequest(url: url, timeoutInterval: 35)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "X-Pad-Token")
        let done = DispatchSemaphore(value: 0)
        let box = Box(false)
        URLSession.shared.dataTask(with: request) { _, response, _ in
            box.value = (response as? HTTPURLResponse)?.statusCode == 200
            done.signal()
        }.resume()
        done.wait()
        guard box.value else { throw PlugError("dustyPad a refusé de recaler \(plug.label)") }
    }

    private final class Box<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
    }

    private struct State: Decodable {
        let type: String
        let on: [String: Bool]
    }

    private struct Config: Decodable {
        struct Action: Decodable { let type: String, name: String? }
        struct Alt: Decodable { let action: Action }
        struct Button: Decodable { let id: String, label: String, action: Action, alt: Alt? }
        struct Layout: Decodable { let buttons: [Button] }
        let port: Int, token: String, layout: Layout
    }
}
