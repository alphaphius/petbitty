import AppKit
import Combine
import UniformTypeIdentifiers

struct CaptureItem: Identifiable {
    var id = UUID()
    var createdAt = Date()
    var image: NSImage?
    var videoURL: URL?
    var annotations: [CaptureAnnotation] = []
    var canvas = CaptureCanvasOptions()
    var editRevision = 0
    var isPinned = false
    var title: String { videoURL == nil ? "Screenshot" : "Screen recording · No audio" }
    var compositeImage: NSImage? { image.flatMap { CaptureRenderer.render(image: $0,annotations: annotations,canvas: canvas) } }
}

@MainActor final class CaptureStore: ObservableObject {
    static let maximumItems = 10
    static let maximumImageBytes = 160_000_000
    static let maximumRecordingSeconds = 300
    @Published var items: [CaptureItem] = []
    @Published var current: CaptureItem?
    @Published var status = "Screenshots stay in memory until Save. Videos use temporary files."
    @Published var error: String?
    @Published private(set) var recording = false
    @Published private(set) var busy = false
    private var closed = false
    private var startupFailure: Error?
    private var recorder: CaptureRecording?
    private var recordingTimer: Timer?
    private var recordingURL: URL?
    private var terminationObserver: NSObjectProtocol?
    private let temporaryDirectory: URL

