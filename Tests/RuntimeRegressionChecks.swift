import AppKit
import PetbittyCore

@main struct RuntimeRegressionChecks {
    @MainActor static func main() {
        do { try run() } catch { print("FAIL: \(error.localizedDescription)"); exit(1) }
    }
    @MainActor private static func run() throws {
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let sprites = try SpriteStore()
        let sheet = NSImage(size: NSSize(width: 1280, height: 7 * 180))
        sheet.lockFocus()
        NSColor(calibratedWhite: 0.18, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 1280, height: 7 * 180).fill()
        for (row, action) in AnimationName.allCases.enumerated() {
            for (column, image) in sprites.frames("somjeed", action: action).enumerated() {
                let y = CGFloat(6 - row) * 180
                image.draw(in: NSRect(x: column * 160 + 10, y: Int(y) + 24, width: 140, height: 140))
                let title = "\(action.rawValue) \(column + 1)"
                title.draw(at: NSPoint(x: column * 160 + 12, y: Int(y) + 5), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 12)])
            }
        }
        sheet.unlockFocus()
        try NSBitmapImageRep(data: sheet.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("cat-contact.png"))

        if CommandLine.arguments.contains("--record-only") { return }
        let fullDisplay = CGRect(x: -1400, y: -900, width: 1400, height: 900)
        let workArea = CGRect(x: -1400, y: -830, width: 1400, height: 875 - 70)
        let ground = DesktopGeometry.canvasY(position: CharacterPosition(reference: .screen, offset: 0), screen: fullDisplay, visible: workArea, size: 140, groundInset: 12, bodyHeight: 100)
        guard ground + 12 == fullDisplay.minY else { print("FAIL: visible idle feet must align to the physical screen bottom despite transparent padding"); exit(1) }
        let dockGround = DesktopGeometry.canvasY(position: CharacterPosition(reference: .dock, offset: 0), screen: fullDisplay, visible: workArea, size: 140, groundInset: 12, bodyHeight: 100)
        guard dockGround - ground == 70 else { print("FAIL: Dock and physical bottom references must use the selected display origin"); exit(1) }
        let lowered = DesktopGeometry.canvasY(position: CharacterPosition(reference: .screen, offset: -20), screen: fullDisplay, visible: workArea, size: 140, groundInset: 12, bodyHeight: 100)
        guard lowered == ground - 20 else { print("FAIL: negative offsets must allow lowering the character below its ground anchor"); exit(1) }
        let raised = DesktopGeometry.canvasY(position: CharacterPosition(reference: .screen, offset: 300), screen: fullDisplay, visible: workArea, size: 140, groundInset: 12, bodyHeight: 100)
        guard raised == ground + 300 else { print("FAIL: vertical offsets must reach beyond the former 100pt limit"); exit(1) }
        let offscreen = DesktopGeometry.canvasY(position: CharacterPosition(reference: .screen, offset: -9999), screen: fullDisplay, visible: workArea, size: 140, groundInset: 12, bodyHeight: 100)
        let above = DesktopGeometry.canvasY(position: CharacterPosition(reference: .screen, offset: 9999), screen: fullDisplay, visible: workArea, size: 140, groundInset: 12, bodyHeight: 100)
        guard offscreen + 12 + 100 >= fullDisplay.minY + 24 && above + 12 + 100 <= workArea.maxY else { print("FAIL: display changes must leave the companion reachable"); exit(1) }
        print("PASS: manual vertical placement supports screen/Dock anchors, signed offsets, padding and display bounds")
        let upperCharacter = CGRect(x: 100, y: 660, width: 70, height: 112)
        let upperScreen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let upperBalloon = BalloonGeometry.frame(character: upperCharacter, contentSize: CGSize(width: 140, height: 70), screen: upperScreen)
        guard upperBalloon.maxY <= upperCharacter.minY - 4 else { print("FAIL: near-top balloon must sit below the character with an attached tail instead of overlapping it"); exit(1) }
        let bubble = BalloonGeometry.frame(character: CGRect(x: 100, y: 20, width: 70, height: 40), contentSize: CGSize(width: 140, height: 70), screen: CGRect(x: 0, y: 0, width: 1000, height: 800))
        guard bubble == CGRect(x: 65, y: 64, width: 140, height: 70) else { print("FAIL: balloon must sit four points above visible artwork"); exit(1) }
        let lower = BalloonGeometry.frame(character: CGRect(x: 100, y: 20, width: 70, height: 15), contentSize: CGSize(width: 140, height: 70), screen: CGRect(x: 0, y: 0, width: 1000, height: 800))
        guard lower.minY == 39 else { print("FAIL: sleeping pose must lower balloon anchor"); exit(1) }
        let edge = BalloonGeometry.frame(character: CGRect(x: -1000, y: 20, width: 70, height: 40), contentSize: CGSize(width: 140, height: 70), screen: CGRect(x: -1000, y: 0, width: 1000, height: 800))
        guard edge.minX == -994 else { print("FAIL: balloon must respect secondary display origin"); exit(1) }
        let small = BalloonStyle(characterSize: 70)
        let large = BalloonStyle(characterSize: 260)
        guard small.width < large.width && small.photoHeight < large.photoHeight else { print("FAIL: balloon must scale with character"); exit(1) }
        print("PASS: balloon geometry follows visible art, scale and display edges")
        let anchor = BalloonGeometry.anchorTop(current: nil, visibleTop: 130, envelopeTop: 180, elapsed: 1.0 / 60)
        let lowerPose = BalloonGeometry.frame(character: CGRect(x: 100, y: 20, width: 70, height: 110), contentSize: CGSize(width: 140, height: 70 + anchor - 130), screen: CGRect(x: 0, y: 0, width: 1000, height: 800))
        let higherPose = BalloonGeometry.frame(character: CGRect(x: 100, y: 20, width: 70, height: 150), contentSize: CGSize(width: 140, height: 70 + anchor - 170), screen: CGRect(x: 0, y: 0, width: 1000, height: 800))
        guard lowerPose.maxY == higherPose.maxY && lowerPose.minY == 134 && higherPose.minY == 174 else { print("FAIL: balloon body must remain stable while its tail tracks changing head height"); exit(1) }
        let settlingAnchor = BalloonGeometry.anchorTop(current: 180, visibleTop: 100, envelopeTop: 110, elapsed: 1.0 / 60)
        guard settlingAnchor > 110 && settlingAnchor < 180 else { print("FAIL: balloon body must ease toward a new action height"); exit(1) }
        print("PASS: balloon body stays stable across poses with an attached flexible tail")
        let offsetImage = NSImage(size: NSSize(width: 140, height: 140))
        let compressed = SpriteGeometry.screenBounds(image: offsetImage, visibleBounds: CGRect(x: 0, y: 0, width: 56, height: 80), canvas: CGRect(x: 0, y: 0, width: 140, height: 140), mirrored: false, scaleX: 0.12)
        guard abs(compressed.midX - 64.96) < 0.001 && abs(compressed.width - 6.72) < 0.001 else { print("FAIL: legacy turn anchor must follow centered horizontal compression"); exit(1) }
        let topA = BalloonGeometry.integralWindowFrame(CGRect(x: 30, y: 200.371, width: 140, height: 84.936486631))
        let topB = BalloonGeometry.integralWindowFrame(CGRect(x: 30, y: 221.2266, width: 140, height: 64.080886631))
        guard topA.maxY == topB.maxY && topA.minY.rounded() == topA.minY && topA.height.rounded() == topA.height else { print("FAIL: native balloon geometry must derive integral height from a stable top"); exit(1) }
        print("PASS: native balloon rounding and legacy compressed-turn anchors remain stable")
        // A foreign piece lies inside the body's rectangular bounds. Cropping
        // the rectangle alone must not retain this neighboring-frame fragment.
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.blue.setFill()
        NSRect(x: 25, y: 30, width: 30, height: 130).fill()
        NSRect(x: 25, y: 130, width: 130, height: 30).fill()
        NSRect(x: 225, y: 30, width: 130, height: 130).fill()
        NSColor.red.setFill()
        NSRect(x: 105, y: 65, width: 18, height: 18).fill()
        NSGraphicsContext.restoreGraphicsState()
        let source = bitmap.cgImage!
        let alignment = AtlasAlignment(image: source, columns: 2, rows: 1, usedRows: 1)
        let image = alignment.frame(sheet: source, row: 0, column: 0, columns: 2)!
        var rect = CGRect(origin: .zero, size: image.size)
        let rendered = NSBitmapImageRep(cgImage: image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!)
        var foreign = 0
        for y in 0..<rendered.pixelsHigh {
            for x in 0..<rendered.pixelsWide {
                if let color = rendered.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.5, color.redComponent > 0.8, color.blueComponent < 0.2 { foreign += 1 }
            }
        }
        guard foreign == 0 else { print("FAIL: neighboring fragment retained (\(foreign) red pixels)"); exit(1) }
        print("PASS: neighboring fragment is excluded from the rendered frame")
    }
}
