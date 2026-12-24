import CoreAudio
import Foundation

/// CoreAudio device lookup and the system default input.
enum AudioDevices {
    static let pocketMicName = "Pocket Mic"

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func allIDs() -> [AudioDeviceID] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &ref) {
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0)
        }
        guard status == noErr, let ref else { return nil }
        return ref.takeRetainedValue() as String
    }

    static func name(_ id: AudioDeviceID) -> String? { string(id, kAudioObjectPropertyName) }
    static func uid(_ id: AudioDeviceID) -> String? { string(id, kAudioDevicePropertyDeviceUID) }

    static func channelCount(_ id: AudioDeviceID, input: Bool) -> Int {
        var addr = address(kAudioDevicePropertyStreamConfiguration,
                           input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let list = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, list) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(list).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func device(uid: String) -> AudioDeviceID? {
        allIDs().first { self.uid($0) == uid }
    }

    static let pocketMicUID = "heypocket.PocketMic"

    static var pocketMic: AudioDeviceID? {
        // Dictation writes to the driver’s output and the other app reads its input.
        guard let id = device(uid: pocketMicUID),
              channelCount(id, input: true) > 0, channelCount(id, input: false) > 0 else { return nil }
        return id
    }

    static func isPocketMic(_ id: AudioDeviceID) -> Bool { uid(id) == pocketMicUID }

    private static func number(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var addr = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }

    static func transport(_ id: AudioDeviceID) -> UInt32 { number(id, kAudioDevicePropertyTransportType) }

    /// Whether any app listens to the device or plays into it right now.
    static func isInUse(_ id: AudioDeviceID) -> Bool { number(id, kAudioDevicePropertyDeviceIsRunningSomewhere) != 0 }

    /// Microphones other than Pocket Mic: built-in first, virtual and combined devices last.
    static func inputs() -> [AudioDeviceID] {
        let all = allIDs().filter { channelCount($0, input: true) > 0 && !isPocketMic($0) }
        func rank(_ id: AudioDeviceID) -> Int {
            switch transport(id) {
            case kAudioDeviceTransportTypeBuiltIn: return 0
            case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate: return 2
            default: return 1
            }
        }
        return (0...2).flatMap { r in all.filter { rank($0) == r } }
    }

    static var defaultInput: AudioDeviceID? {
        var addr = address(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr,
              id != 0 else { return nil }
        return id
    }

    @discardableResult
    static func setDefaultInput(_ id: AudioDeviceID) -> Bool {
        var addr = address(kAudioHardwarePropertyDefaultInputDevice)
        var value = id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &value) == noErr
    }
}

/// Switches the default input to Pocket Mic for a dictation and back. The input in use before is
/// saved first, so a crash mid-dictation is undone on the next launch.
enum InputSwitch {
    private static let savedKey = "restoreInputUID"

    static func engage(_ mic: AudioDeviceID) {
        if let current = AudioDevices.defaultInput, current != mic, let uid = AudioDevices.uid(current) {
            UserDefaults.standard.set(uid, forKey: savedKey)
        }
        AudioDevices.setDefaultInput(mic)
    }

    /// Where the input goes after dictating: the chosen mic, else the one in use before (saved when
    /// dictation starts; the current one before that), else the built-in mic, else any other.
    /// Never Pocket Mic, so dictation can't leave the Mac on it.
    static func returnTarget(choice: String?) -> AudioDeviceID? {
        let saved = UserDefaults.standard.string(forKey: savedKey)
        let current = AudioDevices.defaultInput.flatMap { AudioDevices.uid($0) }
        for uid in [choice, saved, current].compactMap({ $0 }) {
            if let id = AudioDevices.device(uid: uid), !AudioDevices.isPocketMic(id),
               AudioDevices.channelCount(id, input: true) > 0 { return id }
        }
        return AudioDevices.inputs().first
    }

    /// Name of the input that comes back after dictation.
    static func returnName(choice: String?) -> String {
        returnTarget(choice: choice).flatMap { AudioDevices.name($0) } ?? "your usual mic"
    }

    /// Moves the input off Pocket Mic. Leaves it alone if someone picked another input meanwhile.
    static func release(choice: String?) {
        defer { UserDefaults.standard.removeObject(forKey: savedKey) }
        if let current = AudioDevices.defaultInput, !AudioDevices.isPocketMic(current) { return }
        guard let target = returnTarget(choice: choice) else { return }
        AudioDevices.setDefaultInput(target)
    }

    /// Call at launch: undo a switch a crash left behind. With switching on, Pocket Mic is never the
    /// input between dictations, so finding it there (an older version's leftover) is undone too.
    static func recover(choice: String?, switching: Bool) {
        let stuck = AudioDevices.defaultInput.map(AudioDevices.isPocketMic) ?? false
        if UserDefaults.standard.string(forKey: savedKey) != nil || (switching && stuck) {
            log.info("moving the default input off Pocket Mic, left there by a previous run")
            release(choice: choice)
        }
    }
}
