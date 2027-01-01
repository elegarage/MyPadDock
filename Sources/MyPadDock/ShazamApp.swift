import AppKit
import Combine

/// Ouvre l'app Shazam en entrant en mode Vinyle et la quitte en sortant.
///
/// La reconnaissance du disque n'en dépend pas : elle passe par le raccourci de `VinylListener`.
final class ShazamApp {
    private static let bundleIdentifier = "com.shazam.mac.Shazam"

    private var modeWatcher: AnyCancellable?
    private var isVinyl = false
    private var log: (String) -> Void = { _ in }

    /// À appeler sur le thread principal. `log` est appelé sur ce même thread.
    func start(mode: Published<Bool>.Publisher, log: @escaping (String) -> Void) {
        self.log = log
        modeWatcher = mode.removeDuplicates().sink { [weak self] isOn in
            guard let self, isOn != self.isVinyl else { return } // au lancement hors mode Vinyle, Shazam reste tel quel
            self.isVinyl = isOn
            if isOn { self.open() } else { self.quit() }
        }
    }

    private var running: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier)
    }

    /// Sans passer devant les autres fenêtres. Sans effet si Shazam est absent ou déjà ouvert.
    private func open() {
        guard running.isEmpty,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier) else { return }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: app, configuration: options) { _, error in
            DispatchQueue.main.async {
                if let error {
                    self.log("Ouverture de Shazam : \(error.localizedDescription)")
                } else if !self.isVinyl {
                    self.quit() // mode quitté pendant l'ouverture
                }
            }
        }
    }

    private func quit() { running.forEach { $0.terminate() } }
}
