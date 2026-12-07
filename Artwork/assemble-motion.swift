import AppKit
import ImageIO
import UniformTypeIdentifiers

@main struct AssembleMotion {
    static let side = 240
    static let columns = 5

    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count >= 4, let sourceColumns = Int(args[2]), [4, 8].contains(sourceColumns) else {
            throw failure("Usage: assembler new-atlas.png character-directory source-columns character-id ...")
        }
        let folder = URL(fileURLWithPath: args[1], isDirectory: true)
        let sheet = try read(URL(fileURLWithPath: args[0]))
        let names = Array(args.dropFirst(3))
        let sourceRows = sourceColumns == 4 ? 2 : names.count
        let alignment = AtlasAlignment(image: sheet, columns: sourceColumns, rows: sourceRows, usedRows: sourceRows)
        for (row, id) in names.enumerated() {
            let manifestURL = folder.appendingPathComponent(id + ".json")
            let manifestData = try Data(contentsOf: manifestURL)
            var manifest = try JSONSerialization.jsonObject(with: manifestData) as! [String: Any]
            let old = try read(folder.appendingPathComponent(manifest["image"] as! String))
            let corgi = sourceColumns == 4
            let oldColumns = corgi ? 4 : 2
            let oldRows = corgi ? 4 : 3
            let rows = corgi ? 7 : 6
            let oldSide = old.width / oldColumns
            let target = CGContext(data: nil, width: side * columns, height: side * rows, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            target.interpolationQuality = .high

            func paint(_ frame: CGImage, column: Int, row: Int, width: CGFloat, height: CGFloat, baseline: CGFloat) {
                let x = CGFloat(column * side) + (CGFloat(side) - width) / 2
                let y = CGFloat((rows - row - 1) * side) + baseline
                target.draw(frame, in: CGRect(x: x, y: y, width: width, height: height))
            }

            func oldFrame(_ column: Int, _ row: Int) -> CGImage {
                old.cropping(to: CGRect(x: column * oldSide, y: row * (old.height / oldRows),
                    width: oldSide, height: old.height / oldRows))!
            }

            func paintOld(_ column: Int, _ row: Int, at targetColumn: Int, _ targetRow: Int) {
                paint(oldFrame(column, row), column: targetColumn, row: targetRow,
                      width: CGFloat(side), height: CGFloat(side), baseline: 0)
            }

            var poses: [(CGImage, CGRect)] = []
            let poseCount = 8
            for column in 0..<poseCount {
                let sourceRow = corgi ? column / 4 : row
                let sourceColumn = column % sourceColumns
                let index = sourceRow * sourceColumns + sourceColumn
                guard let frame = alignment.frame(sheet: sheet, row: sourceRow, column: sourceColumn, columns: sourceColumns),
                      let cg = frame.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    throw failure("\(id) missing source pose \(column + 1)")
                }
                poses.append((cg, alignment.bounds[index]))
            }

            let walkCount = corgi ? 4 : 5
            let reference = SpriteGeometry.visibleBounds(of: NSImage(cgImage: oldFrame(0, 0),
                size: NSSize(width: oldSide, height: old.height / oldRows)))
            let walkHeight = poses.prefix(walkCount).map { $0.1.height }.sorted()[walkCount / 2]
            let fit = min(CGFloat(side - 16) / alignment.canvasSide, reference.height * CGFloat(side) / CGFloat(oldSide) / walkHeight)
            let baseline = min(CGFloat(side) - alignment.canvasSide * fit, max(0, reference.minY * CGFloat(side) / CGFloat(oldSide) - 8 * fit))

            func paintNew(_ source: Int, at column: Int, _ row: Int) {
                let image = poses[source].0
                let size = alignment.canvasSide * fit
                paint(image, column: column, row: row, width: size, height: size, baseline: baseline)
            }

            for column in 0..<columns {
                if corgi {
                    paintNew(min(column, 3), at: column, 0)
                } else {
                    paintNew(column, at: column, 0)
                }
                paintOld(corgi ? min(column, 3) : 0, 1, at: column, 1)
                paintOld(corgi ? min(column, 3) : 0, 2, at: column, 2)
                if corgi { paintOld(min(column, 3), 3, at: column, 6) }
            }

            let crouch = corgi ? 4 : 5
            let curl = corgi ? 5 : 6
            paintNew(walkCount - 1, at: 0, 3)
            paintNew(crouch, at: 1, 3)
            for column in 2..<columns { paintOld(0, 1, at: column, 3) }

            paintOld(0, 1, at: 0, 4)
            paintNew(curl, at: 1, 4)
            for column in 2..<columns { paintOld(0, 2, at: column, 4) }

            // The player mirrors the first half to complete the turn, using
            // the front-facing drawing as a shared pivot.
            paintNew(walkCount - 1, at: 0, 5)
            paintNew(corgi ? 6 : crouch, at: 1, 5)
            paintNew(7, at: 2, 5)
            paintNew(corgi ? 6 : crouch, at: 3, 5)
            paintNew(0, at: 4, 5)

            func clip(_ row: Int, _ frames: [Int], _ times: [Double], loop: Bool = false) -> [String: Any] {
                ["row": row, "frames": frames, "durations": times, "loop": loop]
            }

            let previousClips = manifest["clips"] as! [String: Any]
            var clips = previousClips
            clips["walk"] = corgi ? clip(0, Array(0..<4), [0.13, 0.12, 0.13, 0.12], loop: true)
                                  : clip(0, Array(0..<5), [0.115, 0.095, 0.115, 0.095, 0.08], loop: true)
            if corgi {
                clips["play"] = clip(6, [0, 1, 2, 3], [0.18, 0.23, 0.32, 0.22])
                manifest["actions"] = ["walk": 0, "idle": 1, "sleep": 2, "play": 6]
            } else {
                clips["idle"] = clip(1, [0], [0.35], loop: true)
                clips["sleep"] = clip(2, [0], [0.6], loop: true)
            }
            manifest["clips"] = clips
            manifest["transitions"] = [
                "walk>idle": clip(3, [0, 1, 2], [0.07, 0.12, 0.07]),
                "idle>sleep": clip(4, [0, 1, 2], [0.08, 0.16, 0.08]),
                "sleep>idle": clip(4, [2, 1, 0], [0.07, 0.17, 0.07]),
                "walk>walk": clip(5, [0, 1, 2, 3, 4], [0.07, 0.08, 0.12, 0.08, 0.07])
            ]
            manifest["columns"] = columns
            manifest["rows"] = rows
            manifest["walkCycleDistance"] = corgi ? 0.22 : 0.23
            manifest["mirrorTurnAfterFrontPose"] = true
            let filename = id + "-motion.png"
            let png = CGImageDestinationCreateWithURL(folder.appendingPathComponent(filename) as CFURL,
                UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(png, target.makeImage()!, nil)
            guard CGImageDestinationFinalize(png) else { throw failure("Could not write \(id)") }
            manifest["image"] = filename
            try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .prettyPrinted])
                .write(to: manifestURL, options: .atomic)
            print("PASS: \(id) has \(walkCount) drawn walk poses and four transition clips")
        }
    }

    static func read(_ url: URL) throws -> CGImage {
        guard let container = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(container, 0, nil) else {
            throw failure("Cannot read \(url.lastPathComponent)")
        }
        return image
    }

    static func failure(_ message: String) -> NSError {
        NSError(domain: "Cartoon animation", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
