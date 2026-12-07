import AppKit

/// Coordinates and optional box sizes are normalized to the unchanged original image.
/// They may extend beyond the image into the document's padding.
struct CaptureAnnotation: Identifiable {
    enum Kind: String, CaseIterable { case text, pen, rectangle, arrow, callout }
    enum TailStyle: String, CaseIterable { case speech, straight, elbow }
    enum TipStyle: String, CaseIterable { case none, dot, arrow }
    var id = UUID()
    var kind: Kind
    var points: [CGPoint]
    var text: String
    var color: NSColor
    var strokeWidth: CGFloat
    var fontSize: CGFloat
    var fillColor: NSColor
    var textColor: NSColor
    var tailStyle: TailStyle
    var tipStyle: TipStyle
    var size: CGSize?
    init(kind: Kind, points: [CGPoint], text: String = "", color: NSColor = .systemRed, strokeWidth: CGFloat = 4, fontSize: CGFloat = 28, fillColor: NSColor? = nil, textColor: NSColor? = nil, tailStyle: TailStyle = .speech, tipStyle: TipStyle? = nil, size: CGSize? = nil) {
        self.kind = kind; self.points = points; self.text = String(text.prefix(4000)); self.color = color
        self.strokeWidth = strokeWidth.isFinite ? min(100, max(1, strokeWidth)) : 4
        self.fontSize = fontSize.isFinite ? min(300, max(8, fontSize)) : 28
        self.fillColor = fillColor ?? (kind == .callout ? color : .clear)
        self.textColor = textColor ?? (kind == .callout ? .white : color)
        self.tailStyle = tailStyle; self.tipStyle = tipStyle ?? (kind == .arrow ? .arrow : .none); self.size = size
    }
}

enum CaptureCanvasBackground: String, CaseIterable { case transparent, white, cream, black, custom }
struct CaptureCanvasOptions {
    var paddingTop: CGFloat = 0
    var paddingRight: CGFloat = 0
    var paddingBottom: CGFloat = 0
    var paddingLeft: CGFloat = 0
    var background: CaptureCanvasBackground = .transparent
    var customColor: NSColor = .white
    var backgroundColor: NSColor {
        switch background { case .transparent: return .clear; case .white: return .white
        case .cream: return NSColor(srgbRed: 1,green: 0.97,blue: 0.91,alpha: 1)
        case .black: return .black; case .custom: return customColor }
    }
    func scaled(by scale: CGFloat) -> Self {
        var result = self; result.paddingTop *= scale; result.paddingRight *= scale; result.paddingBottom *= scale; result.paddingLeft *= scale; return result
    }
}
struct CaptureCanvasGeometry {
    static let maximumPixels: CGFloat = 40_000_000
    static let maximumEdge: CGFloat = 16_384
    let size: CGSize
    let imageRect: CGRect
    init?(imageSize: CGSize, canvas: CaptureCanvasOptions = .init()) {
        let values = [imageSize.width,imageSize.height,canvas.paddingTop,canvas.paddingRight,canvas.paddingBottom,canvas.paddingLeft]
        guard values.allSatisfy({ $0.isFinite && $0 >= 0 }), imageSize.width > 0, imageSize.height > 0 else { return nil }
        let width = ceil(imageSize.width+canvas.paddingLeft+canvas.paddingRight), height = ceil(imageSize.height+canvas.paddingTop+canvas.paddingBottom)
        guard width <= Self.maximumEdge, height <= Self.maximumEdge, width*height <= Self.maximumPixels else { return nil }
        size = CGSize(width:width,height:height)
        imageRect = CGRect(origin:CGPoint(x:canvas.paddingLeft,y:canvas.paddingTop),size:imageSize)
    }
    func originalToCanvas(_ point: CGPoint) -> CGPoint { CGPoint(x:imageRect.minX+point.x*imageRect.width,y:imageRect.minY+point.y*imageRect.height) }
    func canvasToOriginal(_ point: CGPoint) -> CGPoint { CGPoint(x:(point.x-imageRect.minX)/imageRect.width,y:(point.y-imageRect.minY)/imageRect.height) }
}

