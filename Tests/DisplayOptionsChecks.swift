import AppKit
import PetbittyCore
@main struct DisplayOptionsChecks {
 static func main() throws {
  var options = DisplayOptions()
  options.radius = .nan; options.start = 0.9; options.end = 0.1; options.normalize()
  precondition(options.radius == 32 && options.start == 0.1 && options.end == 0.9)
  options.customRange = true; options.start = 0.2; options.end = 0.8
  let screen = CGRect(x:-1200,y:-300,width:1000,height:800)
  let footprint = CGRect(x:0.2,y:0.05,width:0.6,height:0.8)
  let range = WalkAreaGeometry.canvasRange(screen:screen,size:200,footprint:footprint,options:options)
  precondition(abs(range.lowerBound - (-1040)) < 0.001 && abs(range.upperBound - (-560)) < 0.001)
  precondition(range.lowerBound+40 >= -1000 && range.upperBound+160 <= -400)
  options.start=0.5; options.end=0.5
  let narrow = WalkAreaGeometry.canvasRange(screen:screen,size:200,footprint:footprint,options:options)
  precondition(narrow.lowerBound == narrow.upperBound && narrow.lowerBound.isFinite)
  var prefs=Preferences(); let old = try JSONSerialization.jsonObject(with:JSONEncoder().encode(prefs)) as! [String:Any]
  var legacy=old; legacy.removeValue(forKey:"displayOptions")
  let restored=try JSONDecoder().decode(Preferences.self,from:JSONSerialization.data(withJSONObject:legacy))
  precondition(restored.displayOptions == nil)
  prefs.displayOptions=options; prefs.normalize()
  let saved=try JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(prefs))
  precondition(saved.displayOptions == prefs.displayOptions)
  print("PASS: display normalization, negative-origin silhouette limits, narrow range and legacy/new preference persistence")
 }
}
