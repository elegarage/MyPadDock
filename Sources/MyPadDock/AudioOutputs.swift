import CoreAudio
import Foundation

/// Sortie audio que macOS peut utiliser par défaut.
struct AudioOutput: Identifiable, Equatable {
    let id: AudioObjectID
    let uid: String
    let name: String
}

/// Quitte aussitôt une sortie audio exclue, qu'elle vienne du bouton dustyPad, de macOS ou d'une autre app.
///
/// macOS ne permet pas de masquer une sortie. Le bouton dustyPad les parcourt toutes, dans l'ordre de Core Audio :
/// passer à la suivante dans ce même ordre revient à sauter celle qui est exclue.
final class AudioOutputs: ObservableObject {
    /// Délai après un branchement pendant lequel un changement de sortie est attribué à macOS, pas à un appui.
    private static let plugDelay = 3.0

    @Published private(set) var available: [AudioOutput] = []
    /// Nom des sorties exclues, par identifiant : une sortie débranchée reste ainsi affichée.
    @Published private(set) var excluded = Prefs.excludedOutputs

    private var lastAllowed: String?
    private var lastPlug = Date.distantPast
    private var log: (String) -> Void = { _ in }

    /// À appeler sur le thread principal.
    func start(log: @escaping (String) -> Void) {
        self.log = log
        available = CoreAudioOutputs.all()
        listen(kAudioHardwarePropertyDevices) { [weak self] in
            self?.devicesChanged()
        }
        listen(kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in
            self?.leaveExcluded()
        }
        leaveExcluded()
    }

    func isAllowed(_ uid: String) -> Bool { excluded[uid] == nil }

    /// Faux pour la dernière sortie autorisée parmi celles branchées : il en faut toujours une.
    func canExclude(_ uid: String) -> Bool {
        available.contains { $0.uid != uid && isAllowed($0.uid) }
    }

    func setAllowed(_ allowed: Bool, uid: String, name: String) {
        guard allowed || canExclude(uid) else { return }
        excluded[uid] = allowed ? nil : name
        Prefs.excludedOutputs = excluded
        leaveExcluded()
    }

    private func devicesChanged() {
        let devices = CoreAudioOutputs.all()
        guard devices != available else { return }
        available = devices
        lastPlug = Date()
        leaveExcluded()
    }

    private func leaveExcluded() {
        guard let current = CoreAudioOutputs.current() else { return }
        guard !isAllowed(current.uid) else {
            lastAllowed = current.uid
            return
        }
        guard let target = replacement(for: current) else { return }
        if CoreAudioOutputs.select(target) {
            log("Sortie audio \(current.name) exclue : passage sur \(target.name)")
        } else {
            log("Sortie audio \(current.name) exclue, mais \(target.name) est indisponible")
        }
    }

    /// Après un branchement, la sortie d'avant ; sinon la suivante autorisée.
    private func replacement(for current: AudioOutput) -> AudioOutput? {
        let devices = CoreAudioOutputs.all()
        if Date().timeIntervalSince(lastPlug) < Self.plugDelay,
           let previous = devices.first(where: { $0.uid == lastAllowed && isAllowed($0.uid) }) {
            return previous
        }
        let index = devices.firstIndex { $0.uid == current.uid } ?? 0
        return (devices[index...] + devices[..<index]).first { isAllowed($0.uid) }
    }

    private func listen(_ selector: AudioObjectPropertySelector, _ action: @escaping () -> Void) {
        var address = CoreAudioOutputs.address(selector)
        AudioObjectAddPropertyListenerBlock(CoreAudioOutputs.system, &address, .main) { _, _ in action() }
    }
}

/// Lecture et choix de la sortie par défaut dans Core Audio.
private enum CoreAudioOutputs {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Dans l'ordre de macOS, sans les sorties virtuelles, que dustyPad ignore aussi.
    static func all() -> [AudioOutput] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).filter {
            number($0, kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioObjectPropertyScopeOutput) == 1
                && number($0, kAudioDevicePropertyTransportType) != kAudioDeviceTransportTypeVirtual
        }.compactMap(output)
    }

    static func current() -> AudioOutput? {
        number(system, kAudioHardwarePropertyDefaultOutputDevice).flatMap(output)
    }

    static func select(_ output: AudioOutput) -> Bool {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = output.id
        return AudioObjectSetPropertyData(system, &address, 0, nil, UInt32(MemoryLayout.size(ofValue: id)), &id) == noErr
    }

    private static func output(_ id: AudioObjectID) -> AudioOutput? {
        guard let uid = text(id, kAudioDevicePropertyDeviceUID) else { return nil }
        return AudioOutput(id: id, uid: uid, name: text(id, kAudioObjectPropertyName) ?? uid)
    }

    private static func number(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func text(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
