import AppKit
import Combine
import CoreAudio
import Darwin

/// A row represents a Core Audio client application, including its browser/helper processes.
struct SystemAudioApp: Identifiable {
    let id: String
    let name: String
    let icon: NSImage?
    let processIDs: [pid_t]
    var volume: Double
    var muted: Bool { isControlled && volume == 0 }
    var isControlled: Bool
    var canAdjust: Bool

    init(id: String, name: String, icon: NSImage?, processIDs: [pid_t], volume: Double, isControlled: Bool, canAdjust: Bool? = nil) {
        self.id = id; self.name = name; self.icon = icon; self.processIDs = processIDs
        self.isControlled = isControlled
        self.canAdjust = canAdjust ?? isControlled
        // The stored desired gain remains in the controller for retry. An unavailable row
        // represents restored original playback, with no applied mixer attenuation or mute.
        self.volume = isControlled ? AudioMixerDSP.clamp(volume) : 1
    }
}

struct MixerOutput: Identifiable {
    let id: String
    let name: String
    let object: AudioObjectID
    let formats: [AudioStreamBasicDescription]
}

/// Public API for the Dashboard. Init is inert. Call start() only from an explicit user action;
/// it may display macOS's System Audio Recording permission prompt. Host Info.plist must contain
/// NSAudioCaptureUsageDescription. No audio is saved, transmitted, or inspected for content.
/// refresh() is inert while stopped. Its default explicitly retries failed routes after permission
/// or device recovery; timer refreshes pass forceRetry:false to avoid repeated capture requests.
/// Volume and output choices apply for this session. Gains above unity are peak-clamped.
/// stop() releases every tap, restoring native playback. No default device is changed.
/// macOS 14.2 is required. Protected/exclusive audio and unsupported device formats may be unavailable.
@MainActor
final class SystemAudioMixer: ObservableObject {
    @Published private(set) var apps: [SystemAudioApp] = []
    @Published private(set) var isRunning = false
    @Published private(set) var status = "Enable App Volume to control applications playing audio."
    @Published private(set) var errorMessage: String?
    @Published private(set) var outputName: String?
    @Published private(set) var outputs: [MixerOutput] = []
    @Published private(set) var selectedOutputs: [String: String] = [:]
    static var isSupported: Bool { if #available(macOS 14.2, *) { return true }; return false }

    private var engine: AnyObject?
    private var timer: Timer?
    private var gains: [String: Double] = [:]
    private var levelsBeforeMute: [String: Double] = [:]

    func start() {
        guard !isRunning else { refresh(); return }
        guard #available(macOS 14.2, *) else {
            errorMessage = "App Volume requires macOS 14.2 or later."
            return
        }
        // Merely opening Settings or creating this object never asks for capture permission.
        engine = NativeAudioMixerEngine()
        isRunning = true
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(forceRetry: false) }
        }
    }

    func refresh(forceRetry: Bool = true) {
        guard isRunning, #available(macOS 14.2, *), let engine = engine as? NativeAudioMixerEngine else { return }
        do {
            let result = try engine.refresh(gains: gains, selections: selectedOutputs, forceRetry: forceRetry)
            apps = result.rows
            outputName = result.outputName
            outputs = result.outputs
            errorMessage = result.errors.isEmpty ? nil : result.errors.joined(separator: "\n")
            status = apps.isEmpty ? "Play audio in an application to see it here." : "App Volume is on · audio stays on this Mac."
        } catch {
            // A missing/disconnected device cannot leave clients muted behind a stale route.
            engine.stop()
            apps = []
            outputName = nil
            outputs = []
            errorMessage = error.localizedDescription
            status = "App Volume is waiting for an available audio output."
        }
    }

    func setVolume(id: String, value: Double) {
        guard isRunning, let index = apps.firstIndex(where: { $0.id == id }),
              apps[index].canAdjust || value == 1 else { return }
        guard #available(macOS 14.2, *), let engine = engine as? NativeAudioMixerEngine else { return }
        let level = AudioMixerDSP.clamp(value)
        gains[id] = level
        if level > 0 { levelsBeforeMute[id] = level }
        if AudioMixerDSP.needsRoute(level, usesDifferentOutput: selectedOutputs[id] != nil), engine.setVolume(id: id, value: level) {
            apps[index].volume = level
        } else {
            refresh(forceRetry: false)
        }
    }

    func toggleMute(id: String) {
        guard let app = apps.first(where: { $0.id == id }) else { return }
        setVolume(id: id, value: app.muted ? levelsBeforeMute[id] ?? 1 : 0)
    }

    func setOutput(id: String, uid: String) {
        guard isRunning, apps.contains(where: { $0.id == id }), uid.isEmpty || outputs.contains(where: { $0.id == uid }) else { return }
        selectedOutputs[id] = uid.isEmpty ? nil : uid
        refresh(forceRetry: false)
    }

    func canReset(id: String) -> Bool { AudioMixerDSP.needsRoute(gains[id] ?? 1) }

    func stop() {
        timer?.invalidate(); timer = nil
        if #available(macOS 14.2, *), let engine = engine as? NativeAudioMixerEngine { engine.stop() }
        engine = nil
        isRunning = false
        apps = []
        outputName = nil
        outputs = []
        status = "App Volume is off · original application audio restored."
        errorMessage = nil
    }

    deinit { timer?.invalidate() } // Engine deinit independently tears down all native resources.
}

