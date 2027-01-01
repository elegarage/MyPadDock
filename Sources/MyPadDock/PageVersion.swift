import CryptoKit
import Foundation

/// Recharge la page du pad quand elle date d'une autre version de MyPadDock.
///
/// La page reste ouverte pendant des jours sur l'iPad : sans cela, une mise à jour n'y apparaîtrait qu'en la rouvrant.
/// Elle indique sa version en ouvrant son canal d'événements, et comprend déjà l'ordre « reload » de dustyPad.
enum PageVersion {
    static let eventsPath = "/api/events"
    private static let field = "mypaddock"
    private static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    private static let channel = #""/api/events?token=" + encodeURIComponent(TOKEN)"#

    /// Ajoute la version à l'adresse du canal, ou renvoie `nil` si dustyPad a changé.
    static func apply(to script: String) -> String? {
        guard script.components(separatedBy: channel).count == 2 else { return nil }
        return script.replacingOccurrences(of: channel, with: channel + " + \"&\(field)=\(current)\"")
    }

    static func isCurrent(_ target: String) -> Bool {
        URLComponents(string: target)?.queryItems?.first { $0.name == field }?.value == current
    }

    /// Accepte le canal (WebSocket) et y envoie l'ordre de recharger, ou renvoie `nil` si ce n'en est pas un.
    static func reloadAnswer(to headers: [String]) -> Data? {
        let name = "sec-websocket-key:"
        guard let line = headers.first(where: { $0.lowercased().hasPrefix(name) }) else { return nil }
        let key = line.dropFirst(name.count).trimmingCharacters(in: .whitespaces)
        // Constante et calcul imposés par la norme WebSocket (RFC 6455).
        let digest = Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))
        let head = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            + "Sec-WebSocket-Accept: \(Data(digest).base64EncodedString())\r\n\r\n"
        let order = Data(#"{"type":"reload"}"#.utf8)
        return Data(head.utf8) + [0x81, UInt8(order.count)] + order // un seul message texte, court
    }
}
