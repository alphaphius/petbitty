import AppKit
import SwiftUI
import PetbittyCore

@main struct ScheduledBalloonChecks {
    @MainActor static func main() {
        guard ProcessInfo.processInfo.environment["PETBITTY_DATA_DIR"] != nil else { print("FAIL: isolated data required"); exit(1) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let delegate = ScheduledChecksDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class ScheduledChecksDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState?
    private var desktop: DesktopController?
    private struct Failure: LocalizedError {
        var errorDescription: String? { message }
        let message: String
    }
    private func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw Failure(message: message) }
        print("PASS: \(message)")
    }
    private func waitFor(_ message: String, timeout: Double = 4, _ predicate: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if predicate() { print("PASS: \(message)"); return }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        throw Failure(message: message)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do {
                var configured = Preferences()
                configured.systemBalloonIntervalSeconds = 2
                configured.balloonSeconds = 1.2
                try FileManager.default.createDirectory(at: AppFiles.root, withIntermediateDirectories: true)
                try JSONEncoder().encode(configured).write(to: AppFiles.settings)
                let state = try AppState()
                self.state = state
                state.preferences.character = "somjeed"
                state.preferences.size = 70
                state.preferences.battery = false
                state.preferences.cpu = false
                state.preferences.memory = true
                state.preferences.quietEnabled = false
                state.preferences.photosEnabled = false
                try check(state.preferences.systemBalloonIntervalSeconds == 2 && state.preferences.balloonSeconds == 1.2, "Second-based schedule is restored from disk")
                state.setMode(.stay)
                desktop = DesktopController(state: state)
                state.start()
                try await Task.sleep(nanoseconds: 900_000_000)
                try check(state.balloon == nil, "System balloon waits for the configured interval")
                try await waitFor("System balloon appears without pressing Preview") { state.balloon != nil }
                let firstStartedAt = state.balloon!.expires.addingTimeInterval(-state.preferences.balloonSeconds)
                print("Timing diagnostic: first window observed \(Date().timeIntervalSince(firstStartedAt)) seconds after content creation")
                try await Task.sleep(nanoseconds: 80_000_000)
                let firstID = state.balloon!.id
                guard let pet = NSApplication.shared.windows.first(where: { $0.accessibilityLabel() == "Petbitty desktop character" }),
                      let bubble = NSApplication.shared.windows.first(where: { $0.title == "Petbitty Balloon" }) else { throw Failure(message: "Desktop windows exist") }
                try check(bubble.isVisible, "Scheduled balloon is a visible desktop window")
                let image = state.currentImage!
                let local = state.sprites.visibleBounds("somjeed", action: state.action, index: state.frameIndex)
                let visible = SpriteGeometry.screenBounds(image: image, visibleBounds: local, canvas: pet.frame, mirrored: false)
                try check(abs(bubble.frame.minY - visible.maxY - 4) < 1, "70px character has a four-point balloon gap")
                let smallWidth = bubble.frame.width
                state.preferences.size = 260
                try await Task.sleep(nanoseconds: 80_000_000)
                try check(bubble.frame.width > smallWidth, "Open balloon resizes when the character grows")
                let largeLocal = state.sprites.visibleBounds("somjeed", action: state.action, index: state.frameIndex)
                let largeVisible = SpriteGeometry.screenBounds(image: state.currentImage!, visibleBounds: largeLocal, canvas: pet.frame, mirrored: false)
                try check(abs(bubble.frame.minY - largeVisible.maxY - 4) < 1, "260px character keeps the same close balloon gap")
                try await waitFor("Scheduled balloon expires automatically") { state.balloon == nil }
                let expiryElapsed = Date().timeIntervalSince(firstStartedAt)
                try check((1.18...1.55).contains(expiryElapsed), "Balloon hides after the configured 1.2 seconds (measured \(expiryElapsed))")
                try await waitFor("Another system balloon appears automatically") { state.balloon != nil && state.balloon?.id != firstID }
                let secondStartedAt = state.balloon!.expires.addingTimeInterval(-state.preferences.balloonSeconds)
                try check((1.85...2.15).contains(secondStartedAt.timeIntervalSince(firstStartedAt)), "System balloons repeat every configured two seconds")
                state.hide(minutes: 0.015)
                try check(!bubble.isVisible, "Hiding immediately hides the balloon window")
                try await waitFor("Timed hide returns the pet") { state.isVisible }
                try await waitFor("Balloons resume after timed hiding") { state.balloon != nil }
                state.setMode(.paused)
                try await Task.sleep(nanoseconds: 900_000_000)
                try check(state.balloon == nil && !bubble.isVisible, "Paused companion suppresses scheduled balloons")
                state.setMode(.stay)
                state.preferences.systemBalloons = false
                try state.addPhotos(from: [Bundle.main.resourceURL!.appendingPathComponent("Characters/blueby.png")])
                state.preferences.photosEnabled = true
                state.preferences.photoMinutes = 0.01
                state.preferences.photoSeconds = 0.3
                try await waitFor("Photo balloon appears on its schedule without Preview") { state.balloon?.image != nil }
                try check(bubble.isVisible && bubble.frame.height > 80, "Scheduled photo renders in its own desktop balloon")
                state.preferences.photosEnabled = false
                state.dismissBalloon()
                state.preferences.balloonSeconds = 6
                state.showSystemBalloon()
                state.alignToScreenBottom()
                desktop?.update()
                let bottomY = pet.frame.minY
                let bottomBubble = bubble.frame.minY
                state.verticalOffset = 120
                desktop?.update()
                try check(abs(pet.frame.minY - bottomY - 120) < 1 && abs(bubble.frame.minY - bottomBubble - 120) < 1, "Changing height immediately moves both real desktop panels together")
                state.verticalOffset = -12
                desktop?.update()
                try check(abs(pet.frame.minY - bottomY + 12) < 1, "Real desktop panel can move below its screen-bottom baseline")
                for entry in state.sprites.entries {
                    state.preferences.character = entry.id
                    state.alignToScreenBottom()
                    for size in [70.0, 260.0] {
                        state.preferences.size = size
                        desktop?.update()
                        let foot = pet.frame.minY + state.idleFootprint.minY * size
                        try check(abs(foot - state.selectedScreen.frame.minY) < 1, "\(entry.id) visible ground aligns to physical screen bottom at \(Int(size))pt")
                    }
                }
                state.preferences.character = "somjeed"
                state.showSystemBalloon()
                state.verticalOffset = state.verticalOffsetRange.upperBound
                desktop?.update()
                let upperArt = SpriteGeometry.screenBounds(image: state.currentImage!, visibleBounds: state.currentVisibleBounds, canvas: pet.frame, mirrored: state.presentationMirror)
                print("Top-position diagnostic: screen=\(state.selectedScreen.visibleFrame) range=\(state.verticalOffsetRange) offset=\(state.verticalOffset) idle=\(state.idleFootprint) pet=\(pet.frame) artwork=\(upperArt) balloon=\(bubble.frame) below=\((bubble.contentView as? NSHostingView<BalloonView>)?.rootView.belowCharacter ?? false)")
                try check(abs(upperArt.minY - bubble.frame.maxY - 4) < 1 && (bubble.contentView as? NSHostingView<BalloonView>)?.rootView.belowCharacter == true, "Near the screen top the real balloon sits below the pet with an upward tail")
                state.preferences.characterPosition = CharacterPosition(reference: .dock, offset: 8)
                state.dismissBalloon()
                state.preferences.character = "somjeed"
                state.preferences.reduceMotion = false
                state.setMode(.walk)
                try await waitFor("Walk starts after the rising transition", timeout: 6) { state.action == .walk && !state.isTransitioning }
                state.requestAction(.idle)
                try check(state.action == .walk && !state.isTransitioning, "Requested action does not cut the current walking cycle")
                try await waitFor("Walking enters the new settling artwork", timeout: 4) { state.isTransitioning && state.usesTransitionAtlas }
                state.setMode(.paused)
                let frozenPose = state.poseKey
                try await Task.sleep(nanoseconds: 250_000_000)
                try check(state.poseKey == frozenPose, "Pause preserves the exact transition pose")
                state.resumeAnimation()
                try check(state.poseKey == frozenPose, "Resume continues the same pose without resetting it")
                try await waitFor("Settling finishes in idle") { state.action == .idle && !state.isTransitioning }
                state.requestAction(.sleep)
                try await waitFor("Sleeping begins with a lying-down sequence") { state.isTransitioning && !state.usesTransitionAtlas }
                try await waitFor("Lying-down sequence finishes before sleeping") { state.action == .sleep && !state.isTransitioning }
                state.requestAction(.walk)
                try await waitFor("Sleeping character wakes through its stretch sequence", timeout: 5) { state.isTransitioning && state.action == .sleep }
                try await waitFor("Waking finishes in neutral before rising") { state.action == .idle && !state.isTransitioning }
                try await waitFor("Character returns to walking after waking and rising", timeout: 6) { state.action == .walk && !state.isTransitioning }
                state.preferences.reduceMotion = true
                try await waitFor("Reduce Motion returns to gentle idle") { state.action == .idle && !state.isTransitioning }
                try await Task.sleep(nanoseconds: 900_000_000)
                let restingPosition = state.walker.progress
                try await Task.sleep(nanoseconds: 200_000_000)
                try check(abs(state.walker.progress - restingPosition) < 0.0001, "Reduce Motion stops desktop travel")
                state.setMode(.stay)
                state.preferences.reduceMotion = false
                state.requestAction(.eat)
                try await waitFor("Eating action begins for live balloon tracking", timeout: 5) { state.action == .eat && !state.isTransitioning }
                state.preferences.balloonSeconds = 10
                state.showSystemBalloon()
                try await Task.sleep(nanoseconds: 80_000_000)
                var bodyTops: [CGFloat] = []
                for _ in 0..<20 {
                    bodyTops.append(bubble.frame.maxY)
                    if let host = bubble.contentView as? NSHostingView<BalloonView> {
                        print("Anchor diagnostic: frame=\(state.frameIndex) top=\(bubble.frame.maxY) fitting=\(host.fittingSize.height) minimum=\(bubble.contentMinSize.height) tail=\(host.rootView.tailExtension)")
                    }
                    let art = SpriteGeometry.screenBounds(image: state.currentImage!, visibleBounds: state.currentVisibleBounds, canvas: pet.frame, mirrored: state.presentationMirror)
                    try check(abs(bubble.frame.minY - art.maxY - 4) < 1, "Flexible tail remains attached to the animated pose")
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                try check((bodyTops.max()! - bodyTops.min()!) < 1, "Visible balloon body stays steady across changing eating frames (range \(bodyTops.max()! - bodyTops.min()!))")
                state.preferences.character = "pebble"
                try check(state.selectedPack.speedMultiplier == 0.28 && state.currentImage != nil, "Pebble selects with its own gentle crawl speed")
                state.preferences.systemBalloons = false
                state.preferences.photosEnabled = false
                state.preferences.balloonSeconds = 1
                state.dismissBalloon()
                state.tools.startFocus(work:1,rest:1,now:Date().addingTimeInterval(-60))
                try await waitFor("Focus deadline automatically produces a real completion balloon",timeout:4) { state.balloon?.text.hasPrefix("Focus complete") == true }
                state.tools.startFocus(work:5,rest:1)
                state.dismissBalloon()
                state.tools.data.tipsEnabled = true
                state.enqueue(CompanionEvent(text:"Queued note fixture",kind:.tip,priority:20,key:"daily-tip"))
                try check(state.balloon == nil,"Focus defers a routine balloon without displaying it")
                state.tools.addReminder(text:"Runtime reminder fixture",due:Date().addingTimeInterval(-1),repeatMinutes:nil)
                try await waitFor("An important reminder can display while Focus defers routines",timeout:4) { state.balloon?.kind == .reminder }
                state.tools.cancelFocus(); state.dismissBalloon()
                try await waitFor("Deferred routine returns after Focus ends") { state.balloon?.text == "Queued note fixture" }
                let dropped = AppFiles.root.appendingPathComponent("dropped-file.txt")
                try Data("Keep original bytes".utf8).write(to:dropped)
                var openedShelf = false
                state.showShelf = { openedShelf = true }
                try check(state.receiveFiles([dropped]) && !openedShelf && state.shelf.entries.count == 1,"Dropping a file accumulates on the character without opening a window")
                let secondFolder = AppFiles.root.appendingPathComponent("another-source")
                try FileManager.default.createDirectory(at:secondFolder,withIntermediateDirectories:true)
                let second = secondFolder.appendingPathComponent("dropped-file.txt")
                try Data("Other original".utf8).write(to:second)
                try check(state.receiveFiles([second,dropped]) && state.shelf.entries.count == 2,"Separate drops accumulate distinct same-name originals without duplicates")
                var settingsOpened = false
                state.showSettings = { settingsOpened = true }
                if let canvas = pet.contentView as? PetCanvas,
                   let click = NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:pet.windowNumber,context:nil,eventNumber:0,clickCount:2,pressure:1) {
                    try check(canvas.acceptsFirstMouse(for:click),"Character accepts a first drag without activating its panel")
                    canvas.mouseDown(with:click)
                }
                try check(settingsOpened,"Carrying files preserves double-click Settings access")
                let normalSize = state.preferences.size
                try await waitFor("Holding files grows the actual character panel smoothly") { state.desktopSize > normalSize * 1.08 }
                desktop?.pointerLocation = { NSPoint(x:pet.frame.midX,y:pet.frame.midY) }
                desktop?.update()
                try await Task.sleep(nanoseconds:500_000_000)
                let heldProgress = state.walker.progress
                try await Task.sleep(nanoseconds:300_000_000)
                try check(abs(state.walker.progress-heldProgress) < 0.001,"Hovering the file list pauses character travel")
                state.enqueue(CompanionEvent(text:"Deferred while carrying interaction",kind:.tip,priority:10))
                try check(state.balloon == nil,"File hover hides conflicting balloons")
                desktop?.pointerLocation = { NSPoint(x:-9999,y:-9999) }
                if let panel = NSApplication.shared.windows.first(where: { $0.title == "Petbitty carried files" }),
                   let content = panel.contentView, let bitmap = content.bitmapImageRepForCachingDisplay(in:content.bounds) {
                    content.cacheDisplay(in:content.bounds,to:bitmap)
                    try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/regressions/character-carry.png"))
                }
                if let content = pet.contentView, let bitmap = content.bitmapImageRepForCachingDisplay(in:content.bounds) {
                    content.cacheDisplay(in:content.bounds,to:bitmap)
                    try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/regressions/character-carry-pet.png"))
                }
                state.shelf.clear()
                try await waitFor("Empty shelf returns the character to its saved size") { abs(state.desktopSize-normalSize) < 0.01 }
                try check(state.preferences.size == normalSize,"Temporary carry growth does not change saved size")
                try check((try? String(contentsOf:dropped,encoding:.utf8)) == "Keep original bytes","Clearing a received drop leaves the original untouched")
                state.tools.setProfile(.presentation,minutes:1,now:Date().addingTimeInterval(-59.7))
                desktop?.update()
                try check(!pet.isVisible && !bubble.isVisible,"Presentation mode hides both actual desktop panels")
                try await waitFor("Presentation deadline restores the companion",timeout:4) { pet.isVisible && state.tools.data.profile == .normal }
                state.dismissBalloon()
                state.enqueue(CompanionEvent(text:"Disconnected calendar fixture",kind:.calendar,priority:80))
                try check(state.balloon == nil,"Disconnected sources cannot display queued private calendar data")
                state.preferences.battery = true; state.preferences.cpu = true; state.preferences.memory = true; state.preferences.disk = true
                state.preferences.extraMetrics = ExtraMetric.allCases.map(\.rawValue)
                state.preferences.speed = 140
                state.setMode(.walk); state.requestAction(.walk)
                try await waitFor("Walking fixture is moving before pinning") { abs(state.walker.velocity) > 20 }
                state.openDashboard()
                let justPinned = state.walker.progress
                try await Task.sleep(nanoseconds:150_000_000)
                try check(abs(state.walker.progress-justPinned) < 0.000001,"Opening freezes travel immediately without residual drift")
                state.closeDashboard()
                state.preferences.dashboardHoldSeconds = 0.5
                state.preferences.dashboardAccentRGB = 0x3669D8
                desktop?.shortcutFlags = { [.option,.command] }
                try await waitFor("Configured half-second Option Command opens the actual Dashboard panel",timeout:1.8) {
                    state.dashboardOpen && NSApplication.shared.windows.contains { $0.title == "Petbitty Dashboard" && $0.isVisible }
                }
                try check(NSApplication.shared.windows.first { $0.title == "Petbitty Dashboard" }!.contentView!.acceptsFirstMouse(for:nil),"Dashboard controls accept the first mouse click")
                let pinnedFrame = NSApplication.shared.windows.first { $0.title == "Petbitty Dashboard" }!.frame
                state.requestAction(.eat)
                try await Task.sleep(nanoseconds:700_000_000)
                try check(NSApplication.shared.windows.first { $0.title == "Petbitty Dashboard" }!.frame == pinnedFrame,"Pinned dashboard frame is stable across animated poses")
                let pinnedProgress = state.walker.progress
                try await Task.sleep(nanoseconds:400_000_000)
                try check(abs(state.walker.progress-pinnedProgress) < 0.001,"Pinned dashboard stops character travel")
                state.tools.data.tipsEnabled = true
                state.enqueue(CompanionEvent(text:"Dashboard deferred routine",kind:.tip,priority:10))
                try check(state.balloon == nil,"Pinned dashboard defers routine Balloons")
                if let panel=NSApplication.shared.windows.first(where:{$0.title == "Petbitty Dashboard"}), let content=panel.contentView {
                    try check(panel.canBecomeKey,"Dashboard panel accepts keyboard focus for its native controls")
                    for point in [NSPoint(x:12,y:content.bounds.midY),NSPoint(x:content.bounds.maxX-12,y:content.bounds.midY),NSPoint(x:content.bounds.midX,y:content.bounds.maxY-12)] {
                        let parentPoint=content.superview?.convert(point,from:content) ?? point
                        try check(content.hitTest(parentPoint) != nil,"Dashboard empty background owns mouse and scroll events")
                    }
                    // A real AppKit down/up pair must travel through the actual hit
                    // target, including pill whitespace. No performClick or direct action.
                    @MainActor func descendants(_ view:NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
                    content.layoutSubtreeIfNeeded()
                    let selectedPill = descendants(content).compactMap { $0 as? DashboardPillButton }.first
                    try check(selectedPill.map { DashboardPalette.rgb(from: $0.palette.accent) } == 0x3669D8,
                              "Custom Dashboard accent reaches native tab controls")
                    for tab in [1,2,3,4,5,6,0,2,1,0] {
                        content.layoutSubtreeIfNeeded()
                        guard let button=descendants(content).first(where: { $0.identifier?.rawValue == "dashboard-tab-\(tab)" }) as? DashboardPillButton else { throw Failure(message:"Native Dashboard tab \(tab) exists") }
                        for x in [CGFloat(5),button.bounds.midX,button.bounds.width-5] {
                            state.dashboardTab = (tab+1)%7
                            state.objectWillChange.send()
                            try await Task.sleep(nanoseconds:30_000_000)
                            content.layoutSubtreeIfNeeded()
                            let point=button.convert(NSPoint(x:x,y:button.bounds.midY),to:nil)
                            // NSView.hitTest expects the point in its superview coordinates,
                            // unlike convert(to:), especially for a flipped NSHostingView.
                            let local=content.superview?.convert(point,from:nil) ?? point
                            try check(content.hitTest(local) === button,"Entire tab \(tab) pill owns its native hit target")
                            let now=ProcessInfo.processInfo.systemUptime
                            let down=NSEvent.mouseEvent(with:.leftMouseDown,location:point,modifierFlags:[],timestamp:now,windowNumber:panel.windowNumber,context:nil,eventNumber:101,clickCount:1,pressure:1)!
                            let up=NSEvent.mouseEvent(with:.leftMouseUp,location:point,modifierFlags:[],timestamp:now+0.02,windowNumber:panel.windowNumber,context:nil,eventNumber:102,clickCount:1,pressure:0)!
                            // NSButton tracks synchronously. Its up event comes from
                            // the native application queue during mouseDown handling.
                            NSApplication.shared.postEvent(up,atStart:true)
                            panel.sendEvent(down)
                            try await Task.sleep(nanoseconds:25_000_000)
                            try check(state.dashboardTab == tab,"Native down/up selects tab \(tab) at x=\(Int(x)) on the first click")
                            state.objectWillChange.send()
                        }
                    }
                    state.dashboardTab=0
                    try await Task.sleep(nanoseconds:150_000_000)
                    content.layoutSubtreeIfNeeded()
                    if let scroll=descendants(content).compactMap({$0 as? NSScrollView}).first,
                       let cg=CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:-120,wheel2:0,wheel3:0),let event=NSEvent(cgEvent:cg) {
                        let before=scroll.contentView.bounds.origin
                        content.scrollWheel(with:event)
                        try await Task.sleep(nanoseconds:200_000_000)
                        try check(scroll.contentView.bounds.origin != before,"Scrolling the empty hosting surface moves Dashboard content")
                        for _ in 0..<20 {content.scrollWheel(with:event)}
                        try check(state.dashboardOpen,"Scrolling past the content edge is consumed without recursion")
                    } else {throw Failure(message:"Native Dashboard scroll view exists")}
                    for tab in 0...6 {
                        state.dashboardTab=tab
                        try await Task.sleep(nanoseconds:100_000_000)
                        content.layoutSubtreeIfNeeded()
                        if let bitmap=content.bitmapImageRepForCachingDisplay(in:content.bounds) {
                            content.cacheDisplay(in:content.bounds,to:bitmap)
                            try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/regressions/dashboard-\(tab).png"))
                        }
                    }
                }
                state.closeDashboard()
                try await Task.sleep(nanoseconds:200_000_000)
                try check(!state.dashboardOpen,"Closing while the chord remains held does not reopen")
                desktop?.shortcutFlags = { [] }
                desktop?.update()
                state.stop()
                print("Scheduled balloon runtime checks passed")
                exit(0)
            } catch {
                state?.stop()
                print("FAIL: \(error.localizedDescription)")
                exit(1)
            }
        }
    }
}