// These primitives are intentionally independent of Core Audio discovery and permission.
enum AudioMixerDSP {
    static let maximumGain = 2.0
    static func needsRoute(_ gain: Double, usesDifferentOutput: Bool = false) -> Bool {
        clamp(gain) != 1 || usesDifferentOutput
    }

    @inline(__always)
    static func scaledSample(_ sample: Float, gain: Float) -> Float {
        guard sample.isFinite else { return 0 }
        return min(1, max(-1, sample * gain))
    }

    static func clamp(_ value: Double) -> Double { value.isFinite ? min(maximumGain, max(0, value)) : 1 }

    /// Allocation/lock-free Float32 PCM passthrough. Channels can span planar or interleaved buffers.
    /// Only the stereo tap (after hardware input channels) is read. Microphone buffers are skipped.
    /// Short input tails, missing source data and unused surround output channels are zero-filled.
    @inline(__always)
    static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, inputChannelOffset: Int, gain: Float) -> Bool {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        var inputChannels = 0
        for buffer in inputs { inputChannels += Int(buffer.mNumberChannels) }
        var outputChannels = 0
        for buffer in outputs {
            outputChannels += Int(buffer.mNumberChannels)
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
        guard inputChannelOffset >= 0, inputChannels >= inputChannelOffset + 2, outputChannels > 0 else { return false }
        for buffer in outputs {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, Int(buffer.mDataByteSize) % (channels * 4) == 0 else { return false }
        }
        var left: AudioBuffer?, right: AudioBuffer?
        var leftChannel = 0, rightChannel = 0, channelStart = 0
        for buffer in inputs {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, Int(buffer.mDataByteSize) % (channels * MemoryLayout<Float>.size) == 0 else { return false }
            if inputChannelOffset >= channelStart && inputChannelOffset < channelStart + channels {
                left = buffer; leftChannel = inputChannelOffset - channelStart
            }
            if inputChannelOffset + 1 >= channelStart && inputChannelOffset + 1 < channelStart + channels {
                right = buffer; rightChannel = inputChannelOffset + 1 - channelStart
            }
            channelStart += channels
        }
        guard let left, let right else { return false }
        let leftFrames = Int(left.mDataByteSize) / (Int(left.mNumberChannels) * 4)
        let rightFrames = Int(right.mDataByteSize) / (Int(right.mNumberChannels) * 4)
        let frames = min(leftFrames, rightFrames)
        // nil data is valid for a silent/inactive stream; output has already been cleared.
        guard let leftData = left.mData?.assumingMemoryBound(to: Float.self), let rightData = right.mData?.assumingMemoryBound(to: Float.self) else { return true }
        var destinationChannel = 0
        for buffer in outputs {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, Int(buffer.mDataByteSize) % (channels * 4) == 0 else { return false }
            guard let target = buffer.mData?.assumingMemoryBound(to: Float.self) else { destinationChannel += channels; continue }
            let count = min(frames, Int(buffer.mDataByteSize) / (channels * 4))
            for localChannel in 0..<channels {
                let logicalChannel = destinationChannel + localChannel
                guard logicalChannel < 2 else { continue }
                for frame in 0..<count {
                    let l = leftData[frame * Int(left.mNumberChannels) + leftChannel]
                    let r = rightData[frame * Int(right.mNumberChannels) + rightChannel]
                    let sample = outputChannels == 1 ? (l + r) * 0.5 : (logicalChannel == 0 ? l : r)
                    target[frame * channels + localChannel] = scaledSample(sample, gain: gain)
                }
            }
            destinationChannel += channels
        }
        return true
    }
}

