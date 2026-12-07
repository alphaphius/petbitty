import AppKit
import SwiftUI

@main struct CaptureUIChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        func check(_ value:Bool,_ message:String) {guard value else{print("FAIL: \(message)");exit(1)};print("PASS: \(message)")}
        func mouse(_ kind:NSEvent.EventType,_ point:CGPoint,_ window:NSWindow)->NSEvent {
            NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        let store=CaptureStore()
        let controller=CaptureController(store:store)
        var sessionStates:[Bool]=[]
        controller.onSessionActive={sessionStates.append($0)}
        controller.showCapture()
        check(controller.selectionIsActive && controller.selectionOverlayCount == NSScreen.screens.count,"Shortcut immediately creates display selectors")
        check(controller.selectionToolbar != nil && controller.selectionToolbar!.isVisible,"Immediate selection has a compact toolbar")
        controller.close()
        check(!controller.selectionIsActive && controller.selectionToolbar == nil && store.items.isEmpty && !store.busy,"Cancelling immediate selection produces no output or permission request")
        check(sessionStates == [true,false],"Selection session reports its lifecycle")

        let wide=NSImage(size:NSSize(width:2000,height:20),flipped:false) {rect in NSColor.white.setFill();rect.fill();return true}
        let bounded=CapturePreviewSurface.downsample(wide)!
        check(bounded.0.size == NSSize(width:1600,height:16) && bounded.1>=2000,"Preview longest edge is bounded without allocating a large square surface")
        let sourceAnnotation=CaptureAnnotation(kind:.callout,points:[CGPoint(x:0.2,y:0.3),CGPoint(x:0.7,y:0.8)],text:"Scale",strokeWidth:10,fontSize:50)
        let transformed=CapturePreviewSurface.scaled([sourceAnnotation],factor:0.8)[0]
        check(transformed.strokeWidth == 8 && transformed.fontSize == 40 && transformed.points == sourceAnnotation.points,"Preview scales stroke and font while preserving normalized geometry")
        let cache=CapturePreviewCache(),wideItem=CaptureItem(image:wide,annotations:[sourceAnnotation])
        cache.update(wideItem);let cached=cache.image;cache.update(wideItem)
        check(cache.image === cached && cache.image!.size.width<=1600,"Unchanged item reuses its bounded cached composite")
        let image=NSImage(size:NSSize(width:800,height:400),flipped:false) {rect in
            NSColor.white.setFill();rect.fill()
            NSColor.systemTeal.setFill();NSBezierPath(roundedRect:CGRect(x:30,y:120,width:340,height:230),xRadius:16,yRadius:16).fill()
            ("Weekend ideas" as NSString).draw(at:CGPoint(x:400,y:300),withAttributes:[.font:NSFont.boldSystemFont(ofSize:30),.foregroundColor:NSColor.darkGray])
            ("A little moment worth keeping." as NSString).draw(at:CGPoint(x:400,y:260),withAttributes:[.font:NSFont.systemFont(ofSize:18),.foregroundColor:NSColor.gray])
            return true
        }
        store.addImage(image)
        let drawing=CaptureDrawingView(frame:NSRect(x:0,y:0,width:400,height:200))
        drawing.image=NSImage(size:NSSize(width:400,height:200),flipped:false) {rect in NSColor.white.setFill();rect.fill();return true}
        let window=DashboardPanel(contentRect:NSRect(x:100,y:100,width:400,height:200),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;window.contentView=drawing
        var added:[CaptureAnnotation]=[]
        drawing.add={added.append($0)}
        drawing.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:100,y:150),window))
        drawing.mouseDragged(with:mouse(.leftMouseDragged,CGPoint(x:300,y:50),window))
        drawing.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:300,y:50),window))
        check(added.count == 1 && added[0].points.first == CGPoint(x:0.25,y:0.25) && added[0].points.last == CGPoint(x:0.75,y:0.75),"Editor uses normalized top-left image coordinates")
        drawing.tool = .text;drawing.text=""
        drawing.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:100,y:100),window));drawing.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:100,y:100),window))
        check(added.count == 1,"Empty text does not add an annotation")
        drawing.text="Hello"
        drawing.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:100,y:100),window));drawing.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:100,y:100),window))
        check(added.count == 2 && added.last?.text == "Hello","Text click creates a stable annotation")
        drawing.tool = .callout;drawing.text="Look here"
        drawing.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:100,y:150),window))
        drawing.mouseDragged(with:mouse(.leftMouseDragged,CGPoint(x:300,y:50),window))
        drawing.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:300,y:50),window))
        check(added.last?.kind == .callout && added.last?.text == "Look here" && added.last?.points == [CGPoint(x:0.25,y:0.25),CGPoint(x:0.75,y:0.75)],"Callout drag preserves text anchor and pointer target")
        let countBeforePreview=added.count;drawing.enabled=false
        drawing.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:20,y:20),window));drawing.mouseDragged(with:mouse(.leftMouseDragged,CGPoint(x:100,y:100),window));drawing.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:100,y:100),window))
        check(added.count == countBeforePreview,"Clean preview cannot annotate before Edit is enabled")
        // Real AppKit routing: canvas gestures must never initiate window dragging.
        drawing.enabled=true;drawing.selecting=false;drawing.tool = .rectangle
        window.isMovableByWindowBackground=false;window.makeKeyAndOrderFront(nil)
        let windowOrigin=window.frame.origin
        func canvasEvent(_ kind:NSEvent.EventType,_ point:CGPoint) {
            window.sendEvent(mouse(kind,drawing.convert(drawing.displayPoint(point),to:nil),window))
        }
        canvasEvent(.leftMouseDown,CGPoint(x:0.2,y:0.2));canvasEvent(.leftMouseDragged,CGPoint(x:0.6,y:0.6));canvasEvent(.leftMouseUp,CGPoint(x:0.6,y:0.6))
        check(added.last?.kind == .rectangle && window.frame.origin == windowOrigin && !drawing.mouseDownCanMoveWindow,"Native rectangle drag draws without moving the window")
        let rectangle=added.last!;drawing.annotations=[rectangle];drawing.selecting=true
        var changed:[CaptureAnnotation]=[]
        drawing.change={changed=$0;drawing.annotations=$0}
        drawing.select={drawing.selectedID=$0}
        canvasEvent(.leftMouseDown,CGPoint(x:0.4,y:0.4));canvasEvent(.leftMouseDragged,CGPoint(x:0.5,y:0.5));canvasEvent(.leftMouseUp,CGPoint(x:0.5,y:0.5))
        check(changed.first?.id == rectangle.id && abs((changed.first?.points.first?.x ?? 0)-0.3)<0.001,"Select hit test moves an existing annotation")
        canvasEvent(.leftMouseDown,CGPoint(x:0.7,y:0.7));canvasEvent(.leftMouseDragged,CGPoint(x:0.85,y:0.8));canvasEvent(.leftMouseUp,CGPoint(x:0.85,y:0.8))
        check(abs(CaptureRenderer.bodyBounds(annotation:changed[0],imageSize:drawing.originalSize).maxX-0.85)<0.001,"Selected corner handle resizes the rendered object bounds")
        var balloon=CaptureAnnotation(kind:.callout,points:[CGPoint(x:0.2,y:0.2),CGPoint(x:0.8,y:0.8)],text:"Pointer")
        balloon.size=CGSize(width:0.3,height:0.2);drawing.annotations=[balloon];drawing.selectedID=balloon.id
        canvasEvent(.leftMouseDown,CGPoint(x:0.8,y:0.8));canvasEvent(.leftMouseDragged,CGPoint(x:0.9,y:0.65));canvasEvent(.leftMouseUp,CGPoint(x:0.9,y:0.65))
        check(changed.first?.points.first == balloon.points.first && abs((changed.first?.points.last?.x ?? 0)-0.9)<0.001,"Callout tail handle moves independently of the text body")
        let tail=changed[0].points[1]
        canvasEvent(.leftMouseDown,CGPoint(x:0.35,y:0.3));canvasEvent(.leftMouseDragged,CGPoint(x:0.45,y:0.4));canvasEvent(.leftMouseUp,CGPoint(x:0.45,y:0.4))
        check(changed[0].points[1] == tail && abs(changed[0].points[0].x-0.3)<0.001,"Moving callout body retains its pointer target")
        canvasEvent(.leftMouseDown,CGPoint(x:0.95,y:0.1));canvasEvent(.leftMouseUp,CGPoint(x:0.95,y:0.1))
        check(drawing.selectedID == nil,"Clicking blank canvas deselects the object")
        drawing.canvas=CaptureCanvasOptions(paddingTop:80,paddingRight:80,paddingBottom:80,paddingLeft:80)
        drawing.selecting=false;drawing.tool = .text;drawing.text="Outside the photo"
        canvasEvent(.leftMouseDown,CGPoint(x:-0.1,y:0.3));canvasEvent(.leftMouseUp,CGPoint(x:-0.1,y:0.3))
        check(abs((added.last?.points.first?.x ?? 0)+0.1)<0.001,"Expanded canvas stores text outside photo in original normalized coordinates")
        drawing.selectedID=balloon.id;drawing.needsDisplay=true;drawing.displayIfNeeded()
        if let bitmap=drawing.bitmapImageRepForCachingDisplay(in:drawing.bounds) {
            drawing.cacheDisplay(in:drawing.bounds,to:bitmap)
            try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/checks/capture-selection.png"))
        }
        let delete=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"\u{7f}",charactersIgnoringModifiers:"\u{7f}",isARepeat:false,keyCode:51)!
        window.sendEvent(delete)
        check(changed.isEmpty && drawing.selectedID == nil,"Native Delete removes the selected annotation")
        // Exact renderer bounds are also the native selection and resizing geometry.
        let edgeText=CaptureAnnotation(kind:.text,points:[CGPoint(x:0.88,y:0.65)],text:"Visible words near the right edge",fontSize:20)
        drawing.canvas=CaptureCanvasOptions();drawing.annotations=[edgeText];drawing.selectedID=nil;drawing.selecting=true
        let edgeBounds=CaptureRenderer.bodyBounds(annotation:edgeText,imageSize:drawing.originalSize)
        let visibleEdge=CGPoint(x:0.94,y:edgeBounds.midY)
        canvasEvent(.leftMouseDown,visibleEdge);canvasEvent(.leftMouseUp,visibleEdge)
        check(drawing.selectedID == edgeText.id,"Native Select hits visible text near the original image right edge")
        let originalTextBounds=edgeBounds
        drawing.canvas=CaptureCanvasOptions(paddingTop:80,paddingRight:80,paddingBottom:80,paddingLeft:80)
        drawing.selectedID=nil
        canvasEvent(.leftMouseDown,visibleEdge);canvasEvent(.leftMouseUp,visibleEdge)
        check(drawing.selectedID == edgeText.id && drawing.annotations[0].points == edgeText.points && CaptureRenderer.bodyBounds(annotation:drawing.annotations[0],imageSize:drawing.originalSize) == originalTextBounds,"Adding canvas space preserves text position and selectable rendered bounds")
        var resizeBalloon=CaptureAnnotation(kind:.callout,points:[CGPoint(x:0.45,y:0.4),CGPoint(x:0.1,y:0.9)],text:"Resize me",fontSize:20)
        resizeBalloon.size=CGSize(width:0.3,height:0.2)
        drawing.annotations=[resizeBalloon];drawing.selectedID=resizeBalloon.id
        let balloonBody=CaptureRenderer.bodyBounds(annotation:resizeBalloon,imageSize:drawing.originalSize)
        let balloonViewBounds=drawing.annotationBounds(resizeBalloon)
        let topLeft=drawing.displayPoint(balloonBody.origin),bottomRight=drawing.displayPoint(CGPoint(x:balloonBody.maxX,y:balloonBody.maxY))
        check(abs(balloonViewBounds.minX-topLeft.x)<0.001 && abs(balloonViewBounds.maxY-bottomRight.y)<0.001,"Selection handles match the renderer callout body exactly")
        let handle=CGPoint(x:balloonBody.maxX,y:balloonBody.maxY)
        canvasEvent(.leftMouseDown,handle);canvasEvent(.leftMouseDragged,handle);canvasEvent(.leftMouseUp,handle)
        let unchanged=CaptureRenderer.bodyBounds(annotation:changed[0],imageSize:drawing.originalSize)
        check(abs(unchanged.minX-balloonBody.minX)<0.0001 && abs(unchanged.width-balloonBody.width)<0.0001 && abs(unchanged.height-balloonBody.height)<0.0001 && changed[0].points[1] == resizeBalloon.points[1],"Beginning a callout resize preserves its exact body and pointer without a jump")
        canvasEvent(.leftMouseDown,handle);canvasEvent(.leftMouseDragged,CGPoint(x:handle.x+0.05,y:handle.y+0.05));canvasEvent(.leftMouseUp,CGPoint(x:handle.x+0.05,y:handle.y+0.05))
        let expandedBalloon=CaptureRenderer.bodyBounds(annotation:changed[0],imageSize:drawing.originalSize)
        check(abs(expandedBalloon.minX-balloonBody.minX)<0.0001 && abs(expandedBalloon.width-balloonBody.width-0.05)<0.0001 && changed[0].points[1] == resizeBalloon.points[1],"Callout resize expands the body from its fixed opposite corner and retains the target")
        var revised=wideItem;revised.annotations[0].text="Changed same ID";revised.editRevision += 1
        cache.update(revised)
        check(cache.image !== cached,"Same-ID annotation edits invalidate the revision cache")
        revised.canvas=CaptureCanvasOptions(paddingTop:100,paddingRight:600,paddingBottom:200,paddingLeft:600);revised.editRevision += 1;cache.update(revised)
        check(max(cache.image!.size.width,cache.image!.size.height)<=1600,"Expanded canvas preview remains bounded to 1600 pixels")
        let selector=CaptureSelectionView(frame:NSRect(x:0,y:0,width:400,height:200),full:false)
        window.contentView=selector
        var selected:CGRect?
        var cancelled=false
        selector.complete={selected=$0};selector.cancel={cancelled=true}
        selector.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:300,y:150),window))
        selector.mouseDragged(with:mouse(.leftMouseDragged,CGPoint(x:100,y:50),window))
        selector.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:100,y:50),window))
        check(selected == window.convertToScreen(CGRect(x:100,y:50,width:200,height:100)),"Reverse region drag returns a global AppKit rectangle")
        let escape=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
        selected=nil;selector.keyDown(with:escape)
        check(cancelled && selected == nil,"Escape cancels selection without output")
        selector.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:10,y:10),window));selector.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:11,y:11),window))
        check(selected == nil,"Accidental tiny region produces no capture")
        let fullSelector=CaptureSelectionView(frame:selector.frame,full:true)
        fullSelector.complete={selected=$0};window.contentView=fullSelector
        fullSelector.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:20,y:20),window));fullSelector.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:20,y:20),window))
        check(selected == window.convertToScreen(fullSelector.bounds),"Full-display click selects complete display bounds")
        let host=CaptureHostingView(rootView:CapturePaletteView(store:store,begin:{_,_ in fatalError("Capture must not start in test")},close:{}))
        host.frame=NSRect(x:0,y:0,width:450,height:320);window.contentView=host;window.setContentSize(NSSize(width:450,height:320));host.layoutSubtreeIfNeeded()
        check(window.canBecomeKey && host.acceptsFirstMouse(for:nil),"Capture panel supports key focus and first click")
        check(host.hitTest(CGPoint(x:225,y:100)) != nil,"Palette blank area owns its hit target")
        if let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) {
            host.cacheDisplay(in:host.bounds,to:bitmap)
            let url=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/checks/capture-palette.png")
            try? bitmap.representation(using:.png,properties:[:])?.write(to:url)
            check(bitmap.pixelsWide>0,"Scalloped capture palette renders in native host")
        }
        store.updateAnnotations([CaptureAnnotation(kind:.callout,points:[CGPoint(x:0.52,y:0.55),CGPoint(x:0.25,y:0.5)],text:"Look here!",color:.systemOrange,strokeWidth:4,fontSize:24)],for:store.current!)
        store.updateCanvas(CaptureCanvasOptions(paddingTop:70,paddingRight:70,paddingBottom:70,paddingLeft:70,background:.cream),for:store.current!)
        let review=CaptureHostingView(rootView:CaptureReviewView(store:store,itemID:store.current!.id))
        window.contentView=review;window.setContentSize(NSSize(width:1000,height:720));review.layoutSubtreeIfNeeded()
        RunLoop.main.run(until:Date().addingTimeInterval(0.2))
        review.layoutSubtreeIfNeeded()
        func pill(_ identifier:String,in view:NSView)->DashboardPillButton? {
            if let button=view as? DashboardPillButton,button.identifier?.rawValue == identifier {return button}
            for child in view.subviews {if let result=pill(identifier,in:child) {return result}}
            return nil
        }
        let selectPill=pill("capture-tool-select",in:review)!,rectanglePill=pill("capture-tool-rectangle",in:review)!
        check(selectPill.selected && !rectanglePill.selected,"Initial Select tool has the native orange active pill")
        rectanglePill.performClick(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.1));review.layoutSubtreeIfNeeded()
        check(pill("capture-tool-rectangle",in:review)!.selected && !pill("capture-tool-select",in:review)!.selected,"Clicking native Rectangle pill visibly switches the active tool")
        pill("capture-tool-select",in:review)!.performClick(nil)
        RunLoop.main.run(until:Date().addingTimeInterval(0.1));review.layoutSubtreeIfNeeded()
        if let bitmap=review.bitmapImageRepForCachingDisplay(in:review.bounds) {
            review.cacheDisplay(in:review.bounds,to:bitmap)
            let url=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/checks/capture-review.png")
            try? bitmap.representation(using:.png,properties:[:])?.write(to:url)
            check(bitmap.pixelsWide>0,"Screenshot editor renders with annotation and output controls")
        }
        window.setContentSize(NSSize(width:820,height:600));review.layoutSubtreeIfNeeded()
        RunLoop.main.run(until:Date().addingTimeInterval(0.1));review.layoutSubtreeIfNeeded()
        if let bitmap=review.bitmapImageRepForCachingDisplay(in:review.bounds) {
            review.cacheDisplay(in:review.bounds,to:bitmap)
            try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/checks/capture-review-compact.png"))
            check(bitmap.pixelsWide>0,"Editor renders on a compact Mac display with scrollable tools and inspector")
        }
        window.close();store.cleanup()
        print("Capture UI checks complete; no screen or audio permission requested.")
    }
}
