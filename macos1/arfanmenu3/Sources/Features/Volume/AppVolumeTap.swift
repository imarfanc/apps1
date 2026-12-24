import CoreAudio
import Foundation

/// One app's audio, taken from its own output and played back at a gain.
///
/// A Core Audio process tap with `.mutedWhenTapped` silences the app's normal
/// output and hands its mixed-down samples to a private aggregate device built
/// on the current output device. That device's IO callback copies the samples
/// to the output, multiplied by the gain. If ArfanMenu3 quits or crashes, the
/// system destroys the tap and the app is heard normally again.
///
/// Built and destroyed on the Engine's HAL queue: these calls can block for a
/// while when an audio device is reconfiguring.
@available(macOS 14.2, *)
final class AppVolumeTap: @unchecked Sendable {
    let plan: AppVolumePlan.Tap
    private var tapID = AudioObjectID(0)
    private var aggregateID = AudioObjectID(0)
    private var ioProc: AudioDeviceIOProcID?
    /// Written from the main thread, read once per callback on the IO thread.
    /// An aligned 32-bit float is written whole, so the worst a reader sees is
    /// the previous value for one buffer.
    private let gainSlot: UnsafeMutablePointer<Float>

    var gain: Float {
        get { gainSlot.pointee }
        set { gainSlot.pointee = min(max(newValue, 0), 1) }
    }

    enum Failure: Error {
        /// macOS refused the tap, which is what a missing System Audio
        /// Recording permission looks like.
        case tapRefused(OSStatus)
        case device(OSStatus)
    }

    init(plan: AppVolumePlan.Tap, gain: Float) throws {
        self.plan = plan
        gainSlot = .allocate(capacity: 1)
        gainSlot.initialize(to: min(max(gain, 0), 1))

        let description = CATapDescription(stereoMixdownOfProcesses: plan.processObjects.map { AudioObjectID($0) })
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.name = "ArfanMenu3 volume"
        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr, tapID != 0 else { tapID = 0; destroy(); throw Failure.tapRefused(status) }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "ArfanMenu3 volume",
            kAudioAggregateDeviceUIDKey: "io.github.imarfanc.arfanmenu3.volume." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: plan.outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: plan.outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr, aggregateID != 0 else { aggregateID = 0; destroy(); throw Failure.device(status) }

        let format = Self.tapFormat(tapID)
        let slot = gainSlot
        let channels = Int(max(format.mChannelsPerFrame, 1))
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        status = AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregateID, nil) { _, input, _, output, _ in
            AppVolumeTap.render(input: input, output: output, gain: slot.pointee,
                                tapChannels: channels, interleaved: interleaved)
        }
        guard status == noErr, ioProc != nil else { ioProc = nil; destroy(); throw Failure.device(status) }
        status = AudioDeviceStart(aggregateID, ioProc)
        guard status == noErr else { destroy(); throw Failure.device(status) }
    }

    /// Stops the callback before anything it reads goes away. Safe to call
    /// twice; the second call finds nothing left.
    func destroy() {
        if aggregateID != 0, let ioProc {
            AudioDeviceStop(aggregateID, ioProc)
            AudioDeviceDestroyIOProcID(aggregateID, ioProc)
        }
        ioProc = nil
        if aggregateID != 0 { AudioHardwareDestroyAggregateDevice(aggregateID); aggregateID = 0 }
        if tapID != 0 { AudioHardwareDestroyProcessTap(tapID); tapID = 0 }
    }

    deinit {
        destroy()
        gainSlot.deinitialize(count: 1)
        gainSlot.deallocate()
    }

    private static func tapFormat(_ tap: AudioObjectID) -> AudioStreamBasicDescription {
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        if AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format) != noErr || format.mChannelsPerFrame == 0 {
            // A stereo mixdown is what the tap was asked for.
            format.mChannelsPerFrame = 2
        }
        return format
    }

    // MARK: Real-time render

    /// Runs on the audio IO thread: no allocation, no locks, no Swift arrays.
    /// The tap's samples are the aggregate's last input stream (after any input
    /// the output device itself has); every output channel takes the tap
    /// channel at the same position, wrapping, so stereo fills a stereo or a
    /// multichannel output alike. Whatever the source cannot fill is silence.
    static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>,
                       gain: Float, tapChannels: Int, interleaved: Bool) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        let sampleSize = MemoryLayout<Float>.size

        // Where the tap's channels are: one interleaved buffer, or one buffer per channel.
        let interleavedSource: Int = {
            guard interleaved else { return -1 }
            var index = inputs.count - 1
            while index >= 0 {
                if Int(inputs[index].mNumberChannels) == tapChannels, inputs[index].mData != nil { return index }
                index -= 1
            }
            return -1
        }()
        let firstChannelBuffer = !interleaved && inputs.count >= tapChannels ? inputs.count - tapChannels : -1

        func sample(frame: Int, channel: Int) -> Float? {
            if interleavedSource >= 0 {
                let buffer = inputs[interleavedSource]
                guard let data = buffer.mData, (frame + 1) * tapChannels * sampleSize <= Int(buffer.mDataByteSize) else { return nil }
                return data.assumingMemoryBound(to: Float.self)[frame * tapChannels + channel]
            }
            guard firstChannelBuffer >= 0 else { return nil }
            let buffer = inputs[firstChannelBuffer + channel]
            guard let data = buffer.mData, (frame + 1) * sampleSize <= Int(buffer.mDataByteSize) else { return nil }
            return data.assumingMemoryBound(to: Float.self)[frame]
        }

        var outputChannel = 0
        for index in 0..<outputs.count {
            let buffer = outputs[index]
            let channels = Int(max(buffer.mNumberChannels, 1))
            defer { outputChannel += channels }
            guard let data = buffer.mData else { continue }
            let destination = data.assumingMemoryBound(to: Float.self)
            let frames = Int(buffer.mDataByteSize) / (channels * sampleSize)
            for frame in 0..<frames {
                for channel in 0..<channels {
                    let value = sample(frame: frame, channel: (outputChannel + channel) % tapChannels) ?? 0
                    destination[frame * channels + channel] = value * gain
                }
            }
        }
    }
}
