import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageToolOperation:String,CaseIterable,Codable { case resize="Resize",compress="Compress",convert="Convert",metadata="Metadata" }
enum ImageToolAxis:String,CaseIterable,Codable { case width="Width",height="Height" }
enum ImageToolFormat:String,CaseIterable,Codable {
 case jpeg="JPEG",png="PNG",heic="HEIC",tiff="TIFF",bmp="BMP"
 var type:String { switch self {case .jpeg:return UTType.jpeg.identifier;case .png:return UTType.png.identifier;case .heic:return UTType.heic.identifier;case .tiff:return UTType.tiff.identifier;case .bmp:return UTType.bmp.identifier} }
 var ext:String { switch self {case .jpeg:return "jpg";case .png:return "png";case .heic:return "heic";case .tiff:return "tiff";case .bmp:return "bmp"} }
 static var supported:[Self] { let types=CGImageDestinationCopyTypeIdentifiers() as! [String];return allCases.filter{types.contains($0.type)} }
}
struct ImageToolSettings:Codable,Sendable {
 var axis:ImageToolAxis = .width
 var dimension=1200
 var quality=0.75
 var format:ImageToolFormat = .jpeg
 var stripMetadata=false
 var title="",caption="",artist="",copyright=""
}
enum ImageToolEngine {
 struct Failure:LocalizedError { let message:String;var errorDescription:String?{message} }
 static func process(_ url:URL,operation:ImageToolOperation,settings:ImageToolSettings) throws -> URL {
  guard url.isFileURL else {throw Failure(message:"Drop local image files only.")}
  let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}}
  guard let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=50_000_000,
        let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),CGImageSourceGetCount(source)==1,
        let original=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any],
        let w=original[kCGImagePropertyPixelWidth as String] as? Int,let h=original[kCGImagePropertyPixelHeight as String] as? Int,
        w>0,h>0,Double(w)*Double(h)<=40_000_000 else {throw Failure(message:"Use a single-frame image up to 50 MB / 40 megapixels. Animated and multipage files are not changed.")}
  guard (1...10000).contains(settings.dimension),settings.quality.isFinite,(0...1).contains(settings.quality) else {throw Failure(message:"Dimension must be 1–10,000 pixels; quality must be 0–100%.")}
  if operation == .metadata {
   guard let type=CGImageSourceGetType(source) else {throw Failure(message:"Unknown image format.")}
   let data=NSMutableData()
   guard let destination=CGImageDestinationCreateWithData(data,type,1,nil) else{throw Failure(message:"Cannot write this format.")}
   let metadata=CGImageMetadataCreateMutable()
   if !settings.stripMetadata,let current=CGImageSourceCopyMetadataAtIndex(source,0,nil) {
    if let copy=CGImageMetadataCreateMutableCopy(current) {
     return try editMetadata(source:source,destination:destination,data:data,metadata:copy,url:url,settings:settings)
    }
   }
   return try editMetadata(source:source,destination:destination,data:data,metadata:metadata,url:url,settings:settings)
  }
  let orientation=(original[kCGImagePropertyOrientation as String] as? Int) ?? 1
  let sw=(5...8).contains(orientation) ? h:w,sh=(5...8).contains(orientation) ? w:h
  var width=sw,height=sh
  if operation == .resize {
   if settings.axis == .width {width=settings.dimension;height=max(1,Int((Double(sh)*Double(width)/Double(sw)).rounded()))}
   else {height=settings.dimension;width=max(1,Int((Double(sw)*Double(height)/Double(sh)).rounded()))}
  }
  guard Double(width)*Double(height)<=40_000_000,width<=20000,height<=20000 else {throw Failure(message:"Result would exceed the image size limit.")}
  guard let normalized=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:max(width,height,sw,sh),kCGImageSourceShouldCacheImmediately:true] as CFDictionary) else {throw Failure(message:"This image could not be decoded.")}
  let preserveType=CGImageSourceGetType(source) as String?
  let types=CGImageDestinationCopyTypeIdentifiers() as! [String]
  let type=(operation == .resize || operation == .metadata) ? (preserveType ?? UTType.png.identifier):settings.format.type
  guard types.contains(type),let outType=UTType(type),let ext=outType.preferredFilenameExtension else {throw Failure(message:"This output format is unavailable. Convert to a supported format first.")}
  guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {throw Failure(message:"Could not allocate image output.")}
  if type == UTType.jpeg.identifier {context.setFillColor(NSColor.white.cgColor);context.fill(CGRect(x:0,y:0,width:width,height:height))}
  context.interpolationQuality = .high;context.draw(normalized,in:CGRect(x:0,y:0,width:width,height:height))
  guard let output=context.makeImage() else {throw Failure(message:"Could not render image.")}
  var properties=original
  properties.removeValue(forKey:kCGImagePropertyPixelWidth as String);properties.removeValue(forKey:kCGImagePropertyPixelHeight as String)
  properties[kCGImagePropertyOrientation as String]=1
  if operation == .metadata {
   if settings.stripMetadata {properties=[:]}
   else {
    var tiff=(properties[kCGImagePropertyTIFFDictionary as String] as? [String:Any]) ?? [:]
    var iptc=(properties[kCGImagePropertyIPTCDictionary as String] as? [String:Any]) ?? [:]
    if !settings.artist.isEmpty {tiff[kCGImagePropertyTIFFArtist as String]=String(settings.artist.prefix(1000))}
    if !settings.copyright.isEmpty {tiff[kCGImagePropertyTIFFCopyright as String]=String(settings.copyright.prefix(1000))}
    if !settings.title.isEmpty {iptc[kCGImagePropertyIPTCObjectName as String]=String(settings.title.prefix(1000))}
    if !settings.caption.isEmpty {iptc[kCGImagePropertyIPTCCaptionAbstract as String]=String(settings.caption.prefix(4000))}
    properties[kCGImagePropertyTIFFDictionary as String]=tiff;properties[kCGImagePropertyIPTCDictionary as String]=iptc
   }
  }
  properties[kCGImagePropertyOrientation as String]=1
  properties[kCGImageDestinationLossyCompressionQuality as String]=settings.quality
  let encoded=NSMutableData()
  guard let destination=CGImageDestinationCreateWithData(encoded,type as CFString,1,nil) else {throw Failure(message:"Output format cannot be written.")}
  CGImageDestinationAddImage(destination,output,properties as CFDictionary)
  guard CGImageDestinationFinalize(destination) else {throw Failure(message:"Image encoder failed. Original was not changed.")}
  if operation == .compress && encoded.length>=size {throw Failure(message:"No smaller result at these settings. Try lower quality or JPEG/HEIC. Original retained.")}
  let suffix=operation == .resize ? "_Resize":operation == .compress ? "_compressed":operation == .metadata ? "_metadata":""
  let base=url.deletingPathExtension().lastPathComponent+suffix
  let outputExt=(operation == .resize || operation == .metadata) ? url.pathExtension:settings.format.ext
  _=ext
  for index in 0..<10000 {
   let target=url.deletingLastPathComponent().appendingPathComponent(base+(index==0 ? "":"_\(index)")+"."+outputExt)
   do {try (encoded as Data).write(to:target,options:.withoutOverwriting);return target}
   catch let error as CocoaError where error.code == .fileWriteFileExists {continue}
  }
  throw Failure(message:"Too many existing result names. No original was overwritten.")
 }
 private static func editMetadata(source:CGImageSource,destination:CGImageDestination,data:NSMutableData,metadata:CGMutableImageMetadata,url:URL,settings:ImageToolSettings) throws -> URL {
  func set(_ dictionary:CFString,_ key:CFString,_ value:String) throws {
   if !value.isEmpty && !CGImageMetadataSetValueMatchingImageProperty(metadata,dictionary,key,String(value.prefix(4000)) as CFString) {throw Failure(message:"This metadata field is not supported by the image format.")}
  }
  if settings.stripMetadata {
   // Keep only orientation needed to display the untouched encoded pixels correctly.
   if let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any],let orientation=props[kCGImagePropertyOrientation as String] {
    _=CGImageMetadataSetValueMatchingImageProperty(metadata,kCGImagePropertyTIFFDictionary,kCGImagePropertyTIFFOrientation,orientation as CFTypeRef)
   }
  }else {
   try set(kCGImagePropertyTIFFDictionary,kCGImagePropertyTIFFArtist,settings.artist)
   try set(kCGImagePropertyTIFFDictionary,kCGImagePropertyTIFFCopyright,settings.copyright)
   try set(kCGImagePropertyIPTCDictionary,kCGImagePropertyIPTCObjectName,settings.title)
   try set(kCGImagePropertyIPTCDictionary,kCGImagePropertyIPTCCaptionAbstract,settings.caption)
  }
  var failure:Unmanaged<CFError>?
  guard CGImageDestinationCopyImageSource(destination,source,[kCGImageDestinationMetadata:metadata,kCGImageDestinationMergeMetadata:false,kCGImageMetadataShouldExcludeGPS:settings.stripMetadata] as CFDictionary,&failure) else {
   throw Failure(message:"Lossless metadata editing is unavailable for this image format. Convert a copy to JPEG/HEIC first. Original retained.")
  }
  for i in 0..<10000 {
   let target=url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent+"_metadata"+(i==0 ? "":"_\(i)")+"."+url.pathExtension)
   do{try (data as Data).write(to:target,options:.withoutOverwriting);return target}catch let e as CocoaError where e.code == .fileWriteFileExists{continue}
  }
  throw Failure(message:"Too many result names.")
 }

}
