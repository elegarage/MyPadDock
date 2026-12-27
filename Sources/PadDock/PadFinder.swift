import Foundation
import Network

struct FoundPad: Identifiable, Equatable {
    let host: String
    /// Connu seulement après une première connexion réussie.
    let name: String?
    var id: String { host }
}

/// Cherche sur le réseau local les appareils dont le SSH est ouvert.
/// Un iPad jailbreaké ne s'annonce pas en Bonjour : il faut essayer chaque adresse.
final class PadFinder: ObservableObject {
    @Published private(set) var isSearching = false
    /// nil tant qu'aucune recherche n'a été lancée.
    @Published private(set) var results: [FoundPad]?

    private let queue = DispatchQueue(label: "paddock.finder")
    private static let timeout = 2
    private static let otherSystems = ["debian", "ubuntu", "raspbian", "freebsd", "windows"]

    func search() {
        guard !isSearching else { return }
        isSearching = true
        results = nil
        let group = DispatchGroup()
        var hosts: [String] = [] // modifié uniquement sur `queue`
        for host in Self.candidates() {
            group.enter()
            probe(host) { isCandidate in
                if isCandidate { hosts.append(host) }
                group.leave()
            }
        }
        group.notify(queue: queue) {
            let names = Prefs.padNames
            let found = hosts
                .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
                .map { FoundPad(host: $0, name: names[$0]) }
            DispatchQueue.main.async {
                self.results = found
                self.isSearching = false
            }
        }
    }

    func clear() { results = nil }

    /// Lit la première ligne envoyée par le serveur SSH, sans tenter de s'identifier.
    private func probe(_ host: String, completion: @escaping (Bool) -> Void) {
        let options = NWProtocolTCP.Options()
        options.connectionTimeout = Self.timeout
        let connection = NWConnection(
            host: NWEndpoint.Host(host), port: 22, using: NWParameters(tls: nil, tcp: options))
        var finished = false
        func finish(_ isCandidate: Bool) {
            guard !finished else { return }
            finished = true
            connection.cancel()
            completion(isCandidate)
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.receive(minimumIncompleteLength: 1, maximumLength: 255) { data, _, _, _ in
                    let banner = String(decoding: data ?? Data(), as: UTF8.self).lowercased()
                    finish(banner.hasPrefix("ssh-") && !Self.otherSystems.contains { banner.contains($0) })
                }
            case .failed, .waiting: finish(false)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + .seconds(Self.timeout)) { finish(false) }
    }

    /// Les 254 adresses voisines du Mac sur chaque réseau Wi-Fi ou Ethernet.
    private static func candidates() -> [String] {
        var own = Set<String>()
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var next = list
        while let interface = next?.pointee {
            next = interface.ifa_next
            guard let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: interface.ifa_name).hasPrefix("en") else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                own.insert(String(cString: text))
            }
        }
        let networks = Set(own.filter { !$0.hasPrefix("169.254.") }
            .map { $0.split(separator: ".").dropLast().joined(separator: ".") })
        return networks.flatMap { network in (1...254).map { "\(network).\($0)" } }
            .filter { !own.contains($0) }
    }
}
