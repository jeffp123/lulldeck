// Phase 0 spike, kept as a debugging tool. Not app code: the app gets its own, tested versions.

import AudioToolbox
import CoreAudio
import Foundation

struct TapError: Error, CustomStringConvertible {
    let description: String

    static func check(_ status: OSStatus, _ what: String) throws {
        guard status == noErr else {
            throw TapError(description: "\(what) failed with OSStatus \(status) (\(fourCC(status)))")
        }
    }

    private static func fourCC(_ status: OSStatus) -> String {
        let value = UInt32(bitPattern: status)
        let bytes = [24, 16, 8, 0].map { UInt8((value >> UInt32($0)) & 0xFF) }
        guard bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) else { return "-" }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Taps one process's audio output with a Core Audio process tap (macOS 14.2+)
/// and streams it into a `SampleRing`. Steps follow REFERENCE.md section 3.
final class ProcessTap {
    let ring = SampleRing(capacityFrames: 96_000)
    private(set) var format = AudioStreamBasicDescription()
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private let ioQueue = DispatchQueue(label: "LullDeck.tap.io", qos: .userInteractive)

    /// Step 1: PID to Core Audio process object. Returns nil until the process has opened audio.
    static func audioProcessObject(for pid: pid_t) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var qualifier = pid
        var objectID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address,
            UInt32(MemoryLayout<pid_t>.size), &qualifier, &size, &objectID)
        guard status == noErr, objectID != kAudioObjectUnknown else { return nil }
        return objectID
    }

    /// Steps 2 to 4: create the tap, a private aggregate device that reads it, and start IO.
    func start(processObject: AudioObjectID) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: [processObject])
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true
        description.name = "LullDeck visualizer tap"
        try TapError.check(AudioHardwareCreateProcessTap(description, &tapID), "AudioHardwareCreateProcessTap")

        let outputUID = try Self.defaultOutputDeviceUID()
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "LullDeck Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        try TapError.check(
            AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID),
            "AudioHardwareCreateAggregateDevice")

        format = try Self.tapFormat(tapID)
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32 else {
            throw TapError(description: "Unexpected tap format: \(format)")
        }

        // Capture only the ring, never self: the IO block must not touch anything else.
        let ring = self.ring
        try TapError.check(AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, ioQueue) { _, inputData, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
            if buffers.count == 1 {
                let buffer = buffers[0]
                guard let data = buffer.mData, buffer.mNumberChannels > 0 else { return }
                let channels = Int(buffer.mNumberChannels)
                let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
                ring.writeInterleaved(data.assumingMemoryBound(to: Float.self), frames: frames, channels: channels)
            } else if buffers.count >= 2, let left = buffers[0].mData {
                let frames = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
                ring.writePlanar(
                    left: left.assumingMemoryBound(to: Float.self),
                    right: buffers[1].mData.map { UnsafePointer($0.assumingMemoryBound(to: Float.self)) },
                    frames: frames)
            }
        }, "AudioDeviceCreateIOProcIDWithBlock")

        try TapError.check(AudioDeviceStart(aggregateID, ioProcID), "AudioDeviceStart")
    }

    /// Step 5: tear down in reverse order.
    func stop() {
        if aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, ioProcID)
            if let ioProcID { AudioDeviceDestroyIOProcID(aggregateID, ioProcID) }
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
            ioProcID = nil
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private static func defaultOutputDeviceUID() throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        try TapError.check(
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID),
            "Default system output device")

        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try TapError.check(AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid), "Output device UID")
        guard let uid else { throw TapError(description: "Output device has no UID") }
        return uid.takeRetainedValue() as String
    }

    private static func tapFormat(_ tapID: AudioObjectID) throws -> AudioStreamBasicDescription {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try TapError.check(AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format), "kAudioTapPropertyFormat")
        return format
    }
}
