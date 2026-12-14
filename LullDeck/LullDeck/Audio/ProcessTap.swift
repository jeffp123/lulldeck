import AudioToolbox
import CoreAudio
import Foundation

nonisolated struct TapError: Error, CustomStringConvertible {
    let description: String

    static func check(_ status: OSStatus, _ what: String) throws {
        guard status == noErr else {
            throw TapError(description: "\(what) failed with OSStatus \(status)")
        }
    }
}

/// Taps one process's audio (or all system audio) with a Core Audio process tap (macOS 14.2+)
/// and streams it into a `SampleRing`. Steps follow REFERENCE.md section 3.
nonisolated final class ProcessTap: @unchecked Sendable {
    enum Source {
        /// Just this Core Audio process object (Soloist).
        case process(AudioObjectID)
        /// Everything the Mac plays, except LullDeck itself.
        case systemWide
    }

    let ring: SampleRing
    private(set) var sampleRate: Double = 48_000
    /// The output device the tap device was built around; if the default changes, restart.
    private(set) var outputDeviceUID: String?
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private let ioQueue = DispatchQueue(label: "LullDeck.tap.io", qos: .userInteractive)

    init(ring: SampleRing) {
        self.ring = ring
    }

    deinit {
        stop()
    }

    /// PID to Core Audio process object. Nil until the process has opened audio.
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

    func start(_ source: Source) throws {
        let description: CATapDescription
        switch source {
        case .process(let object):
            description = CATapDescription(stereoMixdownOfProcesses: [object])
        case .systemWide:
            let own = Self.audioProcessObject(for: getpid()).map { [$0] } ?? []
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: own)
        }
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true
        description.name = "LullDeck visualizer tap"
        try TapError.check(AudioHardwareCreateProcessTap(description, &tapID), "Creating the audio tap")

        do {
            let outputUID = try Self.defaultOutputDeviceUID()
            outputDeviceUID = outputUID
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
            try TapError.check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID),
                               "Creating the tap device")

            let format = try Self.tapFormat(tapID)
            guard format.mFormatID == kAudioFormatLinearPCM,
                  format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  format.mBitsPerChannel == 32 else {
                throw TapError(description: "Unexpected tap format")
            }
            sampleRate = format.mSampleRate

            // Capture only the ring: the IO block must not allocate, lock or touch anything else.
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
            }, "Setting up audio input")

            try TapError.check(AudioDeviceStart(aggregateID, ioProcID), "Starting the audio tap")
        } catch {
            stop()
            throw error
        }
    }

    /// Tears down in reverse order. Safe to call more than once.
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

    static func defaultOutputDeviceUID() throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        try TapError.check(
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID),
            "Finding the output device")

        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try TapError.check(AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid), "Reading the output device")
        guard let uid else { throw TapError(description: "The output device has no ID") }
        return uid.takeRetainedValue() as String
    }

    private static func tapFormat(_ tapID: AudioObjectID) throws -> AudioStreamBasicDescription {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try TapError.check(AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format), "Reading the tap format")
        return format
    }
}
