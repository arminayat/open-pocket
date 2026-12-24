import AudioToolbox
import CoreAudio
import Foundation

/// Where a `SoundQueue` is played.
protocol SoundOutput: AnyObject {
    func start() throws
    func stop()
}

/// Plays into one device and never touches the speakers. `AVAudioEngine` can't do that: it begins on the Mac's speakers, and
/// when it is moved to Pocket Mic macOS may stop it a moment later, without an error. It also asks for the microphone.
final class DeviceOutput: SoundOutput {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "The sound couldn’t go to Pocket Mic (\(status))." }
    }

    private let device: AudioDeviceID
    private let rate: Double
    private let queue: SoundQueue
    private var unit: AudioUnit?

    /// `rate` is the queue's. The unit itself converts to what the device uses.
    init(device: AudioDeviceID, rate: Double, queue: SoundQueue) {
        (self.device, self.rate, self.queue) = (device, rate, queue)
    }

    deinit { stop() }

    func start() throws {
        guard unit == nil else { return }
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else { throw Failure(status: kAudioUnitErr_InvalidElement) }
        var new: AudioUnit?
        try Self.check(AudioComponentInstanceNew(component, &new))
        guard let new else { throw Failure(status: kAudioUnitErr_FailedInitialization) }
        unit = new
        do {
            var device = device
            try Self.set(new, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, &device)
            var format = AudioStreamBasicDescription(
                mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
                mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
            try Self.set(new, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, &format)
            var callback = AURenderCallbackStruct(inputProc: Self.render, inputProcRefCon: Unmanaged.passUnretained(queue).toOpaque())
            try Self.set(new, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, &callback)
            try Self.check(AudioUnitInitialize(new))
            try Self.check(AudioOutputUnitStart(new))
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        guard let unit else { return }
        self.unit = nil
        // Disposing waits for the device's thread, so the queue isn't used after this.
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
    }

    /// On the device's own thread.
    private static let render: AURenderCallback = { queue, _, _, _, _, buffers in
        guard let buffers = UnsafeMutableAudioBufferListPointer(buffers), let first = buffers.first,
              let samples = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
        Unmanaged<SoundQueue>.fromOpaque(queue).takeUnretainedValue()
            .take(into: UnsafeMutableBufferPointer(start: samples, count: Int(first.mDataByteSize) / 4))
        for other in buffers.dropFirst() { other.mData?.copyMemory(from: samples, byteCount: Int(min(first.mDataByteSize, other.mDataByteSize))) }
        return noErr
    }

    private static func set<Value>(_ unit: AudioUnit, _ property: AudioUnitPropertyID, _ scope: AudioUnitScope, _ value: inout Value) throws {
        try check(withUnsafeBytes(of: &value) { AudioUnitSetProperty(unit, property, scope, 0, $0.baseAddress, UInt32($0.count)) })
    }

    private static func check(_ status: OSStatus) throws { if status != noErr { throw Failure(status: status) } }
}