enum AudioMixerGrouping {
    struct Process {
        let objectID: AudioObjectID
        let pid: pid_t
        let bundleID: String
        let ownerBundleID: String?
        let name: String
    }
    struct Group {
        let id: String
        let name: String
        let processIDs: [pid_t]
        let objectIDs: [AudioObjectID]
    }
    static func group(_ processes: [Process]) -> [Group] {
        let groups = Dictionary(grouping: processes) { process in
            process.ownerBundleID.flatMap { $0.isEmpty ? nil : $0 } ?? "pid:\(process.pid)"
        }
        return groups.map { key, processes in
            Group(id: key, name: processes[0].name, processIDs: Array(Set(processes.map(\.pid))).sorted(), objectIDs: Array(Set(processes.map(\.objectID))).sorted())
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Failed capture attempts remain quiet during polling. Explicit Refresh or a changed route
/// signature permits recovery without requiring a full stop/start or repeated system prompts.
struct AudioMixerRetryGate {
    private var failedSignatures: [String: String] = [:]
    mutating func beginRefresh(forceRetry: Bool, liveIDs: Set<String>) {
        if forceRetry { failedSignatures.removeAll() }
        else { failedSignatures = failedSignatures.filter { liveIDs.contains($0.key) } }
    }
    func shouldAttempt(id: String, signature: String) -> Bool { failedSignatures[id] != signature }
    mutating func recordFailure(id: String, signature: String) { failedSignatures[id] = signature }
    mutating func remove(_ id: String) { failedSignatures[id] = nil }
    mutating func reset() { failedSignatures.removeAll() }
}

/// Ownership ledger: attempt every release even when an earlier native cleanup fails. Successful
/// releases are idempotent; failures retain ownership for retry. Destroying a tap restores playback.
final class AudioMixerResourceLease {
    enum Action: String { case stop, destroyIOProc, destroyAggregate, destroyTap }
    var tapID: AudioObjectID = 0
    var aggregateID: AudioObjectID = 0
    var hasIOProc = false
    var started = false
    var isEmpty: Bool { tapID == 0 && aggregateID == 0 && !hasIOProc && !started }
    func release(using perform: (Action) -> OSStatus) -> [OSStatus] {
        var errors: [OSStatus] = []
        if started {
            let result = perform(.stop)
            if result == noErr { started = false } else { errors.append(result) }
        }
        if hasIOProc {
            let result = perform(.destroyIOProc)
            if result == noErr { hasIOProc = false; started = false } else { errors.append(result) }
        }
        if aggregateID != 0 {
            let result = perform(.destroyAggregate)
            if result == noErr { aggregateID = 0; hasIOProc = false; started = false } else { errors.append(result) }
        }
        if tapID != 0 {
            let result = perform(.destroyTap)
            if result == noErr { tapID = 0 } else { errors.append(result) }
        }
        return errors
    }
}

private struct AudioMixerError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    static func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else { throw AudioMixerError(message: "\(operation) failed (Core Audio \(status)). Check System Settings → Privacy & Security → Screen & System Audio Recording.") }
    }
}

private enum AudioMixerHAL {
    static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, initial: T, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) throws -> T {
        var property = address(selector, scope)
        var result = initial
        var size = UInt32(MemoryLayout<T>.size)
        try AudioMixerError.check(AudioObjectGetPropertyData(object, &property, 0, nil, &size, &result), "Reading audio state")
        return result
    }
    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        let result: Unmanaged<CFString>? = try read(object, selector, initial: Optional<Unmanaged<CFString>>.none)
        return result?.takeRetainedValue() as String? ?? ""
    }
    static func list(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) throws -> [AudioObjectID] {
        var property = address(selector, scope)
        var size: UInt32 = 0
        try AudioMixerError.check(AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size), "Listing audio clients")
        guard size > 0 else { return [] }
        var values = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        try values.withUnsafeMutableBytes { bytes in
            try AudioMixerError.check(AudioObjectGetPropertyData(object, &property, 0, nil, &size, bytes.baseAddress!), "Listing audio clients")
        }
        return Array(values.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
    static func formats(_ device: AudioObjectID, scope: AudioObjectPropertyScope) throws -> [AudioStreamBasicDescription] {
        try list(device, kAudioDevicePropertyStreams, scope: scope).map { try read($0, kAudioStreamPropertyVirtualFormat, initial: AudioStreamBasicDescription()) }
    }
    static func floatPCM(_ format: AudioStreamBasicDescription) -> Bool {
        format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0 && format.mBitsPerChannel == 32 && format.mChannelsPerFrame > 0 && format.mSampleRate > 0 && format.mBytesPerFrame == (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0 ? format.mChannelsPerFrame * 4 : 4)
    }
    static func fingerprint(_ formats: [AudioStreamBasicDescription]) -> String {
        formats.map { "\($0.mSampleRate):\($0.mFormatID):\($0.mFormatFlags):\($0.mBytesPerFrame):\($0.mChannelsPerFrame):\($0.mBitsPerChannel)" }.joined(separator: ";")
    }
}

