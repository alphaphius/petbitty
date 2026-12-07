import AppKit
import SwiftUI
import PetbittyCore
@main struct DisplayRuntimeChecks {
 @MainActor static func main() {
  let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
  Task { @MainActor in
   do {
    func check(_ x:Bool,_ text:String) throws { guard x else{throw NSError(domain:text,code:1)};print("PASS: \(text)") }
    let screen=NSScreen.main!
    let decor=ScreenDecorations();var options=DisplayOptions();options.cornersEnabled=true;options.radius=48;options.allDisplays=false
    decor.update(options:options,selected:screen,guideVisible:false,ground:screen.frame.minY)
    let masks=app.windows.filter{$0.title == "Petbitty Soft Corner" && $0.isVisible}
    try check(masks.count == 4 && masks.allSatisfy{$0.ignoresMouseEvents && !$0.isOpaque},"Four click-through corner masks own only small transparent windows")
    let topLeft=masks.first{$0.frame.minX == screen.frame.minX && $0.frame.maxY == screen.frame.maxY}!
    let view=topLeft.contentView!, bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:bitmap)
    try check((bitmap.colorAt(x:0,y:0)?.alphaComponent ?? 0)>0.9 && (bitmap.colorAt(x:bitmap.pixelsWide-2,y:bitmap.pixelsHigh-2)?.alphaComponent ?? 1)<0.01,"Black outer corner leaves inner screen transparent")
    options.customRange=true;options.start=0.3;options.end=0.7
    decor.update(options:options,selected:screen,guideVisible:true,ground:screen.visibleFrame.minY+20)
    try check(app.windows.contains{$0.title == "Petbitty Walking Guide" && $0.isVisible && $0.ignoresMouseEvents},"Guide appears while adjusting without intercepting clicks")
    options.cornersEnabled=false;decor.update(options:options,selected:screen,guideVisible:false,ground:0)
    try check(!app.windows.contains{($0.title == "Petbitty Soft Corner" || $0.title == "Petbitty Walking Guide") && $0.isVisible},"Disabling masks and leaving adjustment removes overlays")
    let state=try AppState();state.preferences.displayOptions=options;state.preferences.size=260
    let controller=DesktopController(state:state);state.start()
    try await Task.sleep(nanoseconds:500_000_000)
    controller.update()
    let pet=app.windows.first{$0.accessibilityLabel() == "Petbitty desktop character"}!
    let idle=state.idleFootprint, left=pet.frame.minX+idle.minX*state.desktopSize,right=pet.frame.minX+idle.maxX*state.desktopSize
    try check(left >= state.selectedScreen.visibleFrame.minX+state.selectedScreen.visibleFrame.width*0.3-1 && right <= state.selectedScreen.visibleFrame.minX+state.selectedScreen.visibleFrame.width*0.7+1,"Actual pet idle footprint stays inside selected walking range at large size")
    state.stop();decor.close()
    let window=NSWindow(contentRect:CGRect(x:0,y:0,width:740,height:750),styleMask:[.titled],backing:.buffered,defer:false)
    window.contentView=NSHostingView(rootView:ScrollView{DisplayEnhancementsView(state:state).padding(24)});window.orderFrontRegardless()
    let host=window.contentView!;host.layoutSubtreeIfNeeded()
    try await Task.sleep(nanoseconds:250_000_000)
    host.layoutSubtreeIfNeeded()
    if let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) {host.cacheDisplay(in:host.bounds,to:bitmap);try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))}
    print("PASS: Display controls rendered")
    exit(0)
   } catch {print("FAIL: \(error)");exit(1)}
  }
  app.run()
 }
}
