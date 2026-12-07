import AppKit

@main struct CaptureChecks {
    @MainActor static func main() async throws {
        let geometry = try CaptureGeometry(screenFrame: CGRect(x: -1440, y: 200, width: 1440, height: 900), selection: CGRect(x: -1400, y: 300, width: 200, height: 100), scale: 2)
        precondition(geometry.sourceRect == CGRect(x: 40, y: 700, width: 200, height: 100), "display-local top-left crop")
        precondition(geometry.pixelWidth == 400 && geometry.pixelHeight == 200, "Retina crop dimensions")
        let cropped = try CaptureGeometry(screenFrame:CGRect(x:-1000,y:500,width:1000,height:800),selection:nil,scale:2,excludedTopInset:40)
        assert(cropped.sourceRect == CGRect(x:0,y:40,width:1000,height:760) && cropped.pixelHeight == 1520)
        let inside = try CaptureGeometry(screenFrame:CGRect(x:100,y:-800,width:1000,height:800),selection:CGRect(x:200,y:-200,width:200,height:180),scale:2,excludedTopInset:40)
        assert(inside.sourceRect == CGRect(x:100,y:40,width:200,height:160))
        do { _ = try CaptureGeometry(screenFrame: CGRect(x: 0,y: 0,width: 100,height: 100), selection: CGRect(x: 200,y: 0,width: 20,height: 20), scale: 1); fatalError("outside selection accepted") } catch {}
        let image = NSImage(size: NSSize(width: 200, height: 100)); image.lockFocus(); NSColor.white.setFill(); NSRect(x: 0,y: 0,width: 200,height: 100).fill(); image.unlockFocus()
        let annotation = CaptureAnnotation(kind: .rectangle, points: [CGPoint(x: 0.1,y: 0.1),CGPoint(x: 0.8,y: 0.8)], color: .red, strokeWidth: 8)
        let rendered = CaptureRenderer.render(image: image, annotations: [annotation])!
        let plainData = CaptureRenderer.png(image)!, markedData = CaptureRenderer.png(rendered)!
        precondition(plainData != markedData, "annotation must appear in exported pixels")
        for kind in CaptureAnnotation.Kind.allCases {
            let mark = CaptureAnnotation(kind: kind,points: [CGPoint(x: 0.1,y: 0.1),CGPoint(x: 0.7,y: 0.7)],text: "NOTE",color: .blue)
            precondition(CaptureRenderer.png(CaptureRenderer.render(image: image,annotations: [mark])!) != plainData,"each annotation tool renders: \(kind)")
        }
        let ocrImage = NSImage(size: NSSize(width: 600,height: 120)); ocrImage.lockFocus()
        NSColor.white.setFill(); NSRect(x: 0,y: 0,width: 600,height: 120).fill()
        ("PETBITTY CAPTURE" as NSString).draw(at: CGPoint(x: 20,y: 35),withAttributes: [.font:NSFont.systemFont(ofSize: 42),.foregroundColor:NSColor.black]); ocrImage.unlockFocus()
        let text = try await CaptureEngine.recognize(ocrImage.cgImage(forProposedRect: nil,context: nil,hints: nil)!)
        precondition(text.contains("PETBITTY"),"OCR operates locally on generated pixels")
        let callout = CaptureAnnotation(kind: .callout,points: [CGPoint(x: 0.1,y: 0.1),CGPoint(x: 0.8,y: 0.9)],text: "Hi",color: .red,fontSize: 18)
        let calloutBitmap = NSBitmapImageRep(cgImage: CaptureRenderer.render(image: image,annotations: [callout])!.cgImage(forProposedRect: nil,context: nil,hints: nil)!)
        var coloredTailPixels = 0
        for y in Int(CGFloat(calloutBitmap.pixelsHigh)*0.7)..<Int(CGFloat(calloutBitmap.pixelsHigh)*0.9) {
            for x in Int(CGFloat(calloutBitmap.pixelsWide)*0.6)..<Int(CGFloat(calloutBitmap.pixelsWide)*0.8) {
                let pixel = calloutBitmap.colorAt(x: x,y: y)!.usingColorSpace(.deviceRGB)!
                if pixel.redComponent > 0.8 && pixel.greenComponent < 0.3 { coloredTailPixels += 1 }
            }
        }
        precondition(coloredTailPixels > 0,"callout includes colored pointer beyond its text box")
        let scaledCallout = CaptureRenderer.render(image: image,annotations: [callout],geometryScale: 0.5)!
        let scaledBitmap = NSBitmapImageRep(cgImage: scaledCallout.cgImage(forProposedRect: nil,context: nil,hints: nil)!)
        let paddingX = Int(CGFloat(calloutBitmap.pixelsWide)*0.1)-6, paddingY = Int(CGFloat(calloutBitmap.pixelsHigh)*0.1)+12
        let fullPadding = calloutBitmap.colorAt(x: paddingX,y: paddingY)!.usingColorSpace(.deviceRGB)!
        let halfPadding = scaledBitmap.colorAt(x: paddingX,y: paddingY)!.usingColorSpace(.deviceRGB)!
        precondition(fullPadding.greenComponent < 0.3 && halfPadding.greenComponent > 0.8,"preview geometry scales callout padding")
        let stopGate = CaptureRecordingStopGate()
        let counter = CaptureTestCounter()
        let resultURL = URL(fileURLWithPath: "/synthetic/no-screen.mov")
        let firstStop = stopGate.task { await counter.increment(); return resultURL }
        let secondStop = stopGate.task { fatalError("must not finalize twice") }
        let firstResult = try await firstStop.value, secondResult = try await secondStop.value
        precondition(firstResult == resultURL && secondResult == resultURL)
        let calls = await counter.value
        precondition(calls == 1,"repeated stop finalizes exactly once")
        let store = CaptureStore()
        precondition(store.items.isEmpty && !store.recording, "initialization must not capture")
        for _ in 0..<15 { store.addImage(image) }
        precondition(store.items.count == CaptureStore.maximumItems, "bounded session history")
        let item = store.current!; store.pin(item)
        precondition(store.current!.isPinned, "pin marks session image")
        store.updateAnnotations([annotation], for: item)
        precondition(store.current!.annotations.count == 1, "editing updates current")
        store.updateAnnotations(Array(repeating: annotation,count: 600),for: item)
        precondition(store.current!.annotations.count == 500,"annotation history bounded")
        store.remove(store.current!)
        precondition(!store.items.contains(where: { $0.id == item.id }), "discard removes image")
        store.cleanup()
        store.addImage(image)
        precondition(store.items.isEmpty && store.current == nil,"completed cleanup rejects late screenshot results")
        print("Capture checks passed: multi-display crop/scale, rejection, all annotation exports, pointer pixels, idempotent recording stop, synthetic local OCR, inert init, bounds, session pin/edit/discard")
    }
}

private actor CaptureTestCounter { var value = 0; func increment() { value += 1 } }
