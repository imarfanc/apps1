import AppKit
import CoreAudio
import Darwin

/// Reads hardware state on demand; these values are never stored as preferences.
enum SystemControls {
    struct Snapshot: Codable, Equatable {
        var brightness: Int?
        var volume: Int?
    }

    private typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32
    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getBrightness: GetBrightness? = displayServices.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetBrightness.self) }
    private static let setBrightness: SetBrightness? = displayServices.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetBrightness.self) }

    private static func outputDevice() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else { return nil }
        return device
    }

    private static func volumeAddress(_ element: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
    }

    private static func volumeLevels(_ device: AudioObjectID) -> [(AudioObjectPropertyElement, Float)] {
        var levels: [(AudioObjectPropertyElement, Float)] = []
        // Prefer the main control, otherwise preserve the stereo channel balance.
        for element: AudioObjectPropertyElement in [0, 1, 2] {
            var address = volumeAddress(element)
            var writable: DarwinBoolean = false
            var value: Float = 0
            var size = UInt32(MemoryLayout<Float>.size)
            if AudioObjectIsPropertySettable(device, &address, &writable) == noErr, writable.boolValue,
               AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr {
                levels.append((element, value))
                if element == 0 { break }
            }
        }
        return levels
    }

    static func snapshot() -> Snapshot {
        var brightness: Int?
        var value: Float = 0
        if setBrightness != nil, getBrightness?(CGMainDisplayID(), &value) == 0 {
            brightness = Int((value * 100).rounded())
        }
        let levels = outputDevice().map { volumeLevels($0) } ?? []
        let volume = levels.map { $0.1 }.max().map { Int(($0 * 100).rounded()) }
        return Snapshot(brightness: brightness, volume: volume)
    }

    static func set(kind: String, value: Int) throws {
        let level = Float(value) / 100
        let status: Int32
        if kind == "brightness" {
            status = setBrightness?(CGMainDisplayID(), level) ?? -1
        } else if let device = outputDevice() {
            let levels = volumeLevels(device)
            let peak = levels.map { $0.1 }.max() ?? 0
            var result: Int32 = levels.isEmpty ? -1 : noErr
            for (element, current) in levels {
                var address = volumeAddress(element)
                var scalar = peak > 0 ? level * current / peak : level
                let code = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &scalar)
                if code != noErr { result = code }
            }
            status = result
            if status == noErr {
                var muteAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
                var mute: UInt32 = value == 0 ? 1 : 0
                _ = AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &mute)
            }
        } else { status = -1 }
        guard status == noErr else {
            throw NSError(domain: "SystemControls", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "This device could not change \(kind)."])
        }
    }
}
