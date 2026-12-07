import AppKit
@main struct CaptureCanvasChecks {
 @MainActor static func main() {
  let source = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:200,pixelsHigh:100,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
  for y in 0..<100 { for x in 0..<200 { source.setColor(NSColor(deviceRed:1,green:1,blue:1,alpha:1),atX:x,y:y) } }
  let image = NSImage(size:NSSize(width:200,height:100)); image.addRepresentation(source)
  // Clamping an off-image rectangle onto the screenshot draws an unwanted border.
  let outside = CaptureAnnotation(kind:.rectangle,points:[CGPoint(x:-0.4,y:0.1),CGPoint(x:-0.2,y:0.8)],color:.red,strokeWidth:8)
  let rendered = CaptureRenderer.render(image:image,annotations:[outside])!
  let pixel = NSBitmapImageRep(cgImage:rendered.cgImage(forProposedRect:nil,context:nil,hints:nil)!).colorAt(x:0,y:40)!.usingColorSpace(.deviceRGB)!
  precondition(pixel.greenComponent > 0.9,"off-image annotation must not clamp onto original")
  let canvas = CaptureCanvasOptions(paddingTop:40,paddingRight:20,paddingBottom:10,paddingLeft:60)
  let geometry = CaptureCanvasGeometry(imageSize:CGSize(width:200,height:100),canvas:canvas)!
  precondition(geometry.size == CGSize(width:280,height:150))
  precondition(geometry.originalToCanvas(CGPoint(x:-0.25,y:-0.25)) == CGPoint(x:10,y:15))
  precondition(geometry.canvasToOriginal(CGPoint(x:10,y:15)) == CGPoint(x:-0.25,y:-0.25))
  precondition(CaptureCanvasGeometry(imageSize:CGSize(width:200,height:100),canvas:.init(paddingTop:CGFloat.infinity)) == nil)
  precondition(CaptureCanvasGeometry(imageSize:CGSize(width:7000,height:7000)) == nil)
  precondition(CaptureCanvasGeometry(imageSize:CGSize(width:17000,height:1)) == nil)
  let originalData = CaptureRenderer.png(image)!
  func bitmap(_ rendered:NSImage) -> NSBitmapImageRep { NSBitmapImageRep(cgImage:rendered.cgImage(forProposedRect:nil,context:nil,hints:nil)!) }
  func color(_ image:NSImage,_ x:Int,_ y:Int) -> NSColor { bitmap(image).colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)! }
  let expanded = CaptureRenderer.render(image:image,annotations:[],canvas:canvas)!
  precondition(bitmap(expanded).pixelsWide == 280 && bitmap(expanded).pixelsHigh == 150)
  precondition(color(expanded,5,5).alphaComponent < 0.01,"transparent padding must remain alpha zero")
  precondition(color(expanded,100,80).alphaComponent > 0.99,"original image is opaque")
  let png = NSImage(data:CaptureRenderer.png(expanded)!)!
  precondition(color(png,5,5).alphaComponent < 0.01,"PNG retains transparent padding")
  for background in CaptureCanvasBackground.allCases where background != .transparent {
   var configured = canvas; configured.background = background; configured.customColor = .green
   let filled = CaptureRenderer.render(image:image,annotations:[],canvas:configured)!
   let pixel = color(filled,5,5)
   precondition(pixel.alphaComponent > 0.99)
   if background == .black { precondition(pixel.redComponent < 0.01) }
   if background == .white { precondition(pixel.redComponent > 0.99) }
   if background == .custom { precondition(pixel.greenComponent > 0.99 && pixel.redComponent < 0.01) }
  }
  let outsideText = CaptureAnnotation(kind:.text,points:[CGPoint(x:-0.25,y:-0.3)],text:"OUT",color:.blue,fontSize:20)
  let withText = CaptureRenderer.render(image:image,annotations:[outsideText],canvas:canvas)!
  let textBitmap = bitmap(withText)
  var textPixels = 0
  for y in 0..<40 { for x in 0..<60 { if textBitmap.colorAt(x:x,y:y)!.alphaComponent > 0.1 { textPixels += 1 } } }
  precondition(textPixels > 10,"text outside source renders into padding")
  var arrowImages = Set<Data>()
  for tip in CaptureAnnotation.TipStyle.allCases {
   let arrow = CaptureAnnotation(kind:.arrow,points:[CGPoint(x:0.2,y:0.5),CGPoint(x:0.8,y:0.5)],color:.red,tipStyle:tip)
   arrowImages.insert(CaptureRenderer.png(CaptureRenderer.render(image:image,annotations:[arrow])!)!)
  }
  precondition(arrowImages.count == 3,"arrow tip inspector choices change exported pixels")
  let sizedBox = CaptureAnnotation(kind:.callout,points:[CGPoint(x:0.93,y:0.9)],text:"LONG TEXT",fontSize:20,size:CGSize(width:0.3,height:0.2))
  let sizedTextBounds = CaptureRenderer.textBounds(annotation:sizedBox,imageSize:CGSize(width:200,height:100))
  let sizedBodyBounds = CaptureRenderer.bodyBounds(annotation:sizedBox,imageSize:CGSize(width:200,height:100))
  precondition(sizedTextBounds == CGRect(x:0.93,y:0.9,width:0.3,height:0.2),"explicit text size stays exact at image edge")
  precondition(abs(sizedBodyBounds.minX-0.89)<0.00001 && abs(sizedBodyBounds.minY-0.85)<0.00001 && abs(sizedBodyBounds.width-0.38)<0.00001 && abs(sizedBodyBounds.height-0.3)<0.00001,"selection body includes measured callout padding without clamping")
  precondition(CaptureAnnotation(kind:.arrow,points:[]).tipStyle == .arrow && CaptureAnnotation(kind:.callout,points:[]).tipStyle == .none,"tool defaults preserve arrow and callout appearance")
  let edgeText = CaptureAnnotation(kind:.text,points:[CGPoint(x:0.93,y:0.9)],text:"EDGE",color:.blue,fontSize:20)
  let edgeBefore = bitmap(CaptureRenderer.render(image:image,annotations:[edgeText])!)
  let edgeAfter = bitmap(CaptureRenderer.render(image:image,annotations:[edgeText],canvas:canvas)!)
  for y in 0..<100 { for x in 0..<200 {
   let before = edgeBefore.colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)!
   let after = edgeAfter.colorAt(x:x+60,y:y+40)!.usingColorSpace(.deviceRGB)!
   precondition(abs(before.blueComponent-after.blueComponent)<0.01 && abs(before.redComponent-after.redComponent)<0.01,"adding space preserves original-relative annotation position")
  } }
  var tailImages = Set<Data>()
  for tail in CaptureAnnotation.TailStyle.allCases {
   for tip in CaptureAnnotation.TipStyle.allCases {
    let callout = CaptureAnnotation(kind:.callout,points:[CGPoint(x:0.1,y:0.1),CGPoint(x:0.8,y:0.9)],text:"Hi",color:.red,fontSize:18,fillColor:.yellow,textColor:.blue,tailStyle:tail,tipStyle:tip)
    tailImages.insert(CaptureRenderer.png(CaptureRenderer.render(image:image,annotations:[callout],canvas:canvas)!)!)
   }
  }
  precondition(tailImages.count == 9,"all callout tail and tip combinations have distinct pixels")
  precondition(CaptureRenderer.png(image)! == originalData,"rendering never mutates source")
  let smallBitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:20,pixelsHigh:10,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
  let smallImage = NSImage(size:NSSize(width:20,height:10)); smallImage.addRepresentation(smallBitmap)
  var tinyText = CaptureAnnotation(kind:.text,points:[CGPoint(x:0.1,y:0.1)],text:"WW",color:.blue,fontSize:28)
  tinyText.fontSize *= 0.1
  let tiny = bitmap(CaptureRenderer.render(image:smallImage,annotations:[tinyText],geometryScale:0.1)!)
  var rightmost = 0
  for y in 0..<10 { for x in 0..<20 { if tiny.colorAt(x:x,y:y)!.alphaComponent > 0.1 { rightmost = max(rightmost,x) } } }
  precondition(rightmost < 10,"bounded preview fonts preserve original output scale")
  let store = CaptureStore(); store.addImage(image); let item = store.current!
  store.updateAnnotations([outsideText],for:item)
  precondition(store.current!.editRevision == 1,"annotation edits invalidate composites")
  store.updateCanvas(canvas,for:item)
  precondition(store.current!.editRevision == 2,"canvas edits invalidate composites")
  precondition(bitmap(store.current!.compositeImage!).pixelsWide == 280,"stored composite includes canvas")
  store.updateCanvas(.init(paddingTop:CGFloat.infinity),for:item)
  precondition(store.current!.editRevision == 2,"invalid canvas rejected before allocation")
  precondition(CaptureRenderer.png(store.current!.image!)! == originalData,"editing preserves original source")
  store.updateDocument(annotations:[],canvas:.init(),for:item)
  precondition(store.current!.editRevision == 3 && store.current!.annotations.isEmpty,"atomic document restoration advances exactly once")
  precondition(bitmap(store.current!.compositeImage!).pixelsWide == 200,"atomic restore includes canvas")
  store.cleanup()
  print("Canvas model checks passed: coordinates, limits, alpha PNG, padding, outside text, nine tails, revision, source preservation")
 }
}
