import AppKit
import ImageIO
import PetbittyCore
import UniformTypeIdentifiers

/// Diagnostic render only: uses production sprite loading, timing and motion, with isolated data.
@main struct AnimationPreview {
    enum PreviewError: LocalizedError {
        case invalid(String)
        var errorDescription: String? { if case let .invalid(message) = self { return message }; return nil }
    }
    struct Actor {
        let entry: SpriteStore.Entry
        var director: ActionDirector
        var walker = SmoothEdgeWalker(progress: 0.98)
        var turnOrigin = 1.0
        var stage = -1
        var seenActions = Set<String>()
        var sawTurn = false
        var slept = false
        var woke = false
        var sawWakeTransition = false
    }

    @MainActor static func main() {
        do { try render() }
        catch { print("FAIL: \(error.localizedDescription)"); exit(1) }
    }

    @MainActor static func render() throws {
        guard ProcessInfo.processInfo.environment["PETBITTY_DATA_DIR"] != nil else {
            throw PreviewError.invalid("Preview requires isolated data")
        }
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".build/previews", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let store = try SpriteStore()
        guard store.entries.count == 53 else { throw PreviewError.invalid("Expected 53 bundled characters") }
        try gallery(store: store, output: output)
        if CommandLine.arguments.contains("--gallery-only") { return }
        for entry in store.entries where !CommandLine.arguments.contains("--cartoon-motion") {
            try autoreleasepool { try contact(entry, store: store, output: output) }
        }
        if CommandLine.arguments.contains("--cartoon-motion") {
            let entries = store.entries.filter { $0.pack.walkCycleDistance != nil }
            guard entries.count == 41 else { throw PreviewError.invalid("Expected 41 updated animation packs") }
            for batch in stride(from: 0, to: entries.count, by: 5) {
                try movie(entries: Array(entries[batch..<min(batch + 5, entries.count)]), store: store,
                          output: output, name: "cartoon-motion-\(batch / 5 + 1)")
            }
            return
        }
        let legacy = store.entries.filter { !$0.id.hasPrefix("cartoon-") }.suffix(5)
        try movie(entries: Array(legacy), store: store, output: output, name: "new-five-motion")
        print("PASS: 53 labeled contact sheets and 20-second animation preview in \(output.path)")
    }

