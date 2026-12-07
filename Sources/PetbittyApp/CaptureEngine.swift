import AppKit
import ScreenCaptureKit
import AVFoundation
import Vision

struct CaptureGeometry {
    let sourceRect: CGRect
    let pixelWidth: Int
    let pixelHeight: Int
    init(screenFrame: CGRect, selection: CGRect?, scale: CGFloat, excludedTopInset: CGFloat = 0) throws {
        let inset = max(0,min(excludedTopInset,screenFrame.height))
        let captureFrame = CGRect(x:screenFrame.minX,y:screenFrame.minY,width:screenFrame.width,height:screenFrame.height-inset)
        let rect = (selection ?? screenFrame).standardized.intersection(captureFrame)
        guard !rect.isNull, rect.width >= 2, rect.height >= 2, scale.isFinite, scale > 0 else { throw CaptureFailure.message("Select an area inside one display.") }
        sourceRect = CGRect(x: rect.minX-screenFrame.minX,y: screenFrame.maxY-rect.maxY,width: rect.width,height: rect.height)
        pixelWidth = Int((rect.width*scale).rounded()); pixelHeight = Int((rect.height*scale).rounded())
        guard pixelWidth <= 16384, pixelHeight <= 16384, pixelWidth*pixelHeight <= 40_000_000 else { throw CaptureFailure.message("Capture exceeds the 40 megapixel memory limit. Select a smaller area.") }
    }
}
enum CaptureFailure: LocalizedError {
    case message(String)
    var errorDescription: String? { switch self { case .message(let value): return value } }
}

enum CaptureEngine {
    /// A still invoked from our own editor must never include Petbitty's application menu.
    static func excludesMenuBar(video:Bool,frontmostPID:pid_t?,ownPID:pid_t) -> Bool {
        video || frontmostPID == ownPID
    }
    @MainActor static func configuration(screen: NSScreen, rect: CGRect?, video: Bool) async throws -> (SCContentFilter, SCStreamConfiguration) {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { throw CaptureFailure.message("Display is unavailable.") }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else { throw CaptureFailure.message("Display disconnected. Select it again.") }
        // Excluding an application does not exclude its menu-bar status rendered by WindowServer.
        // 14.2+ supports the public filter switch. Older systems crop that strip explicitly.
        let excludeMenuBar = excludesMenuBar(video:video,frontmostPID:NSWorkspace.shared.frontmostApplication?.processIdentifier,ownPID:ProcessInfo.processInfo.processIdentifier)
        let fallbackTopInset: CGFloat
        if #available(macOS 14.2, *) { fallbackTopInset = 0 }
        else { fallbackTopInset = excludeMenuBar ? max(screen.safeAreaInsets.top,NSStatusBar.system.thickness) : 0 }
        let geometry = try CaptureGeometry(screenFrame: screen.frame, selection: rect, scale: screen.backingScaleFactor,excludedTopInset:fallbackTopInset)
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
        if #available(macOS 14.2, *), excludeMenuBar { filter.includeMenuBar = false }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = geometry.sourceRect
        if video {
            // Keep native aspect ratio while bounding H.264 encoder dimensions and bandwidth.
            let factor = min(1, 3840 / CGFloat(max(geometry.pixelWidth,geometry.pixelHeight)))
            configuration.width = max(2,Int(CGFloat(geometry.pixelWidth)*factor)/2*2)
            configuration.height = max(2,Int(CGFloat(geometry.pixelHeight)*factor)/2*2)
        } else { configuration.width = geometry.pixelWidth; configuration.height = geometry.pixelHeight }
        configuration.showsCursor = video; configuration.capturesAudio = false
        configuration.minimumFrameInterval = CMTime(value: 1,timescale: 30); configuration.queueDepth = 3
        return (filter, configuration)
    }
    @MainActor static func screenshot(screen: NSScreen, rect: CGRect?) async throws -> NSImage {
        let (filter, configuration) = try await configuration(screen: screen, rect: rect, video: false)
        let cg = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return NSImage(cgImage: cg,size: NSSize(width: cg.width,height: cg.height))
    }
    static func recognize(_ image: CGImage) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.usesLanguageCorrection = true
            let supported = try request.supportedRecognitionLanguages()
            request.recognitionLanguages = ["en-US","th-TH"].filter { supported.contains($0) }
            try VNImageRequestHandler(cgImage: image,options: [:]).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
}

/// Shared stop requests await the same finalization, including a cleanup racing a user stop.
final class CaptureRecordingStopGate: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: Task<URL,Error>?
    func task(_ operation: @escaping @Sendable () async throws -> URL) -> Task<URL,Error> {
        lock.lock(); defer { lock.unlock() }
        if let pending { return pending }
        let created = Task { try await operation() }; pending = created; return created
    }
}

/// ScreenCaptureKit retains this proxy; its owner reference is weak to avoid a stream cycle.
private final class CaptureRecordingProxy: NSObject, SCStreamOutput, SCStreamDelegate {
    weak var owner: CaptureRecording?
    func stream(_ stream: SCStream,didStopWithError error: Error) { owner?.stream(stream,didStopWithError: error) }
    func stream(_ stream: SCStream,didOutputSampleBuffer sample: CMSampleBuffer,of type: SCStreamOutputType) {
        owner?.stream(stream,didOutputSampleBuffer: sample,of: type)
    }
}

