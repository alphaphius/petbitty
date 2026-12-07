import AppKit
import Combine

struct ShelfEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var bookmark: Data
    var addedAt = Date()
}

@MainActor final class FileShelf: ObservableObject {
    @Published private(set) var entries: [ShelfEntry] = []
    @Published var error: String?
    private let storage: URL
    private let maximum: Int
    init(storage: URL = AppFiles.root.appendingPathComponent("shelf.json"), maximum: Int = 100) {
        self.storage = storage
        self.maximum = min(100,max(1,maximum))
        if let size = try? storage.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 8_000_000,
           let data = try? Data(contentsOf: storage), let saved = try? JSONDecoder().decode([ShelfEntry].self, from: data) {
            entries = Array(saved.prefix(self.maximum))
        }
    }
    func url(for entry: ShelfEntry) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: entry.bookmark, options: [.withoutUI, .withoutMounting, .withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
    }
    func isAvailable(_ entry: ShelfEntry) -> Bool {
        guard let url = url(for: entry) else { return false }
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        return (try? url.checkResourceIsReachable()) == true
    }
    func add(_ urls: [URL]) throws {
        guard urls.allSatisfy(\.isFileURL) else { throw ShelfError.notFile }
        var updated = entries
        var known = Set(entries.compactMap { url(for: $0)?.standardizedFileURL.resolvingSymlinksInPath().path })
        for url in urls {
            guard url.isFileURL else { continue }
            let canonical = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard !known.contains(canonical) else { continue }
            guard updated.count < maximum else { throw ShelfError.full }
            let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard (try? url.checkResourceIsReachable()) == true else { throw ShelfError.missing }
            let bookmark = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            updated.append(ShelfEntry(name: url.lastPathComponent, bookmark: bookmark)); known.insert(canonical)
        }
        try persist(updated)
        entries = updated
    }
    func beginExport(ids: [UUID]) -> ShelfExport {
        var resolved: [(UUID, URL)] = []
        for entry in entries where ids.contains(entry.id) {
            guard let original = url(for: entry), isAvailable(entry) else { continue }
            resolved.append((entry.id, original))
        }
        return ShelfExport(items: resolved)
    }
    func finishExport(_ export: ShelfExport, operation: NSDragOperation) {
        guard !export.finished else { return }
        export.finish()
        // An accepted transfer removes references only. The destination handles
        // the file operation; Petbitty never trashes source files.
        if !operation.intersection([.copy, .move, .link]).isEmpty {
            let ids = Set(export.ids)
            commit(entries.filter { !ids.contains($0.id) })
        }
    }
    func remove(_ id: UUID) { commit(entries.filter { $0.id != id }) }
    func clear() { commit([]) }
    func open(_ entry: ShelfEntry) {
        guard let url = url(for: entry), isAvailable(entry) else { error = "This original file is no longer available."; return }
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        NSWorkspace.shared.open(url)
    }
    func reveal(_ entry: ShelfEntry) { guard let url = url(for: entry) else { return }; NSWorkspace.shared.activateFileViewerSelecting([url]) }
    func chooseFiles() {
        let picker = NSOpenPanel(); picker.canChooseFiles = true; picker.canChooseDirectories = true; picker.allowsMultipleSelection = true
        picker.message = "Keep references here. Original files stay where they are."
        guard picker.runModal() == .OK else { return }
        do { try add(picker.urls) } catch { self.error = error.localizedDescription }
    }
    private func commit(_ value: [ShelfEntry]) { do { try persist(value); entries = value } catch { self.error = error.localizedDescription } }
    private func persist(_ value: [ShelfEntry]) throws {
        try FileManager.default.createDirectory(at: storage.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: storage, options: .atomic)
    }
    enum ShelfError: LocalizedError {
        case full, missing, notFile
        var errorDescription: String? { self == .notFile ? "The shelf accepts only files and folders, not web links." : self == .full ? "The shelf holds up to 100 file or folder references. Remove a reference to make room." : "This file is no longer available. Nothing was moved or deleted." }
    }
}

@MainActor final class ShelfExport {
    let ids: [UUID]
    let urls: [URL]
    private var scoped: [URL]
    private(set) var finished = false
    init(items: [(UUID, URL)]) {
        ids = items.map { $0.0 }; urls = items.map { $0.1 }
        scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
    }
    func finish() {
        guard !finished else { return }; finished = true
        scoped.forEach { $0.stopAccessingSecurityScopedResource() }; scoped = []
    }
}
