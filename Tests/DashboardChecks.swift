import Foundation
import PetbittyCore
@main struct DashboardChecks {
 static func main() {
  func check(_ value:Bool,_ name:String) { guard value else {print("FAIL: \(name)");exit(1)};print("PASS: \(name)") }
  var hold=DashboardHold()
  check(!hold.update(pressed:true,at:10),"A press does not immediately open")
  check(!hold.update(pressed:true,at:11.99),"Short holds remain closed")
  check(hold.update(pressed:true,at:12),"A continuous two-second hold opens")
  check(!hold.update(pressed:true,at:20),"Holding after close cannot reopen without release")
  _=hold.update(pressed:false,at:21)
  check(!hold.update(pressed:true,at:22) && hold.update(pressed:true,at:24),"Release rearms the next hold")
  _=hold.update(pressed:false,at:25); _=hold.update(pressed:true,at:30)
  check(!hold.update(pressed:true,at:2),"Clock reversal cannot fire")
  check(!hold.update(pressed:true,at:3.9) && hold.update(pressed:true,at:4),"A reversed clock begins a fresh hold")
  var adjustable = DashboardHold()
  check(!adjustable.update(pressed:true,at:10,duration:0.5), "Configurable hold begins")
  check(!adjustable.update(pressed:true,at:10.49,duration:0.5) && adjustable.update(pressed:true,at:10.5,duration:0.5), "Half-second hold opens exactly once")
  check(!adjustable.update(pressed:true,at:11,duration:1), "Changing settings while held does not reopen")
  _ = adjustable.update(pressed:false,at:12,duration:1)
  check(!adjustable.update(pressed:true,at:13,duration:0.5) && !adjustable.update(pressed:true,at:13.6,duration:1), "Changing timing mid-hold restarts the clock")
  check(adjustable.update(pressed:true,at:14.6,duration:1), "New hold threshold applies")

 }
}
