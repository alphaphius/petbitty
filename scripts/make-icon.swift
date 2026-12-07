import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let dimension = CGFloat(pixels)
        let background = NSRect(x: dimension * 0.07, y: dimension * 0.07, width: dimension * 0.86, height: dimension * 0.86)
        NSColor(calibratedRed: 0.96, green: 0.43, blue: 0.08, alpha: 1).setFill()
        NSBezierPath(roundedRect: background, xRadius: dimension * 0.19, yRadius: dimension * 0.19).fill()
        if let symbol = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: dimension * 0.53, weight: .regular)) {
            let image = symbol.copy() as! NSImage
            image.isTemplate = false
            image.lockFocus()
            NSColor.white.set()
            NSRect(origin: .zero, size: image.size).fill(using: .sourceAtop)
            image.unlockFocus()
            image.draw(in: NSRect(x: dimension * 0.25, y: dimension * 0.24, width: dimension * 0.5, height: dimension * 0.52))
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
