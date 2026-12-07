import AppKit
import ImageIO
import PetbittyCore

@MainActor final class SpriteStore {
    struct Entry: Identifiable {
        var pack: SpritePack
        var folder: URL
        var custom: Bool
        var id: String { pack.id }
    }
    private(set) var defaultID = "somjeed"
    private(set) var entries: [Entry] = []
    private var cache: [String: [NSImage]] = [:]
    private var sheets: [String: CGImage] = [:]
    private var alignments: [String: AtlasAlignment] = [:]
    private var visibleBoundsCache: [String: CGRect] = [:]
    private var envelopeCache: [String: CGRect] = [:]

    init() throws {
        try FileManager.default.createDirectory(at: AppFiles.characters, withIntermediateDirectories: true)
        let bundled = Bundle.main.resourceURL!.appendingPathComponent("Characters")
        try load(folder: bundled, custom: false)
        guard let first = entries.map(\.id).sorted().first else { throw PackError.invalidImage }
        defaultID = entries.contains { $0.id == "somjeed" } ? "somjeed" : first
        for directory in (try? FileManager.default.contentsOfDirectory(at: AppFiles.characters, includingPropertiesForKeys: nil)) ?? [] {
            try? load(folder: directory, custom: true)
        }
        let order = ["somjeed", "mochi", "blueby", "tiny-dragon", "pebble", "going-merry", "toffee", "sprout", "pudding", "puff", "beetle", "dolphin"]
        entries.sort {
            let a = order.firstIndex(of: $0.id) ?? 100
            let b = order.firstIndex(of: $1.id) ?? 100
            if a != b { return a < b }
            return $0.pack.name.localizedStandardCompare($1.pack.name) == .orderedAscending
        }
    }

