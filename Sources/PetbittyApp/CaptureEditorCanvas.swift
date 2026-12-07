import AppKit
import SwiftUI

/// Only this small header grip initiates a native window drag.
struct CaptureHeaderGrip: NSViewRepresentable {
    func makeNSView(context: Context) -> CaptureHeaderDragView { CaptureHeaderDragView() }
    func updateNSView(_ view: CaptureHeaderDragView, context: Context) {}
}
final class CaptureHeaderDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

struct CaptureAnnotationCanvas: NSViewRepresentable {
    let image: NSImage
    var sourcePixelWidth: CGFloat = 1
    var enabled = true
    var selecting = false
    var annotations: [CaptureAnnotation] = []
    var canvas = CaptureCanvasOptions()
    var selectedID: UUID?
    let tool: CaptureAnnotation.Kind
    let text: String
    let color: NSColor
    let stroke: Double
    let fontSize: Double
    var select: ((UUID?) -> Void)?
    var change: (([CaptureAnnotation]) -> Void)?
    let add: (CaptureAnnotation) -> Void
    func makeNSView(context: Context) -> CaptureDrawingView { CaptureDrawingView() }
    func updateNSView(_ view: CaptureDrawingView, context: Context) {
        view.image=image; view.sourcePixelWidth=sourcePixelWidth;view.enabled=enabled;view.selecting=selecting
        view.annotations=annotations;view.canvas=canvas;view.selectedID=selectedID;view.tool=tool;view.text=text
        view.ink=color;view.stroke=stroke;view.fontSize=fontSize;view.add=add;view.select=select;view.change=change;view.needsDisplay=true
    }
}

