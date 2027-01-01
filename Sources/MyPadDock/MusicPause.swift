import Foundation

/// Met Music en pause, sur ce Mac.
enum MusicPause {
    private static let script = """
    if application "Music" is running then tell application "Music" to pause
    """

    /// `then` est appelé sur le thread principal, avec faux si Music n'a pas obéi dans le temps imparti.
    static func run(timeout: Double = 3, then: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let isDone = pause(timeout: timeout)
            DispatchQueue.main.async { then(isDone) }
        }
    }

    private static func pause(timeout: Double) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        guard (try? process.run()) != nil else { return false }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            return false
        }
        return process.terminationStatus == 0
    }
}
