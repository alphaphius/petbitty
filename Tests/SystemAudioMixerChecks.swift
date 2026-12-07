import AppKit
import CoreAudio

@main
struct SystemAudioMixerChecks {
    static func main() async {
        precondition(AudioMixerDSP.clamp(-1) == 0)
        precondition(AudioMixerDSP.clamp(3) == 2)
        precondition(AudioMixerDSP.clamp(.nan) == 1)
        precondition(AudioMixerDSP.clamp(.infinity) == 1)
        precondition(AudioMixerDSP.clamp(0.37) == 0.37)
        // A microphone channel preceding the tap must never enter the output.
        var mic: [Float] = [99, 99, 99]
        var left: [Float] = [1, -1, 0.5]
        var right: [Float] = [0.5, -0.5, 1]
        var interleaved = [Float](repeating: 9, count: 8)
        mic.withUnsafeMutableBytes { m in left.withUnsafeMutableBytes { l in right.withUnsafeMutableBytes { r in interleaved.withUnsafeMutableBytes { out in
            withBuffers([AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(m.count), mData: m.baseAddress), AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(l.count), mData: l.baseAddress), AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(r.count), mData: r.baseAddress)]) { input in
                withBuffers([AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(out.count), mData: out.baseAddress)]) { output in
                    precondition(AudioMixerDSP.render(input: UnsafePointer(input), output: output, inputChannelOffset: 1, gain: 0.5))
                }
            }
        }}}}
        precondition(interleaved == [0.5, 0.25, -0.5, -0.25, 0.25, 0.5, 0, 0])
        // Interleaved tap -> planar output, mute, and missing-input silence.
        var stereo: [Float] = [1, 0.2, -1, -0.2]
        var planarLeft = [Float](repeating: 7, count: 2)
        var planarRight = [Float](repeating: 7, count: 2)
        stereo.withUnsafeMutableBytes { src in planarLeft.withUnsafeMutableBytes { l in planarRight.withUnsafeMutableBytes { r in
            withBuffers([AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(src.count), mData: src.baseAddress)]) { input in
                withBuffers([AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(l.count), mData: l.baseAddress), AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(r.count), mData: r.baseAddress)]) { output in
                    precondition(AudioMixerDSP.render(input: UnsafePointer(input), output: output, inputChannelOffset: 0, gain: 1))
                    precondition(l.bindMemory(to: Float.self)[0] == 1 && r.bindMemory(to: Float.self)[1] == -0.2)
                    precondition(AudioMixerDSP.render(input: UnsafePointer(input), output: output, inputChannelOffset: 0, gain: 0))
                    precondition(l.bindMemory(to: Float.self)[0] == 0 && r.bindMemory(to: Float.self)[1] == 0)
                    precondition(!AudioMixerDSP.render(input: UnsafePointer(input), output: output, inputChannelOffset: 3, gain: 1))
                    precondition(l.bindMemory(to: Float.self)[0] == 0 && r.bindMemory(to: Float.self)[1] == 0)
                }
            }
        }}}
        let grouped = AudioMixerGrouping.group([
            .init(objectID: 1, pid: 11, bundleID: "org.browser.helper", ownerBundleID: "org.browser", name: "Browser"),
            .init(objectID: 2, pid: 12, bundleID: "org.browser", ownerBundleID: "org.browser", name: "Browser"),
            .init(objectID: 3, pid: 13, bundleID: "org.music", ownerBundleID: nil, name: "Music"),
            .init(objectID: 4, pid: 14, bundleID: "", ownerBundleID: nil, name: "CLI")
        ])
        precondition(grouped.count == 3)
        precondition(grouped.first(where: { $0.id == "org.browser" })?.processIDs == [11, 12])
        precondition(grouped.first(where: { $0.id == "org.browser" })?.objectIDs == [1, 2])
        precondition(grouped.contains(where: { $0.id == "pid:14" }))
        // Unrelated WebKit/XPC hosts can expose the same helper bundle ID. Without a
        // proven owner they must keep separate controls rather than sharing one gain.
        let unresolvedHelpers = AudioMixerGrouping.group([
            .init(objectID: 5, pid: 21, bundleID: "com.apple.WebKit.GPU", ownerBundleID: nil, name: "WebKit GPU"),
            .init(objectID: 6, pid: 22, bundleID: "com.apple.WebKit.GPU", ownerBundleID: nil, name: "WebKit GPU")
        ])
        precondition(unresolvedHelpers.count == 2, "Unresolved shared helpers must stay per PID")
        precondition(Set(unresolvedHelpers.map(\.id)) == ["pid:21", "pid:22"])
        // A failed route restores original output. Stored desired mute must not be
        // published as an applied mute when the row is unavailable.
        let unavailable = SystemAudioApp(id: "browser", name: "Browser", icon: nil, processIDs: [21], volume: 0, isControlled: false)
        precondition(unavailable.volume == 1 && !unavailable.muted && !unavailable.isControlled, "Unavailable route must not claim an applied mute")
        let controlled = SystemAudioApp(id: "browser", name: "Browser", icon: nil, processIDs: [21], volume: 0, isControlled: true)
        precondition(controlled.volume == 0 && controlled.muted && controlled.isControlled)
        precondition(!AudioMixerDSP.needsRoute(1))
        precondition(AudioMixerDSP.needsRoute(0.75))
        precondition(AudioMixerDSP.needsRoute(1.5))
        precondition(AudioMixerDSP.needsRoute(1, usesDifferentOutput: true))
        precondition(AudioMixerDSP.scaledSample(0.4, gain: 2) == 0.8)
        precondition(AudioMixerDSP.scaledSample(-0.75, gain: 2) == -1)
        precondition(AudioMixerDSP.scaledSample(0.9, gain: 2) == 1)
        precondition(AudioMixerDSP.needsRoute(0))
        let native = SystemAudioApp(id: "browser", name: "Browser", icon: nil, processIDs: [21], volume: 1, isControlled: false, canAdjust: true)
        precondition(native.canAdjust && !native.isControlled && native.volume == 1)
        var retries = AudioMixerRetryGate()
        retries.recordFailure(id: "browser", signature: "output:A")
        retries.beginRefresh(forceRetry: false, liveIDs: ["browser"])
        precondition(!retries.shouldAttempt(id: "browser", signature: "output:A"), "Timer must not repeatedly request denied capture")
        precondition(retries.shouldAttempt(id: "browser", signature: "output:B"), "Changed output may retry a route")
        retries.beginRefresh(forceRetry: true, liveIDs: ["browser"])
        precondition(retries.shouldAttempt(id: "browser", signature: "output:A"), "Explicit Refresh must retry after permission/transient recovery")
        var calls: [String] = []
        let lease = AudioMixerResourceLease()
        lease.tapID = 1; lease.aggregateID = 2
        lease.hasIOProc = true; lease.started = true
        var failAggregateOnce = true
        let destroy: (AudioMixerResourceLease.Action) -> OSStatus = { action in
            calls.append(action.rawValue)
            if action == .destroyAggregate && failAggregateOnce { failAggregateOnce = false; return -1 }
            return noErr
        }
        precondition(!lease.release(using: destroy).isEmpty)
        precondition(calls == ["stop", "destroyIOProc", "destroyAggregate", "destroyTap"])
        calls = []
        precondition(lease.release(using: destroy).isEmpty)
        precondition(calls == ["destroyAggregate"])
        calls = []
        _ = lease.release(using: destroy)
        precondition(calls.isEmpty)
        await MainActor.run {
            // Construction, refresh and stop while disabled never enumerate or request capture.
            let mixer = SystemAudioMixer()
            mixer.refresh(); mixer.stop()
            precondition(!mixer.isRunning && mixer.apps.isEmpty)
        }
        print("System audio mixer checks passed (synthetic buffers only; no audio/permission access).")
    }

    static func withBuffers(_ buffers: [AudioBuffer], body: (UnsafeMutablePointer<AudioBufferList>) -> Void) {
        let size = MemoryLayout<AudioBufferList>.size + max(0, buffers.count - 1) * MemoryLayout<AudioBuffer>.stride
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        let list = raw.assumingMemoryBound(to: AudioBufferList.self)
        list.pointee.mNumberBuffers = UInt32(buffers.count)
        let target = UnsafeMutableAudioBufferListPointer(list)
        for (index, buffer) in buffers.enumerated() { target[index] = buffer }
        body(list)
    }
}
