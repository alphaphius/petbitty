import AppKit
import SwiftUI
import PetbittyCore
@main struct CompanionStoreChecks {
 @MainActor static func main() async {
  do { try await run() } catch { print("FAIL: \(error)"); exit(1) }
 }
 @MainActor static func run() async throws {
  _ = NSApplication.shared
  let root=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("petbitty-tools-\(UUID())")
  try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
  defer { try? FileManager.default.removeItem(at:root) }
  let url=root.appendingPathComponent("companion.json")
  let store=CompanionStore(storage:url)
  let start=Date(timeIntervalSince1970:1000)
  var events:[CompanionEvent]=[]; store.onEvent={events.append($0)}
  func check(_ b:Bool,_ message:String) {guard b else {print("FAIL: \(message)");exit(1)};print("PASS: \(message)")}
  let carryShelf=FileShelf(storage:root.appendingPathComponent("carry-shelf.json"))
  let parent=NSView(frame:NSRect(x:0,y:0,width:400,height:300))
  let row=ShelfDragHandle(shelf:carryShelf,state:nil)
  row.frame=NSRect(x:50,y:80,width:220,height:34); parent.addSubview(row)
  check(row.hitTest(NSPoint(x:60,y:90)) === row,"Filename drag handles receive hits in their parent coordinates")
  check(row.hitTest(NSPoint(x:10,y:10)) == nil,"Filename drag handles do not swallow neighboring controls")
  check(MediaCommand.bundle(for:"Safari") == nil,"Unsupported players cannot become script targets")
  check(MediaCommand.setVolume(-5).script(player:"Music").contains("set sound volume to 0"),"Volume payload clamps below zero")
  check(MediaCommand.setVolume(500).script(player:"Spotify").contains("set sound volume to 100"),"Volume payload clamps above full scale")
  check(MediaCommand.volume.script(player:"Music").contains("is running then"),"Media volume payload cannot launch an inactive player")
  let favoriteRoot=root.appendingPathComponent("favorites-fixture")
  try FileManager.default.createDirectory(at:favoriteRoot,withIntermediateDirectories:true)
  let favorites=FileShelf(storage:root.appendingPathComponent("five.json"),maximum:5)
  var directories:[URL]=[]
  for index in 0..<6 {let directory=favoriteRoot.appendingPathComponent(String(index));try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true);directories.append(directory)}
  try favorites.add(Array(directories.prefix(5)))
  do {try favorites.add([directories[5]]);check(false,"Sixth favorite is refused")}catch{check(favorites.entries.count==5,"Five-folder cap survives a sixth addition")}
  let toolStore=FileToolsStore(root:root.appendingPathComponent("tool-options"));toolStore.settings.dimension=640
  check(FileToolsStore(root:root.appendingPathComponent("tool-options")).settings.dimension==640,"Image tool configuration survives restart")
  let largeFolder=root.appendingPathComponent("large-folder")
  try FileManager.default.createDirectory(at:largeFolder,withIntermediateDirectories:true)
  for i in 0..<510 {try Data().write(to:largeFolder.appendingPathComponent("file-\(i).txt"))}
  let browser=FavoriteFolderBrowser();browser.load(largeFolder,scope:largeFolder)
  for _ in 0..<60 {if !browser.files.isEmpty{break};try await Task.sleep(nanoseconds:50_000_000)}
  check(browser.files.count==500 && !browser.error.isEmpty,"Large-folder browser caps visible enumeration and labels the limit")
  let media = PlayingMedia(source: "Spotify", title: "  A song  ", artist: "Artist")
  check(media?.balloonText == "Spotify · A song — Artist", "Now-playing messages identify the actual player and track")
  check(PlayingMedia(source:"Music",title:" ",artist:"") == nil,"Empty media titles do not invent a playing track")
  check(PlayingMedia(source:"Music",title:"A song",artist:"")?.balloonText == "Music · A song","Missing artist does not add a dangling separator")
  let old = try JSONDecoder().decode(CompanionData.self,from:Data("{}".utf8))
  check(old.spotifyEnabled != true,"Existing users do not silently authorize another media player")
  store.addReminder(text:"A reminder",due:start,repeatMinutes:nil)
  store.tick(at:start,snapshot:SystemSnapshot())
  check(events.filter{$0.kind == .reminder}.count == 1,"A due reminder emits automatically without Preview")
  store.tick(at:start.addingTimeInterval(1),snapshot:SystemSnapshot())
  check(events.filter{$0.kind == .reminder}.count == 1,"One-off reminders do not recur")
  store.data.rules.append(CompanionRule(trigger:.focusComplete,action:.profile,value:"relax"))
  store.startFocus(work:1,rest:1,now:start.addingTimeInterval(2))
  store.tick(at:start.addingTimeInterval(62),snapshot:SystemSnapshot())
  check(store.data.completedFocus.count == 1 && store.data.focus.phase == .rest,"Focus automatically enters a break and records completion")
  check(store.data.profile == .relax && store.data.rules[0].lastTriggered != nil,"Focus-completion rule action and cooldown survive timer persistence")
  store.addTask("Test task"); store.toggleTask(store.data.tasks[0].id);store.addMood("Calm");store.addNote("My vocabulary");store.addClock(city:"Tokyo",zone:"Asia/Tokyo")
  let restored=CompanionStore(storage:url)
  check(restored.data.tasks[0].completedAt != nil && restored.data.moods.count == 1 && restored.data.notes.count == 1 && restored.data.clocks.count == 1,"Daily content survives restart")
  store.setProfile(.presentation,minutes:1,now:start)
  store.tick(at:start.addingTimeInterval(123),snapshot:SystemSnapshot())
  check(store.data.profile == .normal,"Temporary presentation mode returns automatically")
  let forecast:[String:Any] = ["properties":["timeseries":[["time":ISO8601DateFormatter().string(from:start),"data":["instant":["details":["air_temperature":31.0,"relative_humidity":70.0,"wind_speed":2.5]],"next_1_hours":["summary":["symbol_code":"rainshowers_day"],"details":["precipitation_amount":1.2]]]]]]]
  let reading=try WeatherReading.decode(JSONSerialization.data(withJSONObject:forecast),city:"Bangkok",latitude:13.76,longitude:100.5,now:start)
  check(reading.temperature == 31 && reading.humidity == 70 && reading.rainMM == 1.2,"MET forecast decoder preserves factual values")
  var invalidForecast=forecast
  invalidForecast["properties"] = ["timeseries":[["time":ISO8601DateFormatter().string(from:start),"data":["instant":["details":["air_temperature":31.0,"relative_humidity":1e100,"wind_speed":-5.0]]]]]]
  let bounded=try WeatherReading.decode(JSONSerialization.data(withJSONObject:invalidForecast),city:"Example",latitude:0,longitude:0,now:start)
  check(bounded.humidity == nil && bounded.wind == nil,"Malformed optional weather numbers cannot overflow UI formatting")
  check(reading.isStale(at:start.addingTimeInterval(7201)),"Old cached weather is labelled stale")
  do { _ = try WeatherReading.decode(Data("{}".utf8),city:"Test",latitude:0,longitude:0,now:start);check(false,"Invalid weather must fail") } catch { check(true,"Invalid weather is rejected instead of fabricated") }
  check(!WeatherService.validContact("bad\nInjected: value") && !WeatherService.validContact("") && WeatherService.validContact("https://github.com/example/weather"),"Provider identification cannot inject headers")
  try JSONEncoder().encode(reading).write(to:root.appendingPathComponent("weather-cache.json"))
  let weather=WeatherService(cache:root.appendingPathComponent("weather-cache.json"))
  var config=WeatherConfiguration();config.contact="https://github.com/example/weather";config.latitude=13.76;config.longitude=100.5
  let cached=try await weather.fetch(config,now:start.addingTimeInterval(1))
  check(cached.temperature == 31,"Fresh cache is reused without a network request")
  var downloads=DownloadTracker()
  check(downloads.observe(["old.zip","new.zip.crdownload"]).isEmpty,"Initial download folder does not announce historical files")
  check(downloads.observe(["old.zip","new.zip"]) == ["new.zip"],"Observed partial-to-final rename announces completion")
  _ = downloads.observe(["cancelled.zip.part"])
  check(downloads.observe([]).isEmpty,"Cancelled transfers do not announce completion")
  var overwrite=DownloadTracker()
  _ = overwrite.observe(["report.zip","report.zip.part"])
  check(overwrite.observe(["report.zip"]).isEmpty,"Cancellation with a pre-existing final file is not a completion")
  var aria=DownloadTracker()
  _ = aria.observe(["large.iso","large.iso.aria2"])
  check(aria.observe(["large.iso"]).isEmpty,"Deleting an aria2 sidecar cannot establish successful completion")
  check(!store.addRule(CompanionRule(trigger:.cpuAbove,action:.profile,value:"A message"),photos:[]),"Invalid profile rule is refused before persistence")
  check(!store.addRule(CompanionRule(trigger:.cpuAbove,action:.photo,value:"missing.png"),photos:["saved.png"]),"Missing photo rule is refused before persistence")
  check(CompanionCalendarItem.occurrenceID("series",at:start) != CompanionCalendarItem.occurrenceID("series",at:start.addingTimeInterval(3600)),"Recurring calendar occurrences have independent reminder identities")
  check(CompanionCalendarItem.link(in:"Join https://meet.google.com/abc-defg-hij")?.host == "meet.google.com","Meeting links are extracted as HTTPS URLs")
  let shape=UnifiedBalloonShape(tailHeight:12,tailOffset:20,belowCharacter:false).path(in:CGRect(x:0,y:0,width:200,height:100))
  check(shape.contains(CGPoint(x:120,y:96)) && shape.contains(CGPoint(x:120,y:60)),"One continuous shape contains body and tail")
  let below=UnifiedBalloonShape(tailHeight:12,tailOffset:-20,belowCharacter:true).path(in:CGRect(x:0,y:0,width:200,height:100))
  check(below.contains(CGPoint(x:80,y:4)) && below.contains(CGPoint(x:80,y:60)),"The same shape supports an upward-pointing tail")
  print("Companion store and service checks passed")
 }
}
