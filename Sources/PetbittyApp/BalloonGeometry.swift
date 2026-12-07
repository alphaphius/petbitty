import AppKit

enum DesktopGeometry {
    static func base(_ reference: BottomReference, screen: CGRect, visible: CGRect) -> CGFloat {
        reference == .screen ? screen.minY : visible.minY
    }

    static func offsetRange(reference: BottomReference, screen: CGRect, visible: CGRect,
                            size: CGFloat, groundInset: CGFloat, bodyHeight: CGFloat) -> ClosedRange<Double> {
        let origin = base(reference, screen: screen, visible: visible)
        // Keep at least 24pt of the idle silhouette reachable, even after a
        // display change. Transparent padding may extend below the screen.
        let lower = screen.minY - max(0, bodyHeight - 24) - origin
        let upper = visible.maxY - max(1, bodyHeight) - origin
        return Double(lower)...Double(max(lower, upper))
    }

    static func canvasY(position: CharacterPosition, screen: CGRect, visible: CGRect,
                        size: CGFloat, groundInset: CGFloat, bodyHeight: CGFloat) -> CGFloat {
        let range = offsetRange(reference: position.reference, screen: screen, visible: visible,
                                size: size, groundInset: groundInset, bodyHeight: bodyHeight)
        let offset = position.offset.isFinite ? min(range.upperBound, max(range.lowerBound, position.offset)) : 0
        return base(position.reference, screen: screen, visible: visible) + offset - groundInset
    }
}

struct BalloonStyle: Equatable {
    let width: CGFloat
    let photoHeight: CGFloat
    let fontSize: CGFloat
    let padding: CGFloat
    let tailHeight: CGFloat

    init(characterSize: CGFloat) {
        let scale = min(1.25, max(0.65, characterSize / 140))
        width = min(280, max(140, characterSize * 1.7))
        photoHeight = min(170, max(64, characterSize))
        fontSize = max(11, 13 * scale)
        padding = max(9, 12 * scale)
        tailHeight = max(7, 10 * scale)
    }
}

enum BalloonGeometry {
    /// NSPanel rounds its origin and size separately. Derive the height from
    /// one stable integral top so changing tail lengths cannot add a point.
    static func integralWindowFrame(_ frame: CGRect) -> CGRect {
        let bottom = floor(frame.minY)
        let top = ceil(frame.maxY)
        return CGRect(x: frame.minX, y: bottom, width: frame.width, height: max(1, top - bottom))
    }

    static func anchorTop(current: CGFloat?, visibleTop: CGFloat, envelopeTop: CGFloat, elapsed: Double) -> CGFloat {
        let target = max(visibleTop, envelopeTop)
        guard let current, current.isFinite else { return target }
        let response = 1 - exp(-min(1, max(0, elapsed)) * 12)
        return max(visibleTop, current + (target - current) * response)
    }

    static func placeBelow(character: CGRect, contentHeight: CGFloat, screen: CGRect) -> Bool {
        let above = screen.maxY - character.maxY - 10
        let below = character.minY - screen.minY - 10
        return above < contentHeight && below > above
    }

    static func frame(character: CGRect, contentSize: CGSize, screen: CGRect, below: Bool? = nil) -> CGRect {
        let width = min(contentSize.width, max(1, screen.width - 12))
        let height = min(contentSize.height, max(1, screen.height - 12))
        let x = min(screen.maxX - width - 6, max(screen.minX + 6, character.midX - width / 2))
        let below = below ?? placeBelow(character: character, contentHeight: height, screen: screen)
        let preferredY = below ? character.minY - 4 - height : character.maxY + 4
        let y = min(screen.maxY - height - 6, max(screen.minY + 6, preferredY))
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

enum SpriteGeometry {
    /// Image pixel rows run from the top; AppKit window coordinates run from
    /// the bottom. Convert alpha bounds into the image's logical point space.
    static func visibleBounds(of image: NSImage) -> CGRect {
        var proposed = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return proposed }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var x0 = width, y0 = height, x1 = -1, y1 = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 32 {
                x0 = min(x0, x); y0 = min(y0, y)
                x1 = max(x1, x); y1 = max(y1, y)
            }
        }
        guard x1 >= x0 && y1 >= y0 else { return .zero }
        let sx = image.size.width / CGFloat(width), sy = image.size.height / CGFloat(height)
        return CGRect(x: CGFloat(x0) * sx, y: CGFloat(height - y1 - 1) * sy, width: CGFloat(x1 - x0 + 1) * sx, height: CGFloat(y1 - y0 + 1) * sy)
    }

    static func screenBounds(image: NSImage, visibleBounds: CGRect, canvas: CGRect, mirrored: Bool, scaleX: CGFloat = 1) -> CGRect {
        guard image.size.width > 0 && image.size.height > 0 else { return canvas }
        var bounds = visibleBounds
        if mirrored { bounds.origin.x = image.size.width - visibleBounds.maxX }
        let scale = scaleX.isFinite ? max(0.01, abs(scaleX)) : 1
        let left = canvas.minX + bounds.minX / image.size.width * canvas.width
        return CGRect(x: canvas.midX + (left - canvas.midX) * scale,
                      y: canvas.minY + bounds.minY / image.size.height * canvas.height,
                      width: bounds.width / image.size.width * canvas.width * scale,
                      height: bounds.height / image.size.height * canvas.height)
    }
}