    @MainActor static func canvas(width: Int, height: Int, draw: (CGContext) throws -> Void) throws -> CGImage {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PreviewError.invalid("Cannot create preview canvas")
        }
        context.setFillColor(NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.92, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.restoreGraphicsState() }
        try draw(context)
        guard let image = context.makeImage() else { throw PreviewError.invalid("Cannot finish preview canvas") }
        return image
    }

    @MainActor static func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat = 12, bold: Bool = false) {
        let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        (value as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: NSColor.darkGray])
    }

    @MainActor static func draw(_ image: NSImage, rect: CGRect, mirror: Bool = false, context: CGContext) {
        context.saveGState()
        if mirror { context.translateBy(x: rect.midX * 2, y: 0); context.scaleBy(x: -1, y: 1) }
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high])
        context.restoreGState()
    }

    static func savePNG(_ image: CGImage, to url: URL) throws {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw PreviewError.invalid("Cannot create \(url.lastPathComponent)")
        }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw PreviewError.invalid("Cannot save \(url.lastPathComponent)") }
    }

    @MainActor static func gallery(store: SpriteStore, output: URL) throws {
        let entries = store.entries.filter { $0.id.hasPrefix("cartoon-") }
        let columns = 6, tile = 174
        let rows = (entries.count + columns - 1) / columns
        let width = columns * tile + 40, height = rows * tile + 96
        let image = try canvas(width: width, height: height) { context in
            text("Petbitty Character Collection", x: 24, y: CGFloat(height - 49), size: 31, bold: true)
            text("41 new companions · in-app sitting poses", x: 25, y: CGFloat(height - 73), size: 15)
            for (index, entry) in entries.enumerated() {
                let x = 20 + index % columns * tile
                let y = height - 80 - (index / columns + 1) * tile
                let card = CGRect(x: x + 4, y: y + 6, width: tile - 8, height: tile - 10)
                context.setFillColor(NSColor(calibratedRed: 1, green: 0.984, blue: 0.949, alpha: 1).cgColor)
                context.addPath(CGPath(roundedRect: card, cornerWidth: 14, cornerHeight: 14, transform: nil))
                context.fillPath()
                let clip = entry.pack.clip(for: .idle)
                guard let frame = store.frame(entry.id, clip: clip, index: clip.frames[0], transition: false) else {
                    throw PreviewError.invalid("Missing sitting pose for \(entry.id)")
                }
                draw(frame, rect: CGRect(x: x + 18, y: y + 26, width: 138, height: 138), context: context)
                text(entry.pack.name, x: CGFloat(x + 12), y: CGFloat(y + 12), size: 13, bold: true)
            }
        }
        try savePNG(image, to: output.appendingPathComponent("cartoon-character-gallery.png"))
    }

    @MainActor static func contact(_ entry: SpriteStore.Entry, store: SpriteStore, output: URL) throws {
        var rows: [(String, SpriteClip, Bool)] = AnimationName.allCases.map { ($0.rawValue, entry.pack.clip(for: $0), false) }
        // Every used transition is shown in playback order, including reversed/source-atlas clips.
        for key in (entry.pack.transitions ?? [:]).keys.sorted() {
            guard let clip = entry.pack.transitions?[key] else { continue }
            rows.append((key, clip, entry.pack.transitionImage != nil))
        }
        let cell = 128, left = 130, rowHeight = 150
        let columns = max(entry.pack.columns, rows.map { $0.1.frames.count }.max() ?? 8)
        let width = left + columns * cell + 16, height = 70 + rows.count * rowHeight
        let image = try canvas(width: width, height: height) { context in
            text("\(entry.pack.name) — real SpriteStore frames", x: 16, y: CGFloat(height - 31), size: 19, bold: true)
            text("Playback order • original per-character scale • clear canvas margins", x: 16, y: CGFloat(height - 52), size: 12)
            for (rowIndex, row) in rows.enumerated() {
                let y = CGFloat(height - 70 - (rowIndex + 1) * rowHeight)
                text(row.0, x: 12, y: y + 80, size: 12, bold: true)
                text("atlas row \(row.1.row)", x: 12, y: y + 62, size: 11)
                text(row.2 ? "transition atlas" : "body atlas", x: 12, y: y + 45, size: 10)
                for (column, source) in row.1.frames.enumerated() {
                    let rect = CGRect(x: left + column * cell, y: Int(y) + 20, width: 120, height: 120)
                    context.setFillColor(NSColor.white.cgColor)
                    context.fill(rect)
                    context.setStrokeColor(NSColor(calibratedWhite: 0.78, alpha: 1).cgColor)
                    context.setLineWidth(0.5)
                    context.stroke(rect.insetBy(dx: 0.5, dy: 0.5))
                    guard let frame = store.frame(entry.id, clip: row.1, index: source, transition: row.2) else {
                        throw PreviewError.invalid("Missing \(entry.id) \(row.0) source frame \(source)")
                    }
                    draw(frame, rect: rect.insetBy(dx: 2, dy: 2), context: context)
                    text("#\(source) · \(String(format: "%.3f", row.1.durations[column]))s", x: rect.minX + 7, y: y + 3, size: 11)
                }
            }
        }
        try savePNG(image, to: output.appendingPathComponent("\(entry.id)-contact.png"))
        print("PASS: \(entry.id) \(rows.count) labeled action/transition rows")
    }

    @MainActor static func movie(entries: [SpriteStore.Entry], store: SpriteStore, output: URL, name: String) throws {
        let url = output.appendingPathComponent(name + ".gif")
        let fps = 20, count = 20 * fps
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw PreviewError.invalid("Cannot create animation GIF")
        }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        var actors = entries.map { Actor(entry: $0, director: ActionDirector(pack: $0.pack, action: .walk)) }
        let dt = 1 / Double(fps)
        var diagnosticFrames: [String: Int] = ["walk": 0, "turn": 15, "settle": 130, "sleep": 250, "wake": 330, "resume": 390]
        for tick in 0..<count {
            try autoreleasepool {
                let elapsed = Double(tick) * dt
                let stage = elapsed < 4 ? 0 : elapsed < 8 ? 1 : elapsed < 13 ? 2 : elapsed < 17 ? 3 : 4
                for index in actors.indices {
                    if actors[index].stage != stage {
                        let target: AnimationName = stage == 0 || stage == 4 ? .walk : stage == 2 ? .sleep : .idle
                        if target == actors[index].director.action && !actors[index].director.isTransitioning { actors[index].director.cancelPendingRequest() }
                        else { actors[index].director.request(target) }
                        actors[index].stage = stage
                    }
                    let oldProgress = actors[index].walker.progress
                    let oldDirection = actors[index].walker.direction
                    let oldTurn = actors[index].walker.turnProgress
                    let speed = (actors[index].entry.pack.walkCycleDistance == nil ? 100.0 : 45.0) * (actors[index].entry.pack.speedMultiplier ?? 1)
                    let walking = (stage == 0 || stage == 4) && actors[index].director.action == .walk && !actors[index].director.isTransitioning
                    let turnDuration = actors[index].entry.pack.transition(from: .walk, to: .walk)?.durations.reduce(0, +) ?? 0.35
                    actors[index].walker.advance(elapsed: dt, targetSpeed: speed, travel: 420, walking: walking, turnDuration: turnDuration)
                    if oldTurn == nil && actors[index].walker.turnProgress != nil { actors[index].turnOrigin = oldDirection }
                    if actors[index].walker.turnProgress == nil {
                        let pack = actors[index].entry.pack
                        let director = actors[index].director
                        let walker = actors[index].walker
                        let rate = director.action == .walk && !director.isTransitioning
                            ? pack.walkPlaybackRate(distance: pack.walkCycleDistance == nil ? abs(walker.velocity) * dt
                                : abs(walker.progress - oldProgress) * 420, elapsed: dt, displaySize: 78,
                                finishingCycle: director.requestedAction != nil) : 1
                        actors[index].director.advance(by: dt, rate: rate)
                    } else { actors[index].sawTurn = true }
                    actors[index].seenActions.insert(actors[index].director.action.rawValue)
                    if actors[index].director.action == .sleep && !actors[index].director.isTransitioning { actors[index].slept = true }
                    if actors[index].slept && actors[index].director.transitionFrom == .sleep { actors[index].sawWakeTransition = true }
                    if actors[index].slept && actors[index].director.action == .idle && !actors[index].director.isTransitioning { actors[index].woke = true }
                }
                let frame = try canvas(width: 600, height: 550) { context in
                    text("Petbitty • walking and action transitions", x: 18, y: 522, size: 18, bold: true)
                    let caption = ["Walk / crawl and ease through the edge turn", "Ease to rest and settle", "Enter sleep and breathe", "Wake and sit up", "Return to walking / crawling"][stage]
                    text(String(format: "%04.1fs · %@", elapsed, caption), x: 18, y: 503, size: 12)
                    for (index, actor) in actors.enumerated() {
                        let base = CGFloat(402 - index * 98)
                        context.setStrokeColor(NSColor(calibratedWhite: 0.75, alpha: 1).cgColor)
                        context.move(to: CGPoint(x: 55, y: base + 9)); context.addLine(to: CGPoint(x: 553, y: base + 9)); context.strokePath()
                        var clip = actor.director.clip
                        var source = actor.director.frameIndex
                        var external = actor.director.usesTransitionAtlas
                        var mirror = actor.walker.direction < 0 && (actor.entry.id == "pebble" || actor.entry.pack.walkCycleDistance != nil || actor.director.action == .walk || actor.director.transitionFrom == .walk || actor.director.transitionTo == .walk)
                        var label = actor.director.action.rawValue
                        if let from = actor.director.transitionFrom, let to = actor.director.transitionTo { label = "\(from.rawValue) → \(to.rawValue)" }
                        if let turn = actor.walker.turnProgress, let turnClip = actor.entry.pack.transition(from: .walk, to: .walk) {
                            clip = turnClip
                            let pose = actor.entry.pack.turnFrame(at: turn)!
                            source = pose.index
                            external = actor.entry.pack.transitionImage != nil
                            mirror = (actor.turnOrigin < 0) != pose.oppositeFacing
                            label = "edge turn"
                        }
                        guard let image = store.frame(actor.entry.id, clip: clip, index: source, transition: external) else {
                            throw PreviewError.invalid("Missing animated frame for \(actor.entry.id)")
                        }
                        mirror = mirror != (actor.entry.pack.defaultFacingLeft == true)
                        let rect = CGRect(x: 55 + actor.walker.progress * 420, y: Double(base + 10), width: 78, height: 78)
                        draw(image, rect: rect, mirror: mirror, context: context)
                        text("\(actor.entry.pack.name) · \(label)", x: 16, y: base - 7, size: 11, bold: true)
                    }
                }
                CGImageDestinationAddImage(destination, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: dt]] as CFDictionary)
                for (name, selected) in diagnosticFrames where selected == tick && !CommandLine.arguments.contains("--cartoon-motion") {
                    try savePNG(frame, to: output.appendingPathComponent("story-\(name).png"))
                    diagnosticFrames.removeValue(forKey: name)
                }
            }
        }
        guard CGImageDestinationFinalize(destination) else { throw PreviewError.invalid("Cannot finish animation GIF") }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) == count else {
            throw PreviewError.invalid("Animation GIF did not retain all 400 frames")
        }
        for actor in actors {
            guard actor.sawTurn, actor.slept, actor.woke, actor.sawWakeTransition, actor.seenActions.isSuperset(of: ["walk", "idle", "sleep"]) else {
                throw PreviewError.invalid("Story did not complete walking, turning, resting, sleep and wake for \(actor.entry.id)")
            }
        }
        print("PASS: \(name), 400 GIF frames at 20 fps; every character walked, turned, rested, slept and woke")
    }
}
