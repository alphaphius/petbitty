import AppKit
import ImageIO
@main struct Checks {
 static func main() throws {
  func check(_ b:Bool,_ s:String) {guard b else {print("FAIL: "+s);exit(1)};print("PASS: "+s)}
  let root=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:root)}
  let image=NSImage(size:NSSize(width:400,height:200));image.lockFocus();NSColor.orange.setFill();NSRect(x:0,y:0,width:400,height:200).fill();image.unlockFocus()
  let src=root.appendingPathComponent("sample.png");let data=NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!;try data.write(to:src)
  var config=ImageToolSettings();config.dimension=100
  let a=try ImageToolEngine.process(src,operation:.resize,settings:config)
  let decoded=CGImageSourceCreateWithURL(a as CFURL,nil)!;let resized=CGImageSourceCreateImageAtIndex(decoded,0,nil)!
  check(resized.width==100 && resized.height==50,"Width-only resize preserves aspect ratio")
  check(a.lastPathComponent=="sample_Resize.png","Resize creates requested sibling suffix")
  let b=try ImageToolEngine.process(src,operation:.resize,settings:config)
  check(a != b && FileManager.default.fileExists(atPath:a.path),"Repeated processing cannot overwrite an existing result")
  check(try Data(contentsOf:src)==data,"Original bytes stay intact")
  config.axis = .height; let c=try ImageToolEngine.process(src,operation:.resize,settings:config)
  let tall=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(c as CFURL,nil)!,0,nil)!
  check(tall.width==200 && tall.height==100,"Height-only resize preserves aspect ratio")
  config.format = .jpeg;let d=try ImageToolEngine.process(src,operation:.convert,settings:config)
  check(d.lastPathComponent=="sample.jpg","Conversion keeps basename with new extension")
  config.artist="Petbitty fixture";let e=try ImageToolEngine.process(d,operation:.metadata,settings:config)
  let props=CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(e as CFURL,nil)!,0,nil)! as NSDictionary
  check((props[kCGImagePropertyTIFFDictionary] as? NSDictionary)?[kCGImagePropertyTIFFArtist] as? String == "Petbitty fixture","Metadata edit writes the requested artist")
  let originalJPEG=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(d as CFURL,nil)!,0,nil)!
  let editedJPEG=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(e as CFURL,nil)!,0,nil)!
  check((originalJPEG.dataProvider!.data! as Data)==(editedJPEG.dataProvider!.data! as Data),"Metadata editing preserves decoded image pixels losslessly")
  config.stripMetadata=true;let stripped=try ImageToolEngine.process(e,operation:.metadata,settings:config)
  let clean=CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(stripped as CFURL,nil)!,0,nil)! as NSDictionary
  check((clean[kCGImagePropertyTIFFDictionary] as? NSDictionary)?[kCGImagePropertyTIFFArtist]==nil,"Metadata removal clears the saved artist")

  config.format = .bmp;let bitmap=try ImageToolEngine.process(src,operation:.convert,settings:config)
  config.format = .jpeg;let compressed=try ImageToolEngine.process(bitmap,operation:.compress,settings:config)
  let smallBytes=try Data(contentsOf:compressed),largeBytes=try Data(contentsOf:bitmap)
  check(compressed.lastPathComponent=="sample_compressed.jpg" && smallBytes.count < largeBytes.count,"Compression reports a genuinely smaller sibling with requested suffix")
  config.format = .png;let collision=try ImageToolEngine.process(src,operation:.convert,settings:config)
  let finalOriginal=try Data(contentsOf:src)
  check(collision != src && finalOriginal==data,"Same-format conversion cannot overwrite the original")

  let oriented=root.appendingPathComponent("rotated.jpg")
  let dest=CGImageDestinationCreateWithURL(oriented as CFURL,"public.jpeg" as CFString,1,nil)!
  CGImageDestinationAddImage(dest,CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(src as CFURL,nil)!,0,nil)!,[kCGImagePropertyOrientation:6] as CFDictionary)
  check(CGImageDestinationFinalize(dest),"Orientation fixture is encoded")
  config.axis = .width;config.dimension=100
  let normalized=try ImageToolEngine.process(oriented,operation:.resize,settings:config)
  let upright=CGImageSourceCreateWithURL(normalized as CFURL,nil)!
  let pixels=CGImageSourceCreateImageAtIndex(upright,0,nil)!
  let orientationProps=CGImageSourceCopyPropertiesAtIndex(upright,0,nil)! as NSDictionary
  check(pixels.width==100 && pixels.height==200 && (orientationProps[kCGImagePropertyOrientation] as? Int ?? 1)==1,"Rotated source resizes in visual dimensions and normalizes orientation")

 }
}