// OSAtomic is deprecated but public and available on the macOS 14.2 deployment target. It keeps
// gain/fault transfer lock-free without requiring macOS 15's Synchronization.Atomic. No locks,
// allocation, dispatch, logging, actor hops or HAL/property calls occur in the render callback.
private final class AudioMixerRenderState {
    private let gainBits = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private let fault = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    let inputChannelOffset: Int
    init(gain: Double, inputChannelOffset: Int) {
        gainBits.initialize(to: Int32(bitPattern: Float(AudioMixerDSP.clamp(gain)).bitPattern))
        fault.initialize(to: 0)
        self.inputChannelOffset = inputChannelOffset
    }
    deinit { gainBits.deinitialize(count: 1); gainBits.deallocate(); fault.deinitialize(count: 1); fault.deallocate() }
    func setGain(_ value: Double) {
        let bits = Int32(bitPattern: Float(AudioMixerDSP.clamp(value)).bitPattern)
        var current = OSAtomicAdd32Barrier(0, gainBits)
        while !OSAtomicCompareAndSwap32Barrier(current, bits, gainBits) { current = OSAtomicAdd32Barrier(0, gainBits) }
    }
    var hasFault: Bool { OSAtomicAdd32Barrier(0, fault) != 0 }
    func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let gain = Float(bitPattern: UInt32(bitPattern: OSAtomicAdd32Barrier(0, gainBits)))
        if !AudioMixerDSP.render(input: input, output: output, inputChannelOffset: inputChannelOffset, gain: gain) {
            _ = OSAtomicCompareAndSwap32Barrier(0, 1, fault)
        }
    }
}