enum CaptureRenderer {
    static func render(image: NSImage, annotations: [CaptureAnnotation], geometryScale: CGFloat = 1, canvas: CaptureCanvasOptions = .init()) -> NSImage? {
        guard let source = image.cgImage(forProposedRect:nil,context:nil,hints:nil),
              let geometry = CaptureCanvasGeometry(imageSize:CGSize(width:source.width,height:source.height),canvas:canvas),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(geometry.size.width),pixelsHigh:Int(geometry.size.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
              let graphics = NSGraphicsContext(bitmapImageRep:bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = graphics
        defer { NSGraphicsContext.restoreGraphicsState() }
        let width = CGFloat(source.width), height = CGFloat(source.height), outputHeight = geometry.size.height
        let unit = geometryScale.isFinite && geometryScale > 0 ? geometryScale : 1
        let context = graphics.cgContext
        context.clear(CGRect(origin:.zero,size:geometry.size))
        canvas.backgroundColor.setFill(); NSRect(origin:.zero,size:geometry.size).fill()
        context.draw(source,in:CGRect(x:geometry.imageRect.minX,y:outputHeight-geometry.imageRect.maxY,width:width,height:height))
        for annotation in annotations.prefix(500) {
            let points = annotation.points.prefix(10000).filter { $0.x.isFinite && $0.y.isFinite }.map { point -> CGPoint in
                let p = geometry.originalToCanvas(CGPoint(x:min(17,max(-16,point.x)),y:min(17,max(-16,point.y))))
                return CGPoint(x:p.x,y:outputHeight-p.y)
            }
            guard let first = points.first else { continue }; let last = points.last ?? first
            let stroke = annotation.strokeWidth.isFinite ? min(100*unit,max(unit,annotation.strokeWidth)) : 4*unit
            let font = annotation.fontSize.isFinite ? min(300*unit,max(8*unit,annotation.fontSize)) : 28*unit
            annotation.color.setStroke(); annotation.fillColor.setFill()
            let path = NSBezierPath(); path.lineWidth = stroke; path.lineCapStyle = .round; path.lineJoinStyle = .round
            func tip(at target:CGPoint, from start:CGPoint) {
                annotation.color.setFill(); annotation.color.setStroke()
                switch annotation.tipStyle {
                case .none: break
                case .dot: NSBezierPath(ovalIn:CGRect(x:target.x-stroke,y:target.y-stroke,width:stroke*2,height:stroke*2)).fill()
                case .arrow: arrowHead(path: path,from:start,to:target,length:max(12*unit,stroke*4)); path.stroke()
                }
            }
            switch annotation.kind {
            case .pen:
                path.move(to:first); for point in points.dropFirst() { path.line(to:point) }; if points.count == 1 { path.line(to:CGPoint(x:first.x+0.1*unit,y:first.y)) }; path.stroke()
            case .rectangle:
                let rect: CGRect
                if let size = validSize(annotation.size,width:width,height:height) { rect = CGRect(x:first.x,y:first.y-size.height,width:size.width,height:size.height) }
                else { rect = CGRect(x:min(first.x,last.x),y:min(first.y,last.y),width:abs(first.x-last.x),height:abs(first.y-last.y)) }
                path.appendRect(rect); path.fill(); path.stroke()
            case .arrow:
                path.move(to:first); path.line(to:last); path.stroke(); tip(at:last,from:first)
            case .text, .callout:
                let attributes: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:font,weight:.semibold),.foregroundColor:annotation.textColor]
                let text = String(annotation.text.prefix(4000)) as NSString
                let normalized = textBounds(annotation:annotation,imageSize:CGSize(width:width,height:height),geometryScale:unit)
                let origin = geometry.originalToCanvas(normalized.origin)
                let bounds = CGRect(x:origin.x,y:outputHeight-origin.y-normalized.height*height,width:normalized.width*width,height:normalized.height*height)
                if annotation.kind == .callout {
                    let balloon = bounds.insetBy(dx:-8*unit,dy:-5*unit)
                    let target = points.count > 1 ? last : CGPoint(x:balloon.midX+20*unit,y:balloon.minY-28*unit)
                    if !balloon.contains(target) {
                        let center = CGPoint(x:balloon.midX,y:balloon.midY), dx = target.x-balloon.midX, dy = target.y-balloon.midY
                        let factor = min(balloon.width/2/max(abs(dx),0.001*unit),balloon.height/2/max(abs(dy),0.001*unit))
                        let join = CGPoint(x:center.x+dx*factor,y:center.y+dy*factor)
                        switch annotation.tailStyle {
                        case .speech:
                            let horizontal = abs(join.y-center.y) >= balloon.height/2-0.1*unit
                            let half = min(10*unit,horizontal ? balloon.width/4 : balloon.height/4)
                            path.move(to:CGPoint(x:join.x-(horizontal ? half : 0),y:join.y-(horizontal ? 0 : half)))
                            path.line(to:target); path.line(to:CGPoint(x:join.x+(horizontal ? half : 0),y:join.y+(horizontal ? 0 : half))); path.close(); path.fill(); path.stroke()
                        case .straight: path.move(to:join); path.line(to:target); path.stroke()
                        case .elbow: path.move(to:join); path.line(to:CGPoint(x:target.x,y:join.y)); path.line(to:target); path.stroke()
                        }
                        tip(at:target,from:annotation.tailStyle == .elbow ? CGPoint(x:target.x,y:join.y) : join)
                    }
                    annotation.fillColor.setFill(); annotation.color.setStroke()
                    let box = NSBezierPath(roundedRect:balloon,xRadius:6*unit,yRadius:6*unit); box.fill(); let border = NSBezierPath(roundedRect:balloon.insetBy(dx:stroke/2,dy:stroke/2),xRadius:6*unit,yRadius:6*unit); border.lineWidth = stroke; border.stroke()
                }
                text.draw(in:bounds,withAttributes:attributes)
            }
        }
        graphics.flushGraphics()
        let result = NSImage(size:geometry.size); result.addRepresentation(bitmap); return result
    }
    /// Shared layout in normalized, top-left ORIGINAL image coordinates. No canvas-dependent clamping.
    static func textBounds(annotation:CaptureAnnotation,imageSize:CGSize,geometryScale:CGFloat = 1) -> CGRect {
        guard imageSize.width > 0,imageSize.height > 0, imageSize.width.isFinite,imageSize.height.isFinite,
              let point = annotation.points.first,point.x.isFinite,point.y.isFinite else { return .zero }
        let unit = geometryScale.isFinite && geometryScale > 0 ? geometryScale : 1
        let font = annotation.fontSize.isFinite ? min(300*unit,max(8*unit,annotation.fontSize)) : 28*unit
        let measured = (String(annotation.text.prefix(4000)) as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:font,weight:.semibold)])
        let size = validSize(annotation.size,width:imageSize.width,height:imageSize.height) ?? measured
        return CGRect(x:point.x,y:point.y,width:size.width/imageSize.width,height:size.height/imageSize.height)
    }
    /// Text/callout body excludes the leader; other tools include their stroked bounds.
    static func bodyBounds(annotation:CaptureAnnotation,imageSize:CGSize,geometryScale:CGFloat = 1) -> CGRect {
        guard imageSize.width > 0,imageSize.height > 0,imageSize.width.isFinite,imageSize.height.isFinite else { return .zero }
        let unit = geometryScale.isFinite && geometryScale > 0 ? geometryScale : 1
        if annotation.kind == .text || annotation.kind == .callout {
            let text = textBounds(annotation:annotation,imageSize:imageSize,geometryScale:unit)
            return annotation.kind == .callout ? text.insetBy(dx:-8*unit/imageSize.width,dy:-5*unit/imageSize.height) : text
        }
        let points = annotation.points.prefix(10000).filter { $0.x.isFinite && $0.y.isFinite }
        guard let first = points.first else { return .zero }
        var bounds:CGRect
        if annotation.kind == .rectangle,let size = validSize(annotation.size,width:imageSize.width,height:imageSize.height) {
            bounds = CGRect(x:first.x,y:first.y,width:size.width/imageSize.width,height:size.height/imageSize.height)
        } else {
            let xs = points.map(\.x), ys = points.map(\.y)
            bounds = CGRect(x:xs.min()!,y:ys.min()!,width:xs.max()!-xs.min()!,height:ys.max()!-ys.min()!)
        }
        let stroke = annotation.strokeWidth.isFinite ? min(100*unit,max(unit,annotation.strokeWidth)) : 4*unit
        if annotation.kind == .arrow,let last = points.last {
            if annotation.tipStyle == .dot { bounds = bounds.union(CGRect(x:last.x-stroke/imageSize.width,y:last.y-stroke/imageSize.height,width:2*stroke/imageSize.width,height:2*stroke/imageSize.height)) }
            if annotation.tipStyle == .arrow {
                let angle = atan2((last.y-first.y)*imageSize.height,(last.x-first.x)*imageSize.width), length = max(12*unit,stroke*4)
                for offset in [-CGFloat.pi/6,CGFloat.pi/6] {
                    let point = CGPoint(x:last.x-length*cos(angle+offset)/imageSize.width,y:last.y-length*sin(angle+offset)/imageSize.height)
                    bounds = CGRect(x:min(bounds.minX,point.x),y:min(bounds.minY,point.y),width:max(bounds.maxX,point.x)-min(bounds.minX,point.x),height:max(bounds.maxY,point.y)-min(bounds.minY,point.y))
                }
            }
        }
        return bounds.insetBy(dx:-stroke/2/imageSize.width,dy:-stroke/2/imageSize.height)
    }
    private static func validSize(_ size:CGSize?,width:CGFloat,height:CGFloat) -> CGSize? {
        guard let size, size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        return CGSize(width:min(32,size.width)*width,height:min(32,size.height)*height)
    }
    private static func arrowHead(path:NSBezierPath,from first:CGPoint,to last:CGPoint,length:CGFloat) {
        let angle = atan2(last.y-first.y,last.x-first.x)
        for offset in [-CGFloat.pi/6,CGFloat.pi/6] { path.move(to:last); path.line(to:CGPoint(x:last.x-length*cos(angle+offset),y:last.y-length*sin(angle+offset))) }
    }
    static func png(_ image:NSImage) -> Data? {
        guard let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil) else { return nil }
        return NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
    }
}
