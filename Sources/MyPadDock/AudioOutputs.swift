import CoreAudio
import Foundation

/// Sortie audio que macOS peut utiliser par défaut.
struct AudioOutput: Identifiable, Equatable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let transport: UInt32
}

/// Quitte aussitôt une sortie audio exclue, qu'elle vienne du bouton dustyPad, de macOS ou d'une autre app.
///
/// macOS ne permet pas de masquer une sortie. Le bouton dustyPad les parcourt toutes, dans l'ordre de Core Audio :
/// passer à la suivante dans ce même ordre revient à sauter celle qui est exclue.
///
/// Le mode Vinyle s'appuie sur la même règle : tant qu'il est actif, la sortie de l'ampli est exclue elle aussi.
final class AudioOutputs: ObservableObject {
    /// Délai après un branchement pendant lequel un changement de sortie est attribué à macOS, pas à un appui.
    private static let plugDelay = 3.0

    @Published private(set) var available: [AudioOutput] = []
    /// Nom des sorties exclues, par identifiant : une sortie débranchée reste ainsi affichée.
    @Published private(set) var excluded = Prefs.excludedOutputs

    /// Vrai quand l'ampli est réservé à la platine.
    @Published private(set) var isVinyl = Prefs.isVinyl
    /// Sortie reliée à l'ampli.
    @Published private(set) var amp = Prefs.ampOutput

    private var lastAllowed: String?
    /// Vrai si la prise de l'ampli a été vue allumée pendant le mode Vinyle : seul un passage à l'arrêt y met fin.
    private var ampWasOn = Prefs.isVinyl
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

    /// Vrai si le son peut passer par cette sortie en ce moment.
    private func isUsable(_ uid: String) -> Bool { isAllowed(uid) && !(isVinyl && uid == amp?.uid) }

    /// Faux pour la dernière sortie autorisée parmi celles branchées : il en faut toujours une.
    func canExclude(_ uid: String) -> Bool {
        available.contains { $0.uid != uid && isUsable($0.uid) }
    }

    func setAllowed(_ allowed: Bool, uid: String, name: String) {
        guard allowed || canExclude(uid) else { return }
        excluded[uid] = allowed ? nil : name
        Prefs.excludedOutputs = excluded
        leaveExcluded()
    }

    // MARK: Mode Vinyle

    /// Choisit la sortie reliée à l'ampli. Sans effet en mode Vinyle.
    func setAmp(_ output: AudioOutput?) {
        guard !isVinyl else { return }
        amp = output.map { ($0.uid, $0.name) }
        Prefs.ampOutput = amp
    }

    /// Active ou quitte le mode Vinyle. Redemander l'état en cours ne fait rien.
    ///
    /// Music est mis en pause avant le changement de sortie, pour ne pas jouer un instant sur les haut-parleurs du Mac.
    func setVinyl(_ isOn: Bool) {
        guard isOn != isVinyl else { return }
        guard isOn else {
            endVinyl()
            log("Mode Vinyle désactivé")
            guard let output = CoreAudioOutputs.all().first(where: { $0.uid == amp?.uid }), isAllowed(output.uid) else { return }
            if CoreAudioOutputs.select(output) {
                log("Sortie audio : retour sur \(output.name)")
            } else {
                log("Sortie audio : \(output.name) est indisponible")
            }
            return
        }
        guard let amp else {
            log("Mode Vinyle : choisir la sortie de l'ampli dans Réglages… > Extensions")
            return
        }
        guard canExclude(amp.uid) else {
            log("Mode Vinyle : aucune autre sortie audio autorisée")
            return
        }
        isVinyl = true
        Prefs.isVinyl = true
        ampWasOn = false
        log("Mode Vinyle activé")
        MusicPause.run { [weak self] isDone in
            guard let self, self.isVinyl else { return }
            if !isDone { self.log("Mode Vinyle : Music n'a pas pu être mis en pause") }
            self.leaveAmp()
        }
    }

    /// Quitte le mode Vinyle quand l'ampli vient d'être éteint, sans renvoyer le son vers lui.
    func ampPlugRead(isOn: Bool) {
        guard isVinyl else { return }
        if isOn {
            ampWasOn = true
        } else if ampWasOn {
            endVinyl()
            log("Mode Vinyle désactivé : prise de l'ampli éteinte")
        }
    }

    private func endVinyl() {
        isVinyl = false
        Prefs.isVinyl = false
        ampWasOn = false
    }

    /// Un casque Bluetooth s'il est connecté, sinon les haut-parleurs du Mac, sinon n'importe quelle autre sortie.
    private func leaveAmp() {
        guard let current = CoreAudioOutputs.current(), current.uid == amp?.uid else { return }
        let usable = CoreAudioOutputs.all().filter { isUsable($0.uid) }
        let target = usable.first { [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains($0.transport) }
            ?? usable.first { $0.transport == kAudioDeviceTransportTypeBuiltIn } ?? usable.first
        guard let target else { return }
        if CoreAudioOutputs.select(target) {
            log("Sortie audio : passage sur \(target.name)")
        } else {
            log("Sortie audio : \(target.name) est indisponible")
        }
    }

    // MARK: Sorties exclues

    private func devicesChanged() {
        let devices = CoreAudioOutputs.all()
        guard devices != available else { return }
        available = devices
        lastPlug = Date()
        leaveExcluded()
    }

    private func leaveExcluded() {
        guard let current = CoreAudioOutputs.current() else { return }
        guard !isUsable(current.uid) else {
            lastAllowed = current.uid
            return
        }
        guard let target = replacement(for: current) else { return }
        let reason = isAllowed(current.uid) ? "réservée au vinyle" : "exclue"
        if CoreAudioOutputs.select(target) {
            log("Sortie audio \(current.name) \(reason) : passage sur \(target.name)")
        } else {
            log("Sortie audio \(current.name) \(reason), mais \(target.name) est indisponible")
        }
    }

    /// Après un branchement, la sortie d'avant ; sinon la suivante autorisée.
    private func replacement(for current: AudioOutput) -> AudioOutput? {
        let devices = CoreAudioOutputs.all()
        if Date().timeIntervalSince(lastPlug) < Self.plugDelay,
           let previous = devices.first(where: { $0.uid == lastAllowed && isUsable($0.uid) }) {
            return previous
        }
        let index = devices.firstIndex { $0.uid == current.uid } ?? 0
        return (devices[index...] + devices[..<index]).first { isUsable($0.uid) }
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
        return AudioOutput(id: id, uid: uid, name: text(id, kAudioObjectPropertyName) ?? uid,
                           transport: number(id, kAudioDevicePropertyTransportType) ?? kAudioDeviceTransportTypeUnknown)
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
