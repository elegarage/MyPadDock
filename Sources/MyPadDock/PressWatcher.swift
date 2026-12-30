import Foundation

/// Prévient quand le bouton d'une prise est touché sur le pad, sans interroger dustyPad en boucle.
///
/// Garde ouvert le canal par lequel dustyPad envoie l'état de ses boutons à chaque changement.
final class PressWatcher {
    /// Regroupe les appuis rapprochés. Inutile d'attendre la prise : dustyPad signale l'appui une fois l'ordre exécuté.
    private static let groupingDelay = 0.3
    private static let retryDelay = 5.0

    private let queue = DispatchQueue(label: "paddock.presses", qos: .utility)
    private var socket: URLSessionWebSocketTask?
    private var lit: Set<String>?
    /// Appuis envoyés par MyPadDock lui-même : ils ne doivent pas relancer une lecture.
    private var ownPresses: [String: (isOn: Bool, until: Date)] = [:]
    private var pending: DispatchWorkItem?
    private var onPress: () -> Void = {}

    /// `onPress` est appelé hors du thread principal.
    func start(onPress: @escaping () -> Void) {
        queue.async { self.onPress = onPress }
        update()
    }

    /// Ouvre ou ferme le canal selon le réglage.
    func update() {
        queue.async { [self] in
            if Prefs.syncsPlugs {
                if socket == nil { connect() }
            } else {
                pending?.cancel()
                socket?.cancel(with: .normalClosure, reason: nil)
                socket = nil
            }
        }
    }

    /// À appeler avant puis après un appui envoyé par MyPadDock : son écho est ignoré jusqu'à `seconds` plus tard.
    func ignore(_ id: String, isOn: Bool, for seconds: Double) {
        queue.sync {
            // Écho déjà reçu : ne rien réarmer, sinon un vrai appui serait ignoré.
            if ownPresses[id] == nil, lit?.contains(id) == isOn { return }
            ownPresses[id] = (isOn, Date().addingTimeInterval(seconds))
        }
    }

    // MARK: Canal

    private func connect() {
        guard let new = try? DustyPad.load().events() else { retry(); return }
        socket = new
        lit = nil // le premier état reçu sert de référence
        receive(from: new)
        new.resume()
    }

    private func receive(from current: URLSessionWebSocketTask) {
        current.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard self.socket === current else { return }
                guard case .success(let message) = result else {
                    current.cancel()
                    self.socket = nil
                    self.retry()
                    return
                }
                if let state = DustyPad.litButtons(in: message) { self.changed(to: state) }
                self.receive(from: current)
            }
        }
    }

    private func retry() {
        queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in self?.update() }
    }

    private func changed(to state: Set<String>) {
        defer { lit = state }
        guard let lit, lit != state, let plugs = try? DustyPad.load().plugs else { return }
        let touched = plugs.map(\.id).filter { id in
            guard lit.contains(id) != state.contains(id) else { return false }
            let own = ownPresses.removeValue(forKey: id)
            return own.map { $0.isOn != state.contains(id) || $0.until < Date() } ?? true
        }
        guard !touched.isEmpty else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onPress() }
        pending = work
        queue.asyncAfter(deadline: .now() + Self.groupingDelay, execute: work)
    }
}