@available(macOS 14.2, *)
private final class AudioMixerRoute {
    let groupID: String
    let processObjects: [AudioObjectID]
    let outputID: AudioObjectID
    let outputSignature: String
    let resources = AudioMixerResourceLease()
    private var ioProc: AudioDeviceIOProcID?
    private var renderState: AudioMixerRenderState?
    private var inputSignature = ""
    private var tapSignature = ""
    private var aggregateOutputSignature = ""
    private var invalidated = false
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    init(group: AudioMixerGrouping.Group, output: AudioObjectID, outputUID: String, outputFormats: [AudioStreamBasicDescription], gain: Double) throws {
        groupID = group.id; processObjects = group.objectIDs; outputID = output
        outputSignature = AudioMixerHAL.fingerprint(outputFormats)
        do {
            let description = CATapDescription(stereoMixdownOfProcesses: group.objectIDs)
            description.name = "Petbitty · \(group.name)"
            description.isPrivate = true
            description.muteBehavior = .mutedWhenTapped
            try AudioMixerError.check(AudioHardwareCreateProcessTap(description, &resources.tapID), "Creating application audio tap")
            let tapFormat = try AudioMixerHAL.read(resources.tapID, kAudioTapPropertyFormat, initial: AudioStreamBasicDescription())
            guard AudioMixerHAL.floatPCM(tapFormat), tapFormat.mChannelsPerFrame == 2 else { throw AudioMixerError(message: "\(group.name): this application audio format is not supported.") }
            tapSignature = AudioMixerHAL.fingerprint([tapFormat])
            let tapUID = try AudioMixerHAL.string(resources.tapID, kAudioTapPropertyUID)
            let configuration: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Petbitty · \(group.name)",
                kAudioAggregateDeviceUIDKey: "org.petbitty.mixer.\(UUID().uuidString)",
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: true]],
                kAudioAggregateDeviceTapAutoStartKey: true
            ]
            try AudioMixerError.check(AudioHardwareCreateAggregateDevice(configuration as CFDictionary, &resources.aggregateID), "Creating application output route")
            let inputFormats = try AudioMixerHAL.formats(resources.aggregateID, scope: kAudioObjectPropertyScopeInput)
            let aggregateOutputs = try AudioMixerHAL.formats(resources.aggregateID, scope: kAudioObjectPropertyScopeOutput)
            let hardwareInputs = try AudioMixerHAL.formats(output, scope: kAudioObjectPropertyScopeInput)
            let inputOffset = hardwareInputs.reduce(0) { $0 + Int($1.mChannelsPerFrame) }
            guard inputFormats.allSatisfy(AudioMixerHAL.floatPCM), !aggregateOutputs.isEmpty, aggregateOutputs.allSatisfy(AudioMixerHAL.floatPCM), inputFormats.reduce(0, { $0 + Int($1.mChannelsPerFrame) }) == inputOffset + 2,
                  inputFormats.allSatisfy({ $0.mSampleRate == aggregateOutputs[0].mSampleRate }) else {
                throw AudioMixerError(message: "\(group.name): the selected output's PCM layout is not supported. Original audio has been restored.")
            }
            inputSignature = AudioMixerHAL.fingerprint(inputFormats)
            aggregateOutputSignature = AudioMixerHAL.fingerprint(aggregateOutputs)
            let state = AudioMixerRenderState(gain: gain, inputChannelOffset: inputOffset)
            renderState = state
            // Core Audio retains this block/state until IOProc destruction, including failed teardown.
            try AudioMixerError.check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, resources.aggregateID, nil) { _, input, _, output, _ in
                state.render(input: input, output: output)
            }, "Preparing application audio output")
            resources.hasIOProc = true
            // Aggregating an output device can also expose its physical microphone inputs.
            // Explicitly disable those streams before start; leave only the appended tap enabled.
            try disableHardwareInputs(streamCount: inputFormats.count, hardwareStreamCount: hardwareInputs.count)
            // Format/device changes invalidate on the main queue, outside the realtime callback.
            try listen(resources.tapID, kAudioTapPropertyFormat)
            try listen(resources.aggregateID, kAudioDevicePropertyStreams)
            for stream in try AudioMixerHAL.list(resources.aggregateID, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput) + AudioMixerHAL.list(resources.aggregateID, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput) {
                try listen(stream, kAudioStreamPropertyVirtualFormat)
            }
            try AudioMixerError.check(AudioDeviceStart(resources.aggregateID, ioProc), "Starting App Volume")
            resources.started = true
        } catch {
            close()
            throw error
        }
    }

    private func disableHardwareInputs(streamCount: Int, hardwareStreamCount: Int) throws {
        guard let ioProc, streamCount > hardwareStreamCount else { throw AudioMixerError(message: "The application tap input stream is unavailable.") }
        let size = MemoryLayout<AudioHardwareIOProcStreamUsage>.size + (streamCount - 1) * MemoryLayout<UInt32>.size
        let memory = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { memory.deallocate() }
        memory.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        let usage = memory.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
        usage.pointee.mIOProc = unsafeBitCast(ioProc, to: UnsafeMutableRawPointer.self)
        usage.pointee.mNumberStreams = UInt32(streamCount)
        let flags = memory.advanced(by: MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!).assumingMemoryBound(to: UInt32.self)
        for index in 0..<streamCount { flags[index] = index < hardwareStreamCount ? 0 : 1 }
        var address = AudioMixerHAL.address(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput)
        try AudioMixerError.check(AudioObjectSetPropertyData(resources.aggregateID, &address, 0, nil, UInt32(size), memory), "Disabling physical audio inputs")
    }

    private func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws {
        var address = AudioMixerHAL.address(selector)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            guard !self.isValid() else { return }
            self.invalidated = true
            self.close() // immediately stop reading the tap, restoring normal application audio.
        }
        try AudioMixerError.check(AudioObjectAddPropertyListenerBlock(object, &address, .main, block), "Watching audio format changes")
        listeners.append((object, address, block))
    }

    func setGain(_ value: Double) { renderState?.setGain(value) }
    func isValid() -> Bool {
        guard !invalidated, renderState?.hasFault == false, resources.started,
              let tap = try? AudioMixerHAL.read(resources.tapID, kAudioTapPropertyFormat, initial: AudioStreamBasicDescription()),
              let input = try? AudioMixerHAL.formats(resources.aggregateID, scope: kAudioObjectPropertyScopeInput),
              let output = try? AudioMixerHAL.formats(resources.aggregateID, scope: kAudioObjectPropertyScopeOutput) else { return false }
        return AudioMixerHAL.fingerprint([tap]) == tapSignature && AudioMixerHAL.fingerprint(input) == inputSignature && AudioMixerHAL.fingerprint(output) == aggregateOutputSignature
    }

    func close() {
        for (object, var address, block) in listeners { AudioObjectRemovePropertyListenerBlock(object, &address, .main, block) }
        listeners.removeAll()
        _ = resources.release { action in
            switch action {
            case .stop: return AudioDeviceStop(resources.aggregateID, ioProc)
            case .destroyIOProc:
                guard let ioProc else { return noErr }
                return AudioDeviceDestroyIOProcID(resources.aggregateID, ioProc)
            case .destroyAggregate: return AudioHardwareDestroyAggregateDevice(resources.aggregateID)
            case .destroyTap:
                // Even if a HAL destroy temporarily fails, explicitly return the source to unmuted.
                if let object: Unmanaged<CATapDescription> = try? AudioMixerHAL.read(resources.tapID, kAudioTapPropertyDescription, initial: Optional<Unmanaged<CATapDescription>>.none) {
                    let description = object.takeRetainedValue()
                    description.muteBehavior = .unmuted
                    var address = AudioMixerHAL.address(kAudioTapPropertyDescription)
                    var value = Unmanaged.passUnretained(description).toOpaque()
                    _ = AudioObjectSetPropertyData(resources.tapID, &address, 0, nil, UInt32(MemoryLayout<UnsafeMutableRawPointer>.size), &value)
                }
                return AudioHardwareDestroyProcessTap(resources.tapID)
            }
        }
    }
    deinit { close() }
}