/// All writer state stays on the serial output queue. No audio stream is requested.
final class CaptureRecording: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let url: URL
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let queue = DispatchQueue(label: "org.petbitty.capture.writer")
    private var stream: SCStream?
    private let streamLock = NSLock()
    private let proxy = CaptureRecordingProxy()
    private let stopGate = CaptureRecordingStopGate()
    private var discarded = false
    private var firstTime: CMTime?
    private var lastTime: CMTime?
    private var lastSample: CMSampleBuffer?
    private var accepting = true
    var onFailure: ((Error) -> Void)?
    init(filter: SCContentFilter, configuration: SCStreamConfiguration, url: URL) throws {
        self.url = url; writer = try AVAssetWriter(outputURL: url,fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video,outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,AVVideoWidthKey: configuration.width,AVVideoHeightKey: configuration.height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]])
        input.expectsMediaDataInRealTime = true
        super.init()
        guard writer.canAdd(input) else { throw CaptureFailure.message("Video encoder is unavailable.") }; writer.add(input)
        proxy.owner = self
        let stream = SCStream(filter: filter,configuration: configuration,delegate: proxy)
        try stream.addStreamOutput(proxy,type: .screen,sampleHandlerQueue: queue); self.stream = stream
    }
    private func activeStream() -> SCStream? { streamLock.lock(); defer { streamLock.unlock() }; return stream }
    private func detachStream() -> SCStream? {
        streamLock.lock(); defer { streamLock.unlock() }
        let result = stream; stream = nil; return result
    }
    func start() async throws {
        guard let stream = activeStream() else { throw CaptureFailure.message("Recording was discarded.") }
        do { try await stream.startCapture() }
        catch { discard(); throw error }
        if activeStream() == nil { try? await stream.stopCapture(); throw CaptureFailure.message("Recording was discarded.") }
    }
    /// Cancels queued encoding before temporary-file deletion; safe during quit without an async handoff.
    func discard() {
        let stream = detachStream()
        if let stream { try? stream.removeStreamOutput(proxy,type: .screen) }
        queue.sync { self.discarded = true; self.accepting = false; self.lastSample = nil; if self.writer.status == .writing || self.writer.status == .unknown { self.writer.cancelWriting() } }
        if let stream { Task { try? await stream.stopCapture() } }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { onFailure?(error) }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard accepting, outputType == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer,createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: rawStatus) == .complete else { return }
        let time = sampleBuffer.presentationTimeStamp
        if firstTime == nil {
            guard writer.startWriting() else { accepting = false; onFailure?(writer.error ?? CaptureFailure.message("Video encoding failed.")); return }
            writer.startSession(atSourceTime: time); firstTime = time
        }
        if input.isReadyForMoreMediaData {
            if input.append(sampleBuffer) { lastTime = time; lastSample = sampleBuffer }
            else { accepting = false; onFailure?(writer.error ?? CaptureFailure.message("Video frame could not be written.")) }
        }
    }
    func stop() async throws -> URL {
        try await stopGate.task { [self] in try await finish() }.value
    }
    private func finish() async throws -> URL {
        var stopError: Error?
        let stoppedStream = detachStream()
        do { try await stoppedStream?.stopCapture() } catch { stopError = error }
        if let stoppedStream { try? stoppedStream.removeStreamOutput(proxy,type: .screen) }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.accepting = false
                guard !self.discarded else { continuation.resume(throwing: CaptureFailure.message("Recording was discarded.")); return }
                guard self.firstTime != nil, self.writer.status == .writing else {
                    self.writer.cancelWriting(); continuation.resume(throwing: stopError ?? self.writer.error ?? CaptureFailure.message("No video frames were received.")); return
                }
                if let last = self.lastTime {
                    // Extend the final frame through the actual stop time, including a static desktop.
                    let end = max(last + CMTime(value: 1,timescale: 30), CMClockGetTime(CMClockGetHostTimeClock()))
                    // Add a final duplicate at stop time so a static desktop retains elapsed duration.
                    if let sample = self.lastSample, self.input.isReadyForMoreMediaData {
                        var timing = CMSampleTimingInfo(duration: CMTime(value: 1,timescale: 30), presentationTimeStamp: end, decodeTimeStamp: .invalid)
                        var duplicate: CMSampleBuffer?
                        if CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &duplicate) == noErr, let duplicate {
                            _ = self.input.append(duplicate)
                        }
                    }
                    self.writer.endSession(atSourceTime: end + CMTime(value: 1,timescale: 30))
                }
                self.input.markAsFinished()
                self.writer.finishWriting {
                    if self.writer.status == .completed { continuation.resume(returning: self.url) }
                    else { continuation.resume(throwing: self.writer.error ?? CaptureFailure.message("Video could not be finalized.")) }
                }
            }
        }
    }
}
