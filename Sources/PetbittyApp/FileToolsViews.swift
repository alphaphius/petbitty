import SwiftUI
import AppKit
import ImageIO

struct FileToolsView:View {
 @ObservedObject var store:FileToolsStore
 @State private var operation:ImageToolOperation = .resize
 @State private var targeted=false
 @State private var link=""
 @State private var shortened=""
 @State private var linking=false
 var body:some View {
  VStack(alignment:.leading,spacing:14) {
   Label("Little tools, lovely results",systemImage:"pawprint.fill").font(.title3.bold())
   Picker("Image action",selection:$operation){ForEach(ImageToolOperation.allCases,id:\.self){Text($0.rawValue).tag($0)}}.pickerStyle(.segmented)
   VStack(alignment:.leading,spacing:12) {
    if operation == .resize {
     Picker("Resize by",selection:$store.settings.axis){ForEach(ImageToolAxis.allCases,id:\.self){Text($0.rawValue).tag($0)}}.pickerStyle(.segmented)
     HStack{Text("Pixels");TextField("1200",value:$store.settings.dimension,format:.number).textFieldStyle(.roundedBorder);Text("Other dimension follows automatically").font(.caption)}
    }
    if operation == .compress || operation == .convert {
     Picker("Output format",selection:$store.settings.format){ForEach(ImageToolFormat.supported,id:\.self){Text($0.rawValue).tag($0)}}
     if store.settings.format == .jpeg || store.settings.format == .heic {HStack{Text("Quality");Slider(value:$store.settings.quality,in:0.05...1);Text("\(Int(store.settings.quality*100))%").monospacedDigit()}}
    }
    if operation == .metadata {
     Toggle("Remove descriptive metadata and location",isOn:$store.settings.stripMetadata)
     if !store.settings.stripMetadata {
      Text("Nonempty fields replace existing values; other metadata is retained.").font(.caption).foregroundStyle(.secondary)
      TextField("Title",text:$store.settings.title);TextField("Description",text:$store.settings.caption)
      TextField("Artist / author",text:$store.settings.artist);TextField("Copyright",text:$store.settings.copyright)
     }
    }
    VStack(spacing:8){Image(systemName:"photo.on.rectangle.angled").font(.largeTitle);Text(store.busy ? "Working…":"Drop images here to \(operation.rawValue.lowercased())").font(.headline);Text("New files stay beside the originals · Originals stay safe").font(.caption)}
     .frame(maxWidth:.infinity,minHeight:110).background(.orange.opacity(targeted ? 0.22:0.08),in:RoundedRectangle(cornerRadius:18))
     .dropDestination(for:URL.self){urls,_ in guard !store.busy,urls.allSatisfy(\.isFileURL) else{return false};store.process(urls,operation:operation);return !urls.isEmpty}isTargeted:{targeted=$0}
    Text(operation == .resize ? "name_Resize.ext":operation == .compress ? "name_compressed.ext":operation == .convert ? "Same name, new extension · Existing names get a number":"name_metadata.ext").font(.caption).foregroundStyle(.secondary)
    Text("Single-frame images · Up to 50 MB / 40 MP · Up to 30 files per drop").font(.caption2).foregroundStyle(.secondary)
   }.textFieldStyle(.roundedBorder).padding(14).background(.white.opacity(0.8),in:RoundedRectangle(cornerRadius:18)).disabled(store.busy)
   if !store.status.isEmpty {Text(store.status).font(.caption).textSelection(.enabled)}
   ForEach(store.results,id:\.self){url in Button("Reveal "+url.lastPathComponent){NSWorkspace.shared.activateFileViewerSelecting([url])}.font(.caption)}
   Divider()
   Label("Shorten a link",systemImage:"link").font(.headline)
   TextField("Paste or drop https://…",text:$link).textFieldStyle(.roundedBorder).dropDestination(for:URL.self){urls,_ in guard let url=urls.first,!url.isFileURL else{return false};link=url.absoluteString;return true}
   Text("Shorten sends this link to is.gd, an external service. No account is required; availability is outside Petbitty's control.").font(.caption).foregroundStyle(.secondary)
   Button(linking ? "Shortening…":"Shorten link"){shorten()}.disabled(linking)
   if !shortened.isEmpty {Text(shortened).textSelection(.enabled).font(.callout);Button("Copy result"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(shortened,forType:.string)}}
  }.tint(.orange)
 }
 private func shorten(){
  guard let url=URL(string:link),["http","https"].contains(url.scheme?.lowercased() ?? ""),url.host != nil,url.user==nil,url.password==nil,link.count<=8000 else{shortened="Enter a valid HTTP(S) link without credentials.";return}
  linking=true;shortened=""
  Task {
   defer{linking=false}
   do {
    var components=URLComponents(string:"https://is.gd/create.php")!;components.queryItems=[URLQueryItem(name:"format",value:"simple"),URLQueryItem(name:"url",value:url.absoluteString)]
    var request=URLRequest(url:components.url!);request.timeoutInterval=20
    let(bytes,response)=try await URLSession.shared.bytes(for:request)
    var data=Data()
    for try await byte in bytes {guard data.count<4096 else{throw URLError(.dataLengthExceedsMaximum)};data.append(byte)}
    guard (response as? HTTPURLResponse)?.statusCode == 200,data.count<4096,let text=String(data:data,encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines),let result=URL(string:text),result.scheme=="https",result.host=="is.gd" else{throw URLError(.badServerResponse)}
    shortened=result.absoluteString
   }catch{shortened="Could not shorten this link: "+error.localizedDescription}
  }
 }
}
struct FavoriteFoldersView:View {
 @ObservedObject var store:FileToolsStore
 @ObservedObject var favorites:FileShelf
 @StateObject private var browser=FavoriteFolderBrowser()
 @State private var selected:UUID?
 @State private var thumbnails=false
 private var scope:URL?{favorites.entries.first{$0.id==selected}.flatMap{favorites.url(for:$0)}}
 var body:some View {
  VStack(alignment:.leading,spacing:12){
   HStack{Label("Favorite folders",systemImage:"folder.fill").font(.title3.bold());Spacer();Text("\(favorites.entries.count)/5");Button("Add…",action:store.chooseFavorite).disabled(favorites.entries.count>=5)}
   Text("Your shortcuts, on this Mac. Removing a shortcut never deletes a folder.").font(.caption).foregroundStyle(.secondary)
   ForEach(favorites.entries){entry in HStack{
    Button{selected=entry.id;if let url=favorites.url(for:entry){browser.load(url,scope:url)}}label:{Label(entry.name,systemImage:"folder.fill").frame(maxWidth:.infinity,alignment:.leading)}
    Button{favorites.reveal(entry)}label:{Image(systemName:"arrow.up.forward.square")}.help("Open in Finder")
    Button{favorites.remove(entry.id);if selected==entry.id{selected=nil}}label:{Image(systemName:"xmark.circle")}.help("Remove shortcut only")
   }.padding(9).background(.white.opacity(0.8),in:RoundedRectangle(cornerRadius:12))}
   if let scope {
    HStack{Button("Root"){browser.load(scope,scope:scope)};Button("Refresh"){browser.load(browser.current ?? scope,scope:scope)};Spacer();Picker("",selection:$thumbnails){Text("List").tag(false);Text("Thumbnails").tag(true)}.pickerStyle(.segmented).labelsHidden().frame(width:185)}
    Text(browser.current?.path ?? scope.path).font(.caption).lineLimit(2).textSelection(.enabled)
    if thumbnails {
     LazyVGrid(columns:[GridItem(.adaptive(minimum:90))],spacing:12){ForEach(browser.files){file in Button{browser.open(file,scope:scope)}label:{VStack{FolderThumbnail(url:file.url,scope:scope,isDirectory:file.isDirectory).frame(width:64,height:64);Text(file.url.lastPathComponent).font(.caption).lineLimit(2)}.frame(maxWidth:.infinity)}.buttonStyle(.plain)}}
    }else{LazyVStack{ForEach(browser.files){file in Button{browser.open(file,scope:scope)}label:{Label(file.url.lastPathComponent,systemImage:file.isDirectory ? "folder.fill":"doc").frame(maxWidth:.infinity,alignment:.leading).padding(7)}.buttonStyle(.plain)}}}
    if !browser.error.isEmpty{Text(browser.error).font(.caption).foregroundStyle(.secondary)}
   }
  }.tint(.orange)
 }
}
private struct FolderThumbnail:View {
 let url:URL;let scope:URL;let isDirectory:Bool
 @State private var image:NSImage?
 var body:some View{Group{if let image{Image(nsImage:image).resizable().scaledToFit()}else{Image(systemName:isDirectory ? "folder.fill":"doc.fill").font(.largeTitle).foregroundStyle(.orange)}}.task(id:url){
  guard !isDirectory else{return}
  let cg=await Task.detached(priority:.utility){()->CGImage? in
   let access=scope.startAccessingSecurityScopedResource();defer{if access{scope.stopAccessingSecurityScopedResource()}}
   guard let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size<=50_000_000,let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary) else{return nil}
   return CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:160,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary)
  }.value
  if let cg,!Task.isCancelled{image=NSImage(cgImage:cg,size:.zero)}
 }}
}