/// The original image coordinate system is retained even when the canvas grows.
final class CaptureDrawingView: NSView {
    var image: NSImage?
    var sourcePixelWidth: CGFloat = 0
    var enabled = true
    var selecting = false
    var annotations: [CaptureAnnotation] = []
    var canvas = CaptureCanvasOptions()
    var selectedID: UUID?
    var tool: CaptureAnnotation.Kind = .pen
    var text = ""
    var ink: NSColor = .systemOrange
    var stroke: Double = 5
    var fontSize: Double = 28
    var add: ((CaptureAnnotation)->Void)?
    var select: ((UUID?)->Void)?
    var change: (([CaptureAnnotation])->Void)?
    private var points: [CGPoint] = []
    private var draft: [CaptureAnnotation]?
    private var start: CGPoint = .zero
    private enum Action { case move, resize(Int), tail }
    private var action: Action?
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var originalSize: CGSize {
        guard let image else { return CGSize(width:1,height:1) }
        let width=sourcePixelWidth > 1 ? sourcePixelWidth : image.size.width
        return CGSize(width:width,height:width*image.size.height/max(1,image.size.width))
    }
    private var geometry: CaptureCanvasGeometry? { CaptureCanvasGeometry(imageSize:originalSize,canvas:canvas) }
    var imageRect: CGRect {
        guard let size=geometry?.size else { return .zero }
        let scale=min(bounds.width/size.width,bounds.height/size.height)
        return CGRect(x:(bounds.width-size.width*scale)/2,y:(bounds.height-size.height*scale)/2,width:size.width*scale,height:size.height*scale)
    }
    func displayPoint(_ point: CGPoint) -> CGPoint {
        guard let geometry else {return .zero};let p=geometry.originalToCanvas(point),r=imageRect
        return CGPoint(x:r.minX+p.x*r.width/geometry.size.width,y:r.minY+p.y*r.height/geometry.size.height)
    }
    private func normalized(_ event:NSEvent)->CGPoint {
        guard let geometry else {return .zero};let p=convert(event.locationInWindow,from:nil),r=imageRect
        return geometry.canvasToOriginal(CGPoint(x:(p.x-r.minX)*geometry.size.width/max(1,r.width),y:(p.y-r.minY)*geometry.size.height/max(1,r.height)))
    }
    func annotationBounds(_ annotation:CaptureAnnotation)->CGRect {
        let body=CaptureRenderer.bodyBounds(annotation:annotation,imageSize:originalSize)
        let first=displayPoint(body.origin),last=displayPoint(CGPoint(x:body.maxX,y:body.maxY))
        return CGRect(x:first.x,y:first.y,width:last.x-first.x,height:last.y-first.y)
    }
    private func corners(_ r:CGRect)->[CGPoint] {[CGPoint(x:r.minX,y:r.minY),CGPoint(x:r.maxX,y:r.minY),CGPoint(x:r.maxX,y:r.maxY),CGPoint(x:r.minX,y:r.maxY)]}
    override func mouseDown(with event:NSEvent) {
        guard enabled,imageRect.contains(convert(event.locationInWindow,from:nil)) else{return}
        window?.makeFirstResponder(self);start=normalized(event);points=[];draft=nil;action=nil
        if selecting {
            let location=convert(event.locationInWindow,from:nil)
            if let a=annotations.first(where:{$0.id == selectedID}) {
                if a.kind == .callout,let target=a.points.dropFirst().first,hypot(displayPoint(target).x-location.x,displayPoint(target).y-location.y)<10 {action = .tail}
                if action == nil,let index=corners(annotationBounds(a)).firstIndex(where:{hypot($0.x-location.x,$0.y-location.y)<9}) {action = .resize(index)}
            }
            if action == nil {
                selectedID=annotations.reversed().first(where:{annotationBounds($0).insetBy(dx:-7,dy:-7).contains(location)})?.id
                select?(selectedID);if selectedID != nil {action = .move}
            }
            if action != nil {draft=annotations}
        } else {points=[start]}
        needsDisplay=true
    }
    override func mouseDragged(with event:NSEvent) {
        let p=normalized(event)
        if let action,let index=annotations.firstIndex(where:{$0.id == selectedID}) {
            var value=annotations[index];let dx=p.x-start.x,dy=p.y-start.y
            switch action {
            case .tail:
                if value.points.count>1 {value.points[1]=p} else {value.points.append(p)}
            case .move:
                if value.kind == .callout {value.points[0]=CGPoint(x:value.points[0].x+dx,y:value.points[0].y+dy)}
                else {value.points=value.points.map{CGPoint(x:$0.x+dx,y:$0.y+dy)}}
            case .resize(let corner):
                let rect=annotationBounds(value),other=corners(rect)[(corner+2)%4]
                guard let geometry else{return};let r=imageRect
                let anchor=geometry.canvasToOriginal(CGPoint(x:(other.x-r.minX)*geometry.size.width/r.width,y:(other.y-r.minY)*geometry.size.height/r.height))
                let origin=CGPoint(x:min(anchor.x,p.x),y:min(anchor.y,p.y)),size=CGSize(width:max(0.005,abs(p.x-anchor.x)),height:max(0.005,abs(p.y-anchor.y)))
                if value.kind == .text || value.kind == .callout {
                    let body=CaptureRenderer.bodyBounds(annotation:value,imageSize:originalSize)
                    let text=CaptureRenderer.textBounds(annotation:value,imageSize:originalSize)
                    let insetX=text.minX-body.minX,insetY=text.minY-body.minY
                    value.points[0]=CGPoint(x:origin.x+insetX,y:origin.y+insetY)
                    value.size=CGSize(width:max(1/originalSize.width,size.width-insetX*2),height:max(1/originalSize.height,size.height-insetY*2))
                }
                else {
                    let old=value.points
                    let body=CaptureRenderer.bodyBounds(annotation:value,imageSize:originalSize)
                    let minX=old.map(\.x).min() ?? 0,minY=old.map(\.y).min() ?? 0
                    let rawWidth=value.kind == .rectangle ? (value.size?.width ?? ((old.map(\.x).max() ?? 0)-minX)) : ((old.map(\.x).max() ?? 0)-minX)
                    let rawHeight=value.kind == .rectangle ? (value.size?.height ?? ((old.map(\.y).max() ?? 0)-minY)) : ((old.map(\.y).max() ?? 0)-minY)
                    let left=minX-body.minX,top=minY-body.minY,right=body.maxX-minX-rawWidth,bottom=body.maxY-minY-rawHeight
                    let innerOrigin=CGPoint(x:origin.x+left,y:origin.y+top)
                    let innerSize=CGSize(width:max(0.001,size.width-left-right),height:max(0.001,size.height-top-bottom))
                    if value.kind == .rectangle {
                        value.points=[innerOrigin,CGPoint(x:innerOrigin.x+innerSize.width,y:innerOrigin.y+innerSize.height)];value.size=nil
                    } else {
                        value.points=old.map{CGPoint(x:innerOrigin.x+($0.x-minX)/max(0.001,rawWidth)*innerSize.width,y:innerOrigin.y+($0.y-minY)/max(0.001,rawHeight)*innerSize.height)}
                    }
                }
            }
            draft=annotations;draft?[index]=value
        } else if !points.isEmpty {
            if tool == .pen {if points.count<10000 {points.append(p)}} else {points=Array(points.prefix(1))+[p]}
        }
        needsDisplay=true
    }
    override func mouseUp(with event:NSEvent) {
        defer {points=[];draft=nil;action=nil;needsDisplay=true}
        if let draft {change?(draft);return}
        guard !points.isEmpty else{return}
        if tool == .text || tool == .callout {guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}}
        else {guard points.count>1 else{return}}
        if tool == .callout,points.count == 1 {points.append(CGPoint(x:points[0].x+0.15,y:points[0].y+0.15))}
        add?(CaptureAnnotation(kind:tool,points:points,text:text,color:ink,strokeWidth:stroke,fontSize:fontSize))
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117,let selectedID {change?(annotations.filter{$0.id != selectedID});self.selectedID=nil;select?(nil)}
        else if event.keyCode == 53 {points=[];draft=nil;action=nil;select?(nil);needsDisplay=true}
        else {super.keyDown(with:event)}
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor(calibratedWhite:0.95,alpha:1).setFill();bounds.fill()
        let rect=imageRect
        NSGraphicsContext.saveGraphicsState();NSBezierPath(rect:rect).addClip()
        let cell:CGFloat=12
        for row in 0...Int(max(0,rect.height)/cell) {for col in 0...Int(max(0,rect.width)/cell) where (row+col)%2 == 0 {
            NSColor(calibratedWhite:0.85,alpha:1).setFill();CGRect(x:rect.minX+CGFloat(col)*cell,y:rect.minY+CGFloat(row)*cell,width:cell,height:cell).fill()
        }}
        if let source=image {
            var image=source
            if let geometry {
                let desired=min(1,CGFloat(CapturePreviewSurface.maximumDimension)/max(geometry.size.width,geometry.size.height))
                let current=source.size.width/max(1,originalSize.width)
                if current>desired+0.0001,let bounded=CapturePreviewSurface.downsample(source,limit:max(source.size.width,source.size.height)*desired/current) {image=bounded.0}
            }
            let factor=image.size.width/max(1,originalSize.width)
            var values=draft ?? annotations
            if !points.isEmpty {values.append(CaptureAnnotation(kind:tool,points:points,text:text,color:ink,strokeWidth:stroke,fontSize:fontSize))}
            var options=canvas;options.paddingTop *= factor;options.paddingRight *= factor;options.paddingBottom *= factor;options.paddingLeft *= factor
            if let rendered=CaptureRenderer.render(image:image,annotations:CapturePreviewSurface.scaled(values,factor:factor),geometryScale:factor,canvas:options) {
                rendered.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let origin=displayPoint(.zero),end=displayPoint(CGPoint(x:1,y:1))
        NSColor.gray.withAlphaComponent(0.5).setStroke();let photoEdge=NSBezierPath(rect:CGRect(x:origin.x,y:origin.y,width:end.x-origin.x,height:end.y-origin.y));photoEdge.lineWidth=0.5;photoEdge.stroke()
        if let a=(draft ?? annotations).first(where:{$0.id == selectedID}) {
            let r=annotationBounds(a);NSColor.systemOrange.setStroke();let path=NSBezierPath(rect:r.insetBy(dx:-2,dy:-2));path.lineWidth=1;path.stroke()
            for p in corners(r) {NSColor.white.setFill();let handle=NSBezierPath(roundedRect:CGRect(x:p.x-4,y:p.y-4,width:8,height:8),xRadius:2,yRadius:2);handle.fill();handle.stroke()}
            if a.kind == .callout,let tail=a.points.dropFirst().first {let p=displayPoint(tail);NSColor.systemOrange.setFill();NSBezierPath(ovalIn:CGRect(x:p.x-5,y:p.y-5,width:10,height:10)).fill()}
        }
    }
}