@available(macOS 14.2, *)
private final class NativeAudioMixerEngine {
    private var routes: [String: AudioMixerRoute] = [:]
    private var retired: [AudioMixerRoute] = []
    private var retryGate = AudioMixerRetryGate()
    private var failureMessages: [String: String] = [:]
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var systemListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    init() {
        // Permission has already been explicitly requested by start(). These listeners never
        // capture audio; they release routes promptly on hotplug or output selection changes.
        for selector in [kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioMixerHAL.address(selector)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self else { return }
                for id in Array(self.routes.keys) { self.removeRoute(id) }
                self.retryGate.reset()
            }
            if AudioObjectAddPropertyListenerBlock(system, &address, .main, block) == noErr {
                systemListeners.append((address, block))
            }
        }
    }

    func refresh(gains: [String: Double], selections: [String: String], forceRetry: Bool) throws
        -> (rows: [SystemAudioApp], errors: [String], outputName: String?, outputs: [MixerOutput]) {
        retired.forEach { $0.close() }; retired.removeAll { $0.resources.isEmpty }
        let defaultDevice = try AudioMixerHAL.read(system, kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(0))
        let devices = try AudioMixerHAL.list(system, kAudioHardwarePropertyDevices).compactMap { device -> MixerOutput? in
            guard let formats = try? AudioMixerHAL.formats(device, scope: kAudioObjectPropertyScopeOutput),
                  !formats.isEmpty, formats.allSatisfy(AudioMixerHAL.floatPCM),
                  let uid = try? AudioMixerHAL.string(device, kAudioDevicePropertyDeviceUID), !uid.isEmpty,
                  let name = try? AudioMixerHAL.string(device, kAudioObjectPropertyName), !name.isEmpty else { return nil }
            return MixerOutput(id: uid, name: name, object: device, formats: formats)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let defaultOutput = devices.first { $0.object == defaultDevice }
        let routedObjects = Set(routes.values.flatMap(\.processObjects))
        let groups = try discover(keeping: routedObjects)
        let live = Set(groups.map(\.id))
        for id in Array(routes.keys) where !live.contains(id) { removeRoute(id) }
        failureMessages = failureMessages.filter { live.contains($0.key) }
        retryGate.beginRefresh(forceRetry: forceRetry, liveIDs: live)
        var rows: [SystemAudioApp] = []
        for group in groups {
            let gain = gains[group.id] ?? 1
            let requestedUID = selections[group.id]
            let requested = requestedUID.flatMap { uid in devices.first { $0.id == uid } }
            let output = requested ?? defaultOutput
            let requiresRoute = AudioMixerDSP.needsRoute(gain, usesDifferentOutput: requested.map { $0.object != defaultDevice } ?? false)
            if !requiresRoute || output == nil || (requestedUID != nil && requested == nil) {
                removeRoute(group.id)
                retryGate.remove(group.id)
                if requestedUID != nil && requested == nil {
                    failureMessages[group.id] = "\(group.name): selected output is disconnected or unsupported. Playing through the system output."
                } else if requiresRoute {
                    failureMessages[group.id] = "\(group.name): no supported output is available."
                } else {
                    failureMessages[group.id] = nil
                }
            } else if let output {
                let fingerprint = AudioMixerHAL.fingerprint(output.formats)
                let signature = "\(output.object):\(output.id):\(fingerprint):\(group.objectIDs)"
                if let route = routes[group.id],
                   (route.outputID != output.object || route.processObjects != group.objectIDs
                    || route.outputSignature != fingerprint || !route.isValid()) {
                    removeRoute(group.id)
                    retryGate.remove(group.id)
                }
                if routes[group.id] == nil && retryGate.shouldAttempt(id: group.id, signature: signature) {
                    do {
                        routes[group.id] = try AudioMixerRoute(group: group, output: output.object, outputUID: output.id,
                                                               outputFormats: output.formats, gain: gain)
                        failureMessages[group.id] = nil
                        retryGate.remove(group.id)
                    } catch {
                        retryGate.recordFailure(id: group.id, signature: signature)
                        failureMessages[group.id] = "\(group.name): \(error.localizedDescription)"
                    }
                }
            }
            let icon = group.processIDs.compactMap { NSRunningApplication(processIdentifier: $0)?.icon }.first
            rows.append(SystemAudioApp(id: group.id, name: group.name, icon: icon, processIDs: group.processIDs, volume: gain, isControlled: routes[group.id] != nil, canAdjust: failureMessages[group.id] == nil))
        }
        return (rows, failureMessages.sorted { $0.key < $1.key }.map(\.value),
                try? AudioMixerHAL.string(defaultDevice, kAudioObjectPropertyName), devices)
    }

    func setVolume(id: String, value: Double) -> Bool {
        guard let route = routes[id], route.resources.started else { return false }
        route.setGain(value)
        return true
    }
    private func removeRoute(_ id: String) {
        if let route = routes.removeValue(forKey: id) { route.close(); if !route.resources.isEmpty { retired.append(route) } }
    }
    func stop() {
        for id in Array(routes.keys) { removeRoute(id) }
        retired.forEach { $0.close() }; retired.removeAll { $0.resources.isEmpty }
        retryGate.reset(); failureMessages = [:]
    }
    deinit {
        for (var address, block) in systemListeners { AudioObjectRemovePropertyListenerBlock(system, &address, .main, block) }
        stop()
    }

    private func discover(keeping routedObjects: Set<AudioObjectID>) throws -> [AudioMixerGrouping.Group] {
        var processes: [AudioMixerGrouping.Process] = []
        for object in try AudioMixerHAL.list(system, kAudioHardwarePropertyProcessObjectList) {
            guard let pid: pid_t = try? AudioMixerHAL.read(object, kAudioProcessPropertyPID, initial: pid_t(0)), pid > 0, pid != getpid(),
                  let output: UInt32 = try? AudioMixerHAL.read(object, kAudioProcessPropertyIsRunningOutput, initial: UInt32(0)), output != 0 || routedObjects.contains(object) else { continue }
            let bundle = (try? AudioMixerHAL.string(object, kAudioProcessPropertyBundleID)) ?? ""
            let owner = Self.ownerApplication(pid: pid)
            let name = owner?.localizedName ?? NSRunningApplication(processIdentifier: pid)?.localizedName ?? (bundle.isEmpty ? "Process \(pid)" : bundle)
            processes.append(.init(objectID: object, pid: pid, bundleID: bundle, ownerBundleID: owner?.bundleIdentifier, name: name))
        }
        return AudioMixerGrouping.group(processes)
    }

    /// Embedded Chrome/Electron helper bundles resolve to their outer application. WebKit and
    /// non-embedded helper clients resolve via public process parent metadata when available.
    private static func ownerApplication(pid: pid_t) -> NSRunningApplication? {
        var current = pid
        var seen = Set<pid_t>()
        for _ in 0..<12 {
            guard current > 1, seen.insert(current).inserted else { break }
            if let app = NSRunningApplication(processIdentifier: current), let url = app.bundleURL {
                let components = url.pathComponents
                if let firstApp = components.firstIndex(where: { $0.hasSuffix(".app") }) {
                    let root = URL(fileURLWithPath: NSString.path(withComponents: Array(components.prefix(firstApp + 1))))
                    if app.activationPolicy == .regular { return app }
                    // Only an embedded helper's different, outer application proves ownership.
                    // A standalone WebKit/XPC helper can have the same bundle ID in unrelated hosts.
                    if root.standardizedFileURL != url.standardizedFileURL,
                       let bundleID = Bundle(url: root)?.bundleIdentifier,
                       let owner = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: { $0.bundleURL?.standardizedFileURL == root.standardizedFileURL }) { return owner }
                }
            }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(current, PROC_PIDTBSDINFO, 0, &info, size) == size else { break }
            current = pid_t(info.pbi_ppid)
        }
        return nil // Unresolved helper clients deliberately retain independent per-PID controls.
    }
}