    init() {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("Petbitty-Capture-\(UUID().uuidString)",isDirectory: true)
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,object: nil,queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cleanup() }
        }
    }
    deinit { recorder?.discard(); if let terminationObserver { NotificationCenter.default.removeObserver(terminationObserver) }; try? FileManager.default.removeItem(at: temporaryDirectory) }
    func capture(screen: NSScreen, rect: CGRect? = nil) async {
        guard !closed, !busy, !recording else { return }; busy = true; error = nil; status = "Capturing…"
        defer { busy = false }
        do {
            let image = try await CaptureEngine.screenshot(screen: screen,rect: rect)
            guard !closed else { return }; addImage(image); status = "Screenshot in memory · Save to keep it."
        } catch { if !closed { fail(error) } }
    }
    func addImage(_ image: NSImage) {
        guard !closed else { return }
        let item = CaptureItem(image: image); items.insert(item,at: 0); current = item; enforceBounds()
    }
    func startRecording(screen: NSScreen, rect: CGRect? = nil) async {
        guard !closed, !busy, !recording else { return }; busy = true; error = nil
        defer { busy = false }
        do {
            let (filter, configuration) = try await CaptureEngine.configuration(screen: screen,rect: rect,video: true)
            guard !closed else { return }
            startupFailure = nil
            try FileManager.default.createDirectory(at: temporaryDirectory,withIntermediateDirectories: true,attributes: [.posixPermissions: 0o700])
            let url = temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            let recorder = try CaptureRecording(filter: filter,configuration: configuration,url: url)
            recorder.onFailure = { [weak self] failure in Task { @MainActor in
                guard let self, !self.closed, self.recorder != nil, self.recordingURL == url else { return }
                if self.busy { self.startupFailure = failure; return }
                guard self.recording else { return }
                await self.stopRecording(); self.fail(failure)
            } }
            self.recorder = recorder; recordingURL = url
            try await recorder.start()
            guard !closed else { recorder.discard(); return }
            if let startupFailure { throw startupFailure }
            recording = true
            status = "Recording · No audio · Stops after 5 minutes · Up to 3840 px"
            recordingTimer = Timer(timeInterval: TimeInterval(Self.maximumRecordingSeconds),repeats: false) { [weak self] _ in
                Task { @MainActor in await self?.stopRecording() }
            }
            if let recordingTimer { RunLoop.main.add(recordingTimer,forMode: .common) }
        } catch {
            recorder?.discard(); recorder = nil
            if let url = recordingURL { try? FileManager.default.removeItem(at: url) }; recordingURL = nil; if !closed { fail(error) }
        }
    }
    func stopRecording() async {
        guard recording, !busy, let recorder else { return }; busy = true; recording = false
        recordingTimer?.invalidate(); recordingTimer = nil
        defer { busy = false; self.recorder = nil; recordingURL = nil }
        do {
            let url = try await recorder.stop()
            guard !closed else { try? FileManager.default.removeItem(at: url); return }
            let item = CaptureItem(videoURL: url); items.insert(item,at: 0); current = item; enforceBounds()
            status = "Temporary video · No audio · Save to keep it."
        } catch {
            if let url = recordingURL { try? FileManager.default.removeItem(at: url) }; if !closed { fail(error) }
        }
    }
    func copy(_ item: CaptureItem) {
        if let url = latest(item).videoURL {
            NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([url as NSURL]); status = "Temporary video file copied · Save to keep it after quitting."; return
        }
        guard let image = latest(item).compositeImage, let data = CaptureRenderer.png(image) else { error = "Only screenshots can be copied as an image."; return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setData(data,forType: .png); status = "Annotated image copied."
    }
    func save(_ item: CaptureItem) {
        let item = latest(item), panel = NSSavePanel()
        panel.allowedContentTypes = item.videoURL == nil ? [.png] : [.quickTimeMovie]
        panel.nameFieldStringValue = "Petbitty-\(Int(item.createdAt.timeIntervalSince1970)).\(item.videoURL == nil ? "png" : "mov")"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if let source = item.videoURL {
                // The native Save panel obtains explicit replacement consent before this write.
                let staging = url.deletingLastPathComponent().appendingPathComponent(".petbitty-\(UUID().uuidString).mov")
                defer { try? FileManager.default.removeItem(at: staging) }
                try FileManager.default.copyItem(at: source,to: staging)
                if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url,withItemAt: staging) }
                else { try FileManager.default.moveItem(at: staging,to: url) }
            } else {
                guard let image = item.compositeImage, let data = CaptureRenderer.png(image) else { throw CaptureFailure.message("Image is unavailable.") }
                try data.write(to: url,options: .atomic)
            }
            status = "Saved \(url.lastPathComponent)."
        } catch { fail(error) }
    }
    func pin(_ item: CaptureItem) {
        mutate(item.id) { $0.isPinned = true }
        status = "Pinned to Dashboard for this session · Save to keep it."
    }
    func remove(_ item: CaptureItem) {
        if let url = latest(item).videoURL { try? FileManager.default.removeItem(at: url) }
        items.removeAll { $0.id == item.id }; if current?.id == item.id { current = items.first }
    }
    func updateAnnotations(_ annotations: [CaptureAnnotation], for item: CaptureItem) {
        updateDocument(annotations:annotations,canvas:latest(item).canvas,for:item)
    }
    func updateCanvas(_ canvas: CaptureCanvasOptions, for item: CaptureItem) {
        updateDocument(annotations:latest(item).annotations,canvas:canvas,for:item)
    }
    func updateDocument(annotations: [CaptureAnnotation], canvas: CaptureCanvasOptions, for item: CaptureItem) {
        guard let image = latest(item).image?.cgImage(forProposedRect:nil,context:nil,hints:nil),
              CaptureCanvasGeometry(imageSize:CGSize(width:image.width,height:image.height),canvas:canvas) != nil else {
            error = "Canvas must fit within 40 megapixels and 16,384 pixels per edge."; return
        }
        mutate(item.id) { document in
            document.annotations = annotations.prefix(500).map { annotation in
                var bounded = annotation
                bounded.points = Array(annotation.points.prefix(10000)).filter { $0.x.isFinite && $0.y.isFinite }.map { CGPoint(x:min(17,max(-16,$0.x)),y:min(17,max(-16,$0.y))) }
                bounded.text = String(annotation.text.prefix(4000)); return bounded
            }
            document.canvas = canvas; document.editRevision &+= 1
        }
        error = nil
    }
    func recognizeText(_ item: CaptureItem) async -> String? {
        guard let image = latest(item).compositeImage?.cgImage(forProposedRect: nil,context: nil,hints: nil) else { error = "OCR needs a screenshot."; return nil }
        status = "Recognizing locally…"; error = nil
        do { let text = try await CaptureEngine.recognize(image); status = text.isEmpty ? "No text recognized." : "Text recognized locally."; return text }
        catch { fail(error); return nil }
    }
    func cleanup() {
        closed = true
        recordingTimer?.invalidate(); recordingTimer = nil
        recorder?.discard()
        recorder = nil; recording = false
        items.removeAll(); current = nil
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }
    private func latest(_ item: CaptureItem) -> CaptureItem { items.first { $0.id == item.id } ?? item }
    private func mutate(_ id: UUID, _ body: (inout CaptureItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }; body(&items[index]); if current?.id == id { current = items[index] }
    }
    private func enforceBounds() {
        func bytes() -> Int { items.reduce(0) { total,item in
            guard let cg = item.image?.cgImage(forProposedRect: nil,context: nil,hints: nil) else { return total }; return total+cg.width*cg.height*4
        } }
        while items.count > Self.maximumItems || (items.count > 1 && bytes() > Self.maximumImageBytes) { if let oldest = items.last { remove(oldest) } }
    }
    private func fail(_ failure: Error) { error = failure.localizedDescription; status = "Capture did not complete. Check Screen Recording access in System Settings if needed." }
}
