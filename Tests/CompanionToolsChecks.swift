import Foundation
@main struct CompanionToolsChecks {
 static func main() {
  var count=0
  func check(_ value: Bool,_ name:String) { guard value else { print("FAIL: \(name)"); exit(1) }; count += 1 }
  let start=Date(timeIntervalSince1970:1000)
  var queue=CompanionBalloonQueue()
  let routine=CompanionEvent(text:"Weather",kind:.weather,priority:20,createdAt:start)
  queue.enqueue(routine); queue.enqueue(routine)
  queue.enqueue(CompanionEvent(text:"Meeting",kind:.calendar,priority:80,createdAt:start))
  check(queue.count == 2,"Pending events deduplicate")
  check(queue.next(at:start,allowed:false,routineAllowed:true,maximumPerHour:12) == nil && queue.count == 2,"Quiet suppression preserves queue")
  check(queue.next(at:start,allowed:true,routineAllowed:false,maximumPerHour:12)?.text == "Meeting","Important events precede routines in Focus")
  check(queue.next(at:start,allowed:true,routineAllowed:false,maximumPerHour:12) == nil,"Focus defers routine weather")
  check(queue.next(at:start,allowed:true,routineAllowed:true,maximumPerHour:1) == nil,"Hourly cap applies")
  check(queue.next(at:start.addingTimeInterval(3601),allowed:true,routineAllowed:true,maximumPerHour:12) == nil,"Stale routines expire")
  var focus=CompanionFocus()
  focus.start(at:start,workMinutes:25,breakMinutes:5)
  focus.pause(at:start.addingTimeInterval(60))
  check(focus.remaining(at:start.addingTimeInterval(500)) == 1440,"Paused focus preserves remaining duration")
  focus.resume(at:start.addingTimeInterval(500))
  check(focus.advance(at:start.addingTimeInterval(1940)) == .workComplete,"Focus work deadline completes exactly once")
  check(focus.advance(at:start.addingTimeInterval(1941)) == nil,"No duplicate completion")
  var reminder=CompanionReminder(text:"Drink water",due:start,repeatSeconds:60)
  check(reminder.takeDue(at:start.addingTimeInterval(130)),"Overdue repeat fires once")
  check(reminder.due == start.addingTimeInterval(180),"Repeat skips missed rounds without drift")
  check(!reminder.takeDue(at:start.addingTimeInterval(131)),"No repeated backlog")
  do {
   let data=try JSONDecoder().decode(CompanionData.self,from:Data("{}".utf8))
   check(data.profile == .normal && !data.weather.enabled && data.reminders.isEmpty,"Missing new keys receive safe opt-in defaults")
  } catch { print("FAIL: \(error)"); exit(1) }
  var damaged=CompanionData()
  damaged.focus.phase = .work
  damaged.focus.pausedRemaining=1e50
  damaged.rules=[CompanionRule(trigger:.hour,threshold:1e50,value:"Message")]
  damaged.normalize()
  check((damaged.focus.pausedRemaining ?? 0) <= 14400 && damaged.rules[0].threshold <= 23,"Malformed stored durations and hour rules stay safely bounded")
  let invalidProfile=CompanionRule(trigger:.batteryBelow,action:.profile,value:"Time to plug in")
  check(!invalidProfile.isValid(photoNames:[]),"Profile rules reject a leftover message as a profile value")
  let invalidPhoto=CompanionRule(trigger:.batteryBelow,action:.photo,value:"missing.png")
  check(!invalidPhoto.isValid(photoNames:["saved.png"]),"Photo rules require membership in the saved photo list")
  check(CompanionRule(trigger:.batteryBelow,action:.profile,value:"focus").isValid(photoNames:[]),"Typed profile selections are valid")
  var capped=CompanionBalloonQueue()
  capped.enqueue(CompanionEvent(text:"Routine",kind:.system,priority:20,createdAt:start))
  _ = capped.next(at:start,allowed:true,routineAllowed:true,maximumPerHour:1)
  capped.enqueue(CompanionEvent(text:"Due reminder",kind:.reminder,priority:85,createdAt:start))
  check(capped.next(at:start,allowed:true,routineAllowed:true,maximumPerHour:1)?.text == "Due reminder","Time-sensitive reminders are not delayed behind an exhausted routine cap")
  var latest=CompanionBalloonQueue()
  latest.enqueue(CompanionEvent(text:"Old",kind:.weather,createdAt:start,key:"weather"))
  latest.enqueue(CompanionEvent(text:"Latest",kind:.weather,createdAt:start.addingTimeInterval(1),key:"weather"))
  check(latest.next(at:start.addingTimeInterval(2),allowed:true,routineAllowed:true,maximumPerHour:12)?.text == "Latest","Coalesced pending events keep the latest information")
  var unlimited=CompanionBalloonQueue()
  unlimited.enqueue(CompanionEvent(text:"First",kind:.system,createdAt:start))
  unlimited.enqueue(CompanionEvent(text:"Second",kind:.system,createdAt:start))
  _ = unlimited.next(at:start,allowed:true,routineAllowed:true,maximumPerHour:0)
  check(unlimited.next(at:start,allowed:true,routineAllowed:true,maximumPerHour:0) != nil,"Zero cap preserves unlimited legacy balloon intervals")
  print("\(count) companion tools checks passed")
 }
}
