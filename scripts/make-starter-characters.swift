import AppKit
import ImageIO
import UniformTypeIdentifiers

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let rows = ["walk", "idle", "sleep"]
let side = 128
let frames = 8

func makePack(id: String, name: String, tint: NSColor) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let canvas = CGContext(data: nil, width: side * frames, height: side * rows.count,
                           bitsPerComponent: 8, bytesPerRow: 0, space: space,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let ink = NSColor(srgbRed: 0.20, green: 0.14, blue: 0.21, alpha: 1).cgColor
    let blush = NSColor(srgbRed: 1, green: 0.64, blue: 0.58, alpha: 1).cgColor
    func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: CGColor) {
        canvas.setFillColor(color)
        canvas.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }

    for (row, action) in rows.enumerated() {
        for frame in 0..<frames {
            let angle = Double(frame) * .pi / 4
            let walking = action == "walk"
            let sleeping = action == "sleep"
            let sway = sin(angle)
            let height = sleeping ? 41 + sway : 68 + (walking ? abs(sway) * 4 : sway)
            let stride = walking ? sway * 11 : 0
            canvas.saveGState()
            canvas.translateBy(x: CGFloat(side * frame), y: CGFloat(side * (rows.count - row - 1)))
            oval(38 + stride, 21 + max(0, stride * 0.47), 20, 13, ink)
            oval(69 - stride, 21 + max(0, -stride * 0.47), 20, 13, ink)
            let shell = CGRect(x: 22, y: 28, width: 84, height: height)
            let shape = CGPath(roundedRect: shell, cornerWidth: 31, cornerHeight: 31, transform: nil)
            canvas.addPath(shape)
            canvas.setLineWidth(3)
            canvas.setFillColor(tint.cgColor)
            canvas.setStrokeColor(ink)
            canvas.drawPath(using: .fillStroke)
            oval(34, 28 + height * 0.69, 28, 11, NSColor.white.withAlphaComponent(0.50).cgColor)
            let face = 28 + height * 0.43
            let eyesClosed = sleeping || (action == "idle" && frame == 5)
            oval(59, face, 6, eyesClosed ? 2 : 8, ink)
            oval(80, face, 6, eyesClosed ? 2 : 8, ink)
            oval(50, face - 6, 9, 4, blush)
            oval(87, face - 6, 9, 4, blush)
            oval(70, face - 6, 5, 3, ink)
            canvas.restoreGState()
        }
    }
    let image = id + ".png"
    let encoder = CGImageDestinationCreateWithURL(folder.appendingPathComponent(image) as CFURL,
                                                   UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(encoder, canvas.makeImage()!, nil)
    guard CGImageDestinationFinalize(encoder) else { throw CocoaError(.fileWriteUnknown) }

    let clips: [String: Any] = Dictionary(uniqueKeysWithValues: rows.enumerated().map { row, action in
        let hold: Double = action == "walk" ? 0.095 : action == "sleep" ? 0.22 : 0.18
        return (action, ["row": row, "frames": Array(0..<frames),
                         "durations": Array(repeating: hold, count: frames), "loop": true] as [String: Any])
    })
    let manifest: [String: Any] = ["id": id, "name": name, "image": image, "columns": frames, "rows": rows.count,
                                   "fps": 10, "fixedGrid": true, "walkCycleDistance": 0.19,
                                   "actions": Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1, $0) }), "clips": clips]
    try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .prettyPrinted])
        .write(to: folder.appendingPathComponent(id + ".json"))
}

try makePack(id: "apricot", name: "Apricot", tint: NSColor(srgbRed: 1, green: 0.77, blue: 0.55, alpha: 1))
try makePack(id: "mint", name: "Mint", tint: NSColor(srgbRed: 0.61, green: 0.88, blue: 0.76, alpha: 1))
