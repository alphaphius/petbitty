import AppKit
import Combine

@MainActor final class FileToolsStore:ObservableObject {
 @Published var settings=ImageToolSettings() {didSet{save()}}
 @Published var busy=false
 @Published var status=""
 @Published var results:[URL]=[]
 let favorites:FileShelf
 private let storage:URL
 init(root:URL=AppFiles.root) {
  storage=root.appendingPathComponent("image-tools.json")
  favorites=FileShelf(storage:root.appendingPathComponent("favorite-folders.json"),maximum:5)
  if let data=try? Data(contentsOf:storage),data.count<100000,let saved=try? JSONDecoder().decode(ImageToolSettings.self,from:data) {
   var safe=saved;safe.dimension=min(10000,max(1,safe.dimension));safe.quality=safe.quality.isFinite ? min(1,max(0.05,safe.quality)):0.75
   safe.title=String(safe.title.prefix(1000));safe.caption=String(safe.caption.prefix(4000));safe.artist=String(safe.artist.prefix(1000));safe.copyright=String(safe.copyright.prefix(1000));settings=safe
  }
 }
 private func save() {do{try FileManager.default.createDirectory(at:storage.deletingLastPathComponent(),withIntermediateDirectories:true);try JSONEncoder().encode(settings).write(to:storage,options:.atomic)}catch{status=error.localizedDescription}}
 func process(_ urls:[URL],operation:ImageToolOperation) {
  guard !busy,!urls.isEmpty else{return}
  guard urls.count<=30 else{status="Drop up to 30 images at a time.";return}
  busy=true;status="Working on your images…";results=[]
  let options=settings
  Task {
   let report=await Task.detached(priority:.userInitiated) { () -> ([URL],[String]) in
    var outputs:[URL]=[],errors:[String]=[]
    for url in urls {autoreleasepool {do{outputs.append(try ImageToolEngine.process(url,operation:operation,settings:options))}catch{errors.append(url.lastPathComponent+": "+error.localizedDescription)}}}
    return(outputs,errors)
   }.value
   results=report.0;busy=false
   status="Created \(report.0.count) file(s) beside the originals."+(report.1.isEmpty ? "":"\n"+report.1.joined(separator:"\n"))
  }
 }
 func chooseFavorite() {
  guard favorites.entries.count<5 else{status="Five folders are already saved. Remove one first.";return}
  let picker=NSOpenPanel();picker.canChooseDirectories=true;picker.canChooseFiles=false
  if picker.runModal() == .OK {do{try favorites.add(picker.urls)}catch{status=error.localizedDescription}}
 }
}

struct FolderFile:Identifiable,Sendable {
 var url:URL
 var isDirectory:Bool
 var modified:Date? = nil
 var id:String{url.path}
 static func newestFirst(_ left:Self,_ right:Self)->Bool {
  let l=left.modified ?? .distantPast,r=right.modified ?? .distantPast
  if l != r{return l > r}
  return left.url.lastPathComponent.localizedStandardCompare(right.url.lastPathComponent) == .orderedAscending
 }
}
@MainActor final class FavoriteFolderBrowser:ObservableObject {
 @Published var files:[FolderFile]=[]
 @Published var current:URL?
 @Published var error=""
 private var generation=0
 private var worker:Task<([FolderFile],String),Never>?
 func load(_ url:URL,scope:URL) {
  generation+=1;let token=generation;current=url;files=[];error=""
  worker?.cancel()
  let job=Task.detached(priority:.utility) { () -> ([FolderFile],String) in
   let access=scope.startAccessingSecurityScopedResource();defer{if access{scope.stopAccessingSecurityScopedResource()}}
   guard (try? url.checkResourceIsReachable())==true,let enumerator=FileManager.default.enumerator(at:url,includingPropertiesForKeys:[.isDirectoryKey,.contentModificationDateKey],options:[.skipsHiddenFiles,.skipsSubdirectoryDescendants],errorHandler:{_,_ in false}) else{return([],"Folder is unavailable.")}
   var rows:[FolderFile]=[]
   var count=0
   while let item=enumerator.nextObject() as? URL {
    if Task.isCancelled{return([],"")}
    let properties=try? item.resourceValues(forKeys:[.isDirectoryKey,.contentModificationDateKey])
    let row=FolderFile(url:item,isDirectory:properties?.isDirectory == true,modified:properties?.contentModificationDate)
    count+=1
    // Scan in the background but retain only the newest 500. Filesystem
    // enumeration order must not hide a newer file beyond the first page.
    var low=0,high=rows.count
    while low<high {
     let middle=(low+high)/2
     if FolderFile.newestFirst(row,rows[middle]){high=middle}else{low=middle+1}
    }
    if low<500 {rows.insert(row,at:low);if rows.count>500{rows.removeLast()}}
   }
   return(rows,count>500 ? "Showing the 500 most recently modified items. Open in Finder for the full folder.":"")
  }
  worker=job
  Task {
   let result=await job.value
   guard token==generation else{return};files=result.0;error=result.1
  }
 }
 func open(_ file:FolderFile,scope:URL) {if file.isDirectory{load(file.url,scope:scope)}else{let access=scope.startAccessingSecurityScopedResource();defer{if access{scope.stopAccessingSecurityScopedResource()}};NSWorkspace.shared.open(file.url)}}
}
