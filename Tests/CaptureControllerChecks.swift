import AppKit
import SwiftUI
import Combine

// Isolated controller fixture deliberately has no ScreenCaptureKit dependency.
struct CaptureItem { let id=UUID();var videoURL:URL? }
@MainActor final class CaptureStore:ObservableObject {
    @Published var current:CaptureItem?
    var status=""
    @Published var busy=false
    @Published var recording=false
    func capture(screen:NSScreen,rect:CGRect?) async {fatalError("Unexpected capture in selection test")}
    func startRecording(screen:NSScreen,rect:CGRect?) async {fatalError("Unexpected recording in selection test")}
    func stopRecording() async {recording=false}
}
struct CaptureReviewView:View {
    let store:CaptureStore;let itemID:UUID;let close:(()->Void)?
    var body:some View {Text("Fixture")}
}
@main struct CaptureControllerChecks {
    @MainActor static func main() {
        _=NSApplication.shared;NSApp.setActivationPolicy(.accessory)
        func check(_ ok:Bool,_ message:String) {precondition(ok,message);print("PASS: \(message)")}
        let store=CaptureStore()
        let controller=CaptureController(store:store)
        var sessions:[Bool]=[];controller.onSessionActive={sessions.append($0)}
        controller.showCapture()
        check(controller.selectionIsActive && controller.selectionOverlayCount == NSScreen.screens.count,"Immediate selection covers each display")
        guard let window=controller.selectionToolbar,let toolbar=window.contentView as? CaptureSelectionToolbar else {fatalError("Missing toolbar")}
        check(window.isVisible && toolbar.area.state == .on && toolbar.video.state == .off,"Area screenshot is ready immediately")
        check(toolbar.area.bezelColor == CaptureSelectionToolbar.orange && toolbar.screen.contentTintColor == CaptureSelectionToolbar.cocoa,"Toolbar uses explicit warm palette")
        if let bitmap=toolbar.bitmapImageRepForCachingDisplay(in:toolbar.bounds) {
            toolbar.cacheDisplay(in:toolbar.bounds,to:bitmap)
            try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/checks/capture-selection-toolbar.png"))
        }
        let original=window.frame.origin
        func mouse(_ kind:NSEvent.EventType,_ point:NSPoint) -> NSEvent {NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!}
        let down=NSPoint(x:19,y:22)
        window.sendEvent(mouse(.leftMouseDown,down))
        window.sendEvent(mouse(.leftMouseDragged,NSPoint(x:down.x+75,y:down.y-55)))
        window.sendEvent(mouse(.leftMouseUp,down))
        check(window.frame.origin != original,"Native toolbar grip drag moves the selection toolbar")
        let moved=window.frame.origin
        toolbar.screen.performClick(nil);toolbar.video.performClick(nil)
        check(toolbar.screen.state == .on && toolbar.area.state == .off && toolbar.video.state == .on,"Screen and Video controls preserve independent choices")
        let escape=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
        NSApp.sendEvent(escape)
        check(!controller.selectionIsActive && controller.selectionToolbar == nil,"Escape removes selector and toolbar")
        check(sessions == [true,false] && !store.busy,"Selection lifecycle ends without capture")
        controller.showCapture()
        check(controller.selectionToolbar?.frame.origin == moved,"Toolbar position persists for this session")
        let reset=controller.selectionToolbar!.contentView as! CaptureSelectionToolbar
        check(reset.area.state == .on && reset.video.state == .off,"Every invocation resets to Area screenshot")
        controller.close();print("Controller checks complete without screen permissions.")
    }
}
