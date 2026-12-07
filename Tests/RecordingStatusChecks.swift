import AppKit
@main struct RecordingStatusChecks {
 @MainActor static func main() {
  _ = NSApplication.shared
  var stops=0
  let status=CaptureRecordingStatus {stops += 1}
  precondition(status.item == nil)
  status.setRecording(true)
  let first=status.item
  precondition(first?.button?.title.contains("00:00") == true)
  status.setRecording(true)
  precondition(status.item === first)
  first?.button?.performClick(nil)
  precondition(stops == 1)
  status.setRecording(false)
  precondition(status.item == nil)
  status.setRecording(false)
  print("PASS: menu-bar recording timer, repeated status updates, native Stop action and teardown")
 }
}
