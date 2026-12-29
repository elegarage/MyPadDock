import Foundation

/// Demande à Music, sur ce Mac, si le morceau en cours a une pochette.
///
/// En streaming, Music n'en fournit souvent aucune et dustyPad ressert alors celle d'un morceau précédent.
enum MusicArtwork {
    enum Answer {
        case available, missing
        /// Music n'a pas répondu, ou macOS a refusé l'accès.
        case unknown
    }

    private static let script = """
    if application "Music" is not running then return "0"
    tell application "Music" to return (count of artworks of current track) as text
    """

    /// Bloquant. Au premier appel, macOS demande l'autorisation de contrôler Music.
    static func check(timeout: Double = 5) -> Answer {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        guard (try? process.run()) != nil else { return .unknown }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            return .unknown
        }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard process.terminationStatus == 0,
              let count = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return .unknown }
        return count > 0 ? .available : .missing
    }
}
