import Foundation

/// Batterie d'un appareil relié au Mac.
struct Battery: Equatable {
    let name: String
    let percent: Int
}

/// Complète les batteries du bloc « Système » de dustyPad avec tous les appareils connus de macOS, comme un casque Bluetooth.
///
/// dustyPad ne lit pas la liste d'alimentation de macOS, plus complète que ses propres sources.
final class Batteries: ObservableObject {
    /// Durée de validité d'une lecture : le pad demande les données toutes les 5 s.
    private static let cacheDuration = 30.0

    /// Appareils connectés, masqués compris.
    @Published private(set) var connected: [Battery] = []
    /// Nom affiché sur le pad, par nom d'appareil.
    @Published private(set) var labels = Prefs.batteryLabels
    @Published private(set) var hidden = Set(Prefs.hiddenBatteries)

    private let lock = NSLock()
    private var cache: (list: [Battery], date: Date)?
    private var fromPad: [Battery] = []

    /// Appareils réglés auparavant mais absents, pour pouvoir changer leur réglage.
    var disconnected: [String] {
        hidden.union(labels.keys).filter { name in !connected.contains { $0.name == name } }.sorted()
    }

    /// À appeler sur le thread principal.
    func setShown(_ shown: Bool, name: String) {
        if shown { hidden.remove(name) } else { hidden.insert(name) }
        Prefs.hiddenBatteries = hidden.sorted()
    }

    /// Un nom vide rétablit celui de l'appareil. À appeler sur le thread principal.
    func setLabel(_ label: String, name: String) {
        labels[name] = label.isEmpty ? nil : label
        Prefs.batteryLabels = labels
    }

    /// Relit les batteries pour les réglages.
    func refresh() {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            publish(Self.merge(lock.withLock { fromPad }, with: read()))
        }
    }

    /// Complète une réponse de dustyPad (`/api/pad/system`), ou renvoie `nil` si son format a changé.
    /// Peut bloquer un court instant : à appeler hors du thread principal.
    func apply(to body: Data) -> Data? {
        guard var stats = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let accessories = stats["accessories"] as? [[String: Any]] else { return nil }
        let known = accessories.compactMap { item -> Battery? in
            guard let name = item["name"] as? String, let percent = item["percent"] as? Int else { return nil }
            return Battery(name: name, percent: percent)
        }
        lock.withLock { fromPad = known }
        let all = Self.merge(known, with: read())
        publish(all)

        let hidden = Set(Prefs.hiddenBatteries), labels = Prefs.batteryLabels
        stats["accessories"] = all.filter { !hidden.contains($0.name) }.map { battery -> [String: Any] in
            ["name": labels[battery.name] ?? battery.name, "percent": battery.percent]
        }
        return try? JSONSerialization.data(withJSONObject: stats)
    }

    /// dustyPad détaille certains appareils (« AirPods L », « AirPods R ») : ils ne sont pas répétés.
    static func merge(_ known: [Battery], with others: [Battery]) -> [Battery] {
        known + others.filter { other in !known.contains { $0.name.hasPrefix(other.name) } }
    }

    /// Lignes du type ` -Bose eLe (id=26743696)	70%; discharging present: true`.
    static func parse(_ text: String) -> [Battery] {
        text.split(separator: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: #/\s*-(.+) \(id=\d+\)\s+(\d+)%.*/#),
                  !match.1.hasPrefix("InternalBattery"), let percent = Int(match.2) else { return nil }
            return Battery(name: String(match.1), percent: percent)
        }
    }

    private func publish(_ list: [Battery]) {
        DispatchQueue.main.async { if self.connected != list { self.connected = list } }
    }

    private func read() -> [Battery] {
        lock.withLock {
            if let cache, Date().timeIntervalSince(cache.date) < Self.cacheDuration { return cache.list }
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            process.arguments = ["-g", "accps"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return [] }
            let list = Self.parse(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
            process.waitUntilExit()
            cache = (list, Date())
            return list
        }
    }
}
