import AppKit

/// Segment each connected opaque body and keep its pixels, rather than copying
/// a rectangle which can also contain pieces of neighboring poses.
struct AtlasAlignment {
    let bounds: [CGRect]
    let canvasSide: CGFloat
    private let isolated: [CGImage?]
    private let cellHeight: CGFloat
    private let preserveCellPosition: Bool

    init(image: CGImage, columns: Int, rows: Int, usedRows: Int, preserveCellPosition: Bool = false) {
        self.preserveCellPosition = preserveCellPosition
        self.cellHeight = CGFloat(image.height) / CGFloat(rows)
        let width = image.width, height = image.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        rgba.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        struct Body { let id: Int; let rect: CGRect }
        var labels = [Int](repeating: 0, count: width * height)
        var bodies: [Body] = []
        var queue: [Int] = []
        var label = 0
        for pixel in 0..<(width * height) where labels[pixel] == 0 && rgba[pixel * 4 + 3] > 192 {
            label += 1
            queue.removeAll(keepingCapacity: true)
            queue.append(pixel)
            labels[pixel] = label
            var cursor = 0
            var minX = width, minY = height, maxX = 0, maxY = 0
            while cursor < queue.count {
                let p = queue[cursor]; cursor += 1
                let x = p % width, y = p / width
                minX = min(minX, x); minY = min(minY, y)
                maxX = max(maxX, x); maxY = max(maxY, y)
                let neighbors = [x > 0 ? p - 1 : -1, x + 1 < width ? p + 1 : -1, y > 0 ? p - width : -1, y + 1 < height ? p + width : -1]
                for neighbor in neighbors where neighbor >= 0 && labels[neighbor] == 0 && rgba[neighbor * 4 + 3] > 192 {
                    labels[neighbor] = label
                    queue.append(neighbor)
                }
            }
            if queue.count > 700,
               Double(maxX - minX) < Double(width) / Double(columns) * 1.65,
               Double(maxY - minY) < Double(height) / Double(rows) * 1.65 {
                let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1).insetBy(dx: -2, dy: -2).intersection(CGRect(x: 0, y: 0, width: width, height: height))
                bodies.append(Body(id: label, rect: rect))
            }
        }
        var frames: [CGRect] = []
        var images: [CGImage?] = []
        var selected = Set<Int>()
        for row in 0..<usedRows {
            for column in 0..<columns {
                let expected = CGRect(x: column * width / columns, y: row * height / rows, width: width / columns, height: height / rows)
                let candidates = bodies.filter { !selected.contains($0.id) && abs($0.rect.midX - expected.midX) < expected.width * 0.7 && abs($0.rect.midY - expected.midY) < expected.height * 0.7 }
                let candidate = candidates.min { a, b in
                    let da = pow(a.rect.midX - expected.midX, 2) + pow(a.rect.midY - expected.midY, 2)
                    let db = pow(b.rect.midX - expected.midX, 2) + pow(b.rect.midY - expected.midY, 2)
                    return da < db
                }
                guard let body = candidate else { frames.append(expected); images.append(nil); continue }
                selected.insert(body.id)
                frames.append(body.rect)
                let x0 = Int(body.rect.minX), y0 = Int(body.rect.minY)
                let w = Int(body.rect.width), h = Int(body.rect.height)
                var pixels = [UInt8](repeating: 0, count: w * h * 4)
                for y in 0..<h {
                    for x in 0..<w {
                        let sx = x0 + x, sy = y0 + y
                        let source = sy * width + sx
                        var keep = labels[source] == body.id
                        if !keep && labels[source] == 0 && rgba[source * 4 + 3] > 0 {
                            // Recover antialiasing near this body, never another
                            // opaque component inside its bounding rectangle.
                            for dy in -2...2 where !keep {
                                for dx in -2...2 {
                                    let nx = sx + dx, ny = sy + dy
                                    if nx >= 0 && nx < width && ny >= 0 && ny < height && labels[ny * width + nx] == body.id { keep = true; break }
                                }
                            }
                        }
                        if keep {
                            let target = (y * w + x) * 4
                            for channel in 0..<4 { pixels[target + channel] = rgba[source * 4 + channel] }
                        }
                    }
                }
                let provider = CGDataProvider(data: Data(pixels) as CFData)!
                images.append(CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
            }
        }
        bounds = frames
        isolated = images
        let authoredCellHeight = CGFloat(image.height) / CGFloat(rows)
        let extent = frames.enumerated().reduce(CGFloat(0)) { result, element in
            let (index, rect) = element
            let lift = preserveCellPosition ? max(0, CGFloat(index / columns + 1) * authoredCellHeight - rect.maxY) : 0
            return max(result, rect.width, rect.height + lift)
        }
        canvasSide = ceil(max(preserveCellPosition ? cellHeight : 0, extent)) + 16
    }

    func frame(sheet: CGImage, row: Int, column: Int, columns: Int, canvas: CGFloat? = nil, scale: CGFloat = 1) -> NSImage? {
        let index = row * columns + column
        guard isolated.indices.contains(index), let crop = isolated[index] else { return nil }
        let side = canvas ?? canvasSide
        let image = NSImage(size: NSSize(width: side, height: side))
        image.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        // Keep authored lifts relative to the shared cell waterline. Body-only
        // bottom alignment would pin airborne poses to the ground.
        let lift = preserveCellPosition ? max(0, CGFloat(row + 1) * cellHeight - bounds[index].maxY) : 0
        NSImage(cgImage: crop, size: NSSize(width: crop.width, height: crop.height))
            .draw(in: NSRect(x: (side - CGFloat(crop.width) * scale) / 2, y: 8 + lift * scale, width: CGFloat(crop.width) * scale, height: CGFloat(crop.height) * scale))
        image.unlockFocus()
        return image
    }
}
