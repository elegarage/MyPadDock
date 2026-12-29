import AppKit

enum PadStatus: Equatable {
    case unknown, awake, asleep
    case failed(String)

    /// L'iPad répond, mais n'accepte pas encore la clé du Mac.
    static let needsAccess = PadStatus.failed("Accès à configurer")
}

struct PadError: Error {
    let message: String
    /// Faux si réessayer ne sert à rien (mauvais réglage plutôt que réseau).
    let retryable: Bool

    static let needsAccess = PadError(message: "Accès à configurer", retryable: false)
}

/// Pilote l'iPad en SSH, via la commande `activator` du jailbreak.
enum PadClient {
    enum Command: String {
        case check, sleep, wake
        /// Réveille l'iPad et ouvre la version custom de dustyPad dans Safari, déjà appairée.
        case openPage

        /// "sleepbutton" est une bascule : l'état est vérifié avant pour ne jamais faire l'inverse.
        var script: String {
            let guardActivator = "command -v activator >/dev/null || exit 127; "
            switch self {
            case .check:
                return guardActivator + "activator current-mode; uname -n"
            case .sleep:
                return guardActivator + """
                [ "$(activator current-mode)" = lockscreen ] || \
                activator send libactivator.system.sleepbutton
                """
            case .wake:
                return guardActivator + """
                if [ "$(activator current-mode)" = lockscreen ]; then \
                activator send libactivator.system.homebutton; sleep 1; \
                activator send libactivator.lockscreen.dismiss; fi
                """
            case .openPage:
                return "read -r page; " + Command.wake.script + "; command -v uiopen >/dev/null || exit 126; uiopen --url \"$page\""
            }
        }

        /// Le réveil et l'ouverture s'enchaînent dans la même commande.
        var timeout: Double { self == .openPage ? 15 : 8 }
    }

    static let keyPath = NSHomeDirectory() + "/.ssh/dustypad_ipad"

    static func isValidHost(_ host: String) -> Bool {
        host.range(of: "^[A-Za-z0-9][A-Za-z0-9.-]*$", options: .regularExpression) != nil
    }

    /// Bloquant : à appeler hors du thread principal, sauf juste avant la veille du Mac.
    static func run(_ command: Command, timeout: Double? = nil) -> Result<PadStatus, PadError> {
        let host = Prefs.currentHost
        guard isValidHost(host) else {
            return .failure(PadError(message: "Adresse de l'iPad à renseigner", retryable: false))
        }
        guard FileManager.default.fileExists(atPath: keyPath) else {
            return .failure(.needsAccess)
        }
        var input: Data?
        if command == .openPage {
            guard let page = try? DustyPad.load().pairedPage else {
                return .failure(PadError(message: "Réglages de dustyPad illisibles", retryable: false))
            }
            input = Data((page + "\n").utf8)
        }

        let ssh = Process()
        ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        ssh.arguments = [
            "-i", keyPath, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=4",
            "mobile@\(host)", command.script,
        ]
        let output = Pipe(), errors = Pipe()
        if let input {
            // L'adresse contient la clé de dustyPad : hors des arguments, elle n'apparaît pas dans la liste des processus du Mac.
            let pipe = Pipe()
            pipe.fileHandleForWriting.write(input)
            try? pipe.fileHandleForWriting.close()
            ssh.standardInput = pipe
        } else {
            ssh.standardInput = FileHandle.nullDevice
        }
        ssh.standardOutput = output
        ssh.standardError = errors
        let done = DispatchSemaphore(value: 0)
        ssh.terminationHandler = { _ in done.signal() }
        do { try ssh.run() } catch {
            return .failure(PadError(message: error.localizedDescription, retryable: false))
        }
        if done.wait(timeout: .now() + (timeout ?? command.timeout)) == .timedOut {
            ssh.terminate()
            return .failure(PadError(message: "L'iPad ne répond pas", retryable: true))
        }

        func text(_ pipe: Pipe) -> String {
            String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }
        guard ssh.terminationStatus == 0 else {
            return .failure(explain(status: ssh.terminationStatus, stderr: text(errors)))
        }
        switch command {
        case .sleep: return .success(.asleep)
        case .wake, .openPage: return .success(.awake)
        case .check:
            let lines = text(output).split(separator: "\n").map(String.init) // état, puis nom
            if lines.count > 1 { Prefs.padNames[host] = lines[1] }
            return .success(lines.first == "lockscreen" ? .asleep : .awake)
        }
    }

    private static func explain(status: Int32, stderr: String) -> PadError {
        if status == 127 {
            return PadError(message: "Activator absent de l'iPad", retryable: false)
        }
        if status == 126 {
            return PadError(message: "uiopen absent de l'iPad", retryable: false)
        }
        if stderr.contains("Connection refused") {
            return PadError(message: "SSH fermé : relance le jailbreak", retryable: true)
        }
        if stderr.contains("REMOTE HOST IDENTIFICATION HAS CHANGED") {
            return PadError(message: "L'identité de l'iPad a changé", retryable: false)
        }
        if stderr.contains("Permission denied") || stderr.contains("Host key verification failed") {
            return .needsAccess
        }
        return PadError(message: "iPad injoignable", retryable: true)
    }

    /// Crée la clé si besoin, puis ouvre le Terminal : le mot de passe ne passe jamais par l'app.
    static func configureAccess() throws {
        let host = Prefs.currentHost
        guard isValidHost(host) else {
            throw PadError(message: "Adresse de l'iPad à renseigner", retryable: false)
        }
        let script = """
        #!/bin/zsh
        key="$HOME/.ssh/dustypad_ipad"
        mkdir -p -m 700 "$HOME/.ssh"
        [[ -f "$key" ]] || ssh-keygen -q -t ed25519 -f "$key" -N "" -C "paddock"
        echo "Entre le mot de passe SSH de l'iPad (utilisateur mobile)."
        ssh-copy-id -i "$key.pub" "mobile@\(host)" && echo "C'est prêt, tu peux fermer cette fenêtre."
        """
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("paddock-acces.command")
        try script.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
    }
}
