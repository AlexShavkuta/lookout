import AudioToolbox
import CoreAudio
import Foundation
import LookoutCore

/// Reads the audio facts the voice gate needs from CoreAudio. Needs no permission:
/// "is the microphone running somewhere" is device state, not a recording.
enum AudioMonitor {
    static func current() -> AudioState {
        let output = defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        let input = defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        var state = AudioState()
        if let output {
            state.outputName = name(of: output) ?? "Unknown output"
            state.outputIsHeadphones = isHeadphones(output)
            state.volume = volume(of: output)
            state.muted = isMuted(output)
        }
        if let input { state.micInUse = isRunningSomewhere(input) }
        return state
    }

    // MARK: CoreAudio helpers

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private static func get<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var addr = addr
        guard AudioObjectHasProperty(object, &addr) else { return nil }
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        let id: AudioDeviceID? = get(AudioObjectID(kAudioObjectSystemObject), address(selector), AudioDeviceID(0))
        return id == 0 ? nil : id
    }

    private static func name(of device: AudioDeviceID) -> String? {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }

    private static func isHeadphones(_ device: AudioDeviceID) -> Bool {
        let transport: UInt32 = get(device, address(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return true
        case kAudioDeviceTransportTypeBuiltIn:
            // Built-in output reports whether the headphone jack or the speakers are active.
            let source: UInt32? = get(device, address(kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput), UInt32(0))
            return source == fourCC("hdpn")
        case kAudioDeviceTransportTypeUSB:
            // Most USB audio on a desk is a headset; display/USB speakers are the exception.
            let n = (name(of: device) ?? "").lowercased()
            return n.contains("head") || n.contains("buds") || n.contains("airpods")
        default:
            return false
        }
    }

    private static func volume(of device: AudioDeviceID) -> Float? {
        let scope = kAudioDevicePropertyScopeOutput
        if let v: Float32 = get(device, address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: scope), Float32(0)) {
            return v
        }
        if let v: Float32 = get(device, address(kAudioDevicePropertyVolumeScalar, scope: scope), Float32(0)) { return v }
        // Some devices only expose per-channel volume.
        let left: Float32? = get(device, address(kAudioDevicePropertyVolumeScalar, scope: scope, element: 1), Float32(0))
        let right: Float32? = get(device, address(kAudioDevicePropertyVolumeScalar, scope: scope, element: 2), Float32(0))
        if let left, let right { return max(left, right) }
        return left ?? right
    }

    private static func isMuted(_ device: AudioDeviceID) -> Bool {
        let muted: UInt32? = get(device, address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput), UInt32(0))
        return (muted ?? 0) != 0
    }

    private static func isRunningSomewhere(_ device: AudioDeviceID) -> Bool {
        let running: UInt32? = get(device, address(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(0))
        return (running ?? 0) != 0
    }

    private static func fourCC(_ s: String) -> UInt32 {
        s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}
