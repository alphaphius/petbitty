import AppKit
@main struct FolderOrderChecks {
 @MainActor static func main() async throws {
  let root=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("folder-order-\(UUID())")
  try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
  defer{try? FileManager.default.removeItem(at:root)}
  func add(_ name:String,_ time:Double)throws {let url=root.appendingPathComponent(name);try Data().write(to:url);try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:time)],ofItemAtPath:url.path)}
  func check(_ b:Bool,_ text:String){guard b else{print("FAIL: "+text);exit(1)};print("PASS: "+text)}
  let browser=FavoriteFolderBrowser()
  func load()async throws{browser.load(root,scope:root);for _ in 0..<200{if !browser.files.isEmpty{return};try await Task.sleep(nanoseconds:25_000_000)};check(false,"Folder load completes")}
  try add("a-old.txt",100);try add("z-new.txt",300);try add("b-middle.txt",200)
  try await load()
  check(browser.files.map{$0.url.lastPathComponent} == ["z-new.txt","b-middle.txt","a-old.txt"],"Date modified sorts newest first instead of filename")
  for i in 0..<510{try add("old-\(i).txt",50)}
  try add("zz-latest.txt",1000)
  try await load()
  check(browser.files.count==500 && browser.files.first?.url.lastPathComponent=="zz-latest.txt","Newest item is retained even in a folder above the display limit")
  check(!browser.error.isEmpty,"Large folder shows its display-limit notice")
 }
}