    private func load(folder: URL, custom: Bool) throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension == "json" {
            let pack = try SpritePack.decode(Self.readManifest(file))
            guard !entries.contains(where: { $0.id == pack.id }) else { throw PackError.duplicateID }
            let image = try Self.readImage(folder.appendingPathComponent(pack.image))
            guard image.width >= pack.columns * 16, image.height >= pack.rows * 16 else { throw PackError.invalidImage }
            if let filename = pack.transitionImage {
                let transition = try Self.readImage(folder.appendingPathComponent(filename))
                guard transition.width >= pack.columns * 16, transition.height >= pack.rows * 16 else { throw PackError.invalidImage }
                sheets[pack.id + "#transitions"] = transition
            }
            sheets[pack.id] = image
            entries.append(Entry(pack: pack, folder: folder, custom: custom))
        }
    }

    private static func readManifest(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw PackError.invalidManifest }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 64_001) ?? Data()
        guard !data.isEmpty, data.count <= 64_000 else { throw PackError.invalidManifest }
        return data
    }

    static func readImage(_ url: URL) throws -> CGImage {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, (values.fileSize ?? .max) <= 25_000_000,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 8192, height <= 8192,
              width * height <= 24_000_000,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PackError.invalidImage }
        return image
    }

    func frames(_ id: String, action: AnimationName) -> [NSImage] {
        guard let entry = entries.first(where: { $0.id == id }) else { return [] }
        return frames(id, row: entry.pack.clip(for: action).row)
    }

    func frames(_ id: String, row: Int, transition: Bool = false) -> [NSImage] {
        let key = "\(id)/\(transition ? "transition" : "body")/\(row)"
        if let images = cache[key] { return images }
        guard let entry = entries.first(where: { $0.id == id }),
              let sheet = sheets[transition ? id + "#transitions" : id], (0..<entry.pack.rows).contains(row) else { return [] }
        if !entry.custom && entry.pack.fixedGrid != true && alignments[id] == nil {
            let pack = entry.pack
            let used = max(pack.actions.values.max() ?? 1, pack.clips?.values.map(\.row).max() ?? 1,
                           pack.transitionImage == nil ? pack.transitions?.values.map(\.row).max() ?? 1 : 1) + 1
            alignments[id] = AtlasAlignment(image: sheets[id]!, columns: pack.columns, rows: pack.rows, usedRows: used, preserveCellPosition: pack.preserveCellPosition ?? false)
        }
        let transitionKey = entry.folder.path + "#" + (entry.pack.transitionImage ?? "")
        if transition && !entry.custom && entry.pack.fixedGrid != true && alignments[transitionKey] == nil {
            alignments[transitionKey] = AtlasAlignment(image: sheet, columns: entry.pack.columns, rows: entry.pack.rows, usedRows: entry.pack.rows)
        }
        let alignment = alignments[transition ? transitionKey : id]
        // One scale for the entire transition atlas of this character. Never
        // normalize individual frames, which would make a breathing body pulse.
        var scale: CGFloat = 1
        if transition, let source = alignments[id], let target = alignment,
           let settling = entry.pack.transition(from: .walk, to: .idle), let end = settling.frames.last {
            let sourceIndex = entry.pack.clip(for: .idle).row * entry.pack.columns + entry.pack.columns - 1
            let targetIndex = settling.row * entry.pack.columns + end
            if source.bounds.indices.contains(sourceIndex), target.bounds.indices.contains(targetIndex) {
                scale = source.bounds[sourceIndex].height / max(1, target.bounds[targetIndex].height)
            }
        }
        let images = (0..<entry.pack.columns).compactMap { index -> NSImage? in
            if let alignment {
                if let frame = alignment.frame(sheet: sheet, row: row, column: index, columns: entry.pack.columns,
                                       canvas: transition ? alignments[id]?.canvasSide : nil, scale: scale) { return frame }
                // Keep source indices stable when segmentation cannot isolate one pose.
                // Hold a nearby clean pose rather than shifting every later frame.
                for neighbor in (0..<entry.pack.columns).sorted(by:{ abs($0-index) < abs($1-index) }) {
                    if let frame = alignment.frame(sheet:sheet,row:row,column:neighbor,columns:entry.pack.columns,
                        canvas:transition ? alignments[id]?.canvasSide:nil,scale:scale) { return frame }
                }
                return nil
            }
            let rect = CGRect(x: index * sheet.width / entry.pack.columns, y: row * sheet.height / entry.pack.rows,
                              width: (index + 1) * sheet.width / entry.pack.columns - index * sheet.width / entry.pack.columns,
                              height: (row + 1) * sheet.height / entry.pack.rows - row * sheet.height / entry.pack.rows)
            guard let image = sheet.cropping(to: rect) else { return nil }
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }
        cache[key] = images
        return images
    }

    func frame(_ id: String, action: AnimationName = .idle, index: Int = 0) -> NSImage? {
        let images = frames(id, action: action)
        return images.isEmpty ? nil : images[index % images.count]
    }

    func frame(_ id: String, clip: SpriteClip, index: Int, transition: Bool) -> NSImage? {
        let images = frames(id, row: clip.row, transition: transition)
        return images.isEmpty ? nil : images[max(0, index) % images.count]
    }

    func visibleBounds(_ id: String, action: AnimationName, index: Int) -> CGRect {
        guard let entry = entries.first(where: { $0.id == id }) else { return .zero }
        return visibleBounds(id, clip: entry.pack.clip(for: action), index: index, transition: false)
    }

    func visibleBounds(_ id: String, clip: SpriteClip, index: Int, transition: Bool) -> CGRect {
        let images = frames(id, row: clip.row, transition: transition)
        guard !images.isEmpty else { return .zero }
        let frameIndex = index % images.count
        let key = "\(id)/\(transition)/\(clip.row)/\(frameIndex)"
        if let bounds = visibleBoundsCache[key] { return bounds }
        let bounds = SpriteGeometry.visibleBounds(of: images[frameIndex])
        visibleBoundsCache[key] = bounds
        return bounds
    }

    func envelopeBounds(_ id: String, clip: SpriteClip, transition: Bool) -> CGRect {
        let key = "\(id)/\(transition)/\(clip.row)/\(clip.frames)"
        if let bounds = envelopeCache[key] { return bounds }
        let bounds = clip.frames.reduce(CGRect.null) { result, index in
            result.union(visibleBounds(id, clip: clip, index: index, transition: transition))
        }
        let valid = bounds.isNull ? CGRect.zero : bounds
        envelopeCache[key] = valid
        return valid
    }

    /// Prepare before starting the display clock, rather than blocking a live
    /// pose change with atlas segmentation, drawing or alpha-bound scanning.
    func prepare(_ id: String) {
        guard let pack = entries.first(where: { $0.id == id })?.pack else { return }
        for action in AnimationName.allCases {
            let clip = pack.clip(for: action)
            _ = frames(id, row: clip.row)
            _ = envelopeBounds(id, clip: clip, transition: false)
        }
        for clip in pack.transitions?.values ?? Dictionary<String, SpriteClip>().values {
            let external = pack.transitionImage != nil
            _ = frames(id, row: clip.row, transition: external)
            _ = envelopeBounds(id, clip: clip, transition: external)
        }
    }

    func importPack(from folder: URL) throws -> String {
        let manifest = folder.appendingPathComponent("manifest.json")
        let data = try Self.readManifest(manifest)
        let pack = try SpritePack.decode(data)
        guard !entries.contains(where: { $0.id == pack.id }) else { throw PackError.duplicateID }
        let imageURL = folder.appendingPathComponent(pack.image)
        _ = try Self.readImage(imageURL)
        if let filename = pack.transitionImage { _ = try Self.readImage(folder.appendingPathComponent(filename)) }
        let destination = AppFiles.characters.appendingPathComponent(pack.id)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        do {
            try data.write(to: destination.appendingPathComponent("manifest.json"), options: .atomic)
            try FileManager.default.copyItem(at: imageURL, to: destination.appendingPathComponent(pack.image))
            if let filename = pack.transitionImage, filename != pack.image {
                try FileManager.default.copyItem(at: folder.appendingPathComponent(filename), to: destination.appendingPathComponent(filename))
            }
            try load(folder: destination, custom: true)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        return pack.id
    }

    func removePack(_ id: String) throws {
        guard let entry = entries.first(where: { $0.id == id && $0.custom }) else { return }
        try FileManager.default.removeItem(at: entry.folder)
        entries.removeAll { $0.id == id }
        sheets[id] = nil
        sheets[id + "#transitions"] = nil
        alignments[id] = nil
        cache = cache.filter { !$0.key.hasPrefix("\(id)/") }
        visibleBoundsCache = visibleBoundsCache.filter { !$0.key.hasPrefix("\(id)/") }
        envelopeCache = envelopeCache.filter { !$0.key.hasPrefix("\(id)/") }
    }
}
