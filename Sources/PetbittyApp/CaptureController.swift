import AppKit
import SwiftUI
import Combine

/// The shortcut enters selection immediately; no capture or permission request occurs until selection ends.
@MainActor final class CaptureController {
    let store: CaptureStore
    var onSessionActive: ((Bool)->Void)?
    var onRecordingStatus: ((Bool)->Void)?
    private var review: NSPanel?
    private(set) var selectionToolbar: NSPanel?
    private var toolbarOrigin: NSPoint?
    private var overlays: [NSPanel] = []
    var selectionOverlayCount: Int { overlays.count }
    var selectionIsActive: Bool { selecting }
    private var escapeMonitor: Any?
    private var generation = UUID()
    private var recordingGeneration: UUID?
    private var previousRecordingItem: UUID?
    private var selecting = false
    private var sessionActive = false
    private var full = false
    private var video = false
    private var subscriptions = Set<AnyCancellable>()
    private var wakeObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var lastExternalApplication: NSRunningApplication?

    init(store: CaptureStore) {
        self.store = store
        if let app=NSWorkspace.shared.frontmostApplication,app.processIdentifier != ProcessInfo.processInfo.processIdentifier {lastExternalApplication=app}
        activationObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] note in
            guard let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,app.processIdentifier != ProcessInfo.processInfo.processIdentifier else{return}
            MainActor.assumeIsolated {self?.lastExternalApplication=app}
        }
        store.$recording.dropFirst().sink { [weak self] recording in self?.onRecordingStatus?(recording) }.store(in:&subscriptions)
        store.$current.dropFirst().sink { [weak self] _ in self?.scheduleRecordingReview() }.store(in:&subscriptions)
        store.$busy.dropFirst().sink { [weak self] busy in if !busy { self?.scheduleRecordingReview() } }.store(in:&subscriptions)
        wakeObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.store.recording {self.generation=UUID();self.recordingGeneration=nil}
                self.cancelSelection()
                if self.store.recording { self.stopRecording() }
            }
        }
    }
    deinit {
        if let wakeObserver {NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)}
        if let activationObserver {NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)}
    }
    private func setSession(_ active:Bool) { guard sessionActive != active else{return};sessionActive=active;onSessionActive?(active) }
    private func scheduleRecordingReview() {
        Task { @MainActor [weak self] in
            guard let self,let token=self.recordingGeneration,token == self.generation,!self.store.busy,!self.store.recording else{return}
            self.recordingGeneration=nil;self.setSession(false)
            if let item=self.store.current,item.id != self.previousRecordingItem,item.videoURL != nil {self.showReview(item)}
        }
    }
    func showCapture() {
        guard !store.recording,!store.busy else{return}
        generation=UUID();recordingGeneration=nil
        cancelSelection();review?.orderOut(nil)
        full=false;video=false;selecting=true;setSession(true)
        escapeMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            if event.keyCode == 53 {self?.cancelSelection();return nil};return event
        }
        for screen in NSScreen.screens {
            let panel=CaptureOverlayPanel(contentRect:screen.frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed=false;panel.isOpaque=false;panel.backgroundColor = .clear
            panel.level = .screenSaver;panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
            let view=CaptureSelectionView(frame:NSRect(origin:.zero,size:screen.frame.size),full:false)
            view.complete={ [weak self] rect in guard let self else{return};self.commit(screen:screen,rect:self.full ? nil:rect,video:self.video) }
            view.cancel={ [weak self] in self?.cancelSelection() }
            panel.contentView=view;overlays.append(panel);panel.makeKeyAndOrderFront(nil)
        }
        let panel=CaptureOverlayPanel(contentRect:NSRect(x:0,y:0,width:310,height:44),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false;panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=true
        panel.level=NSWindow.Level(rawValue:NSWindow.Level.screenSaver.rawValue+1);panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        let toolbar=CaptureSelectionToolbar(frame:NSRect(x:0,y:0,width:310,height:44))
        toolbar.onMode={ [weak self] full in self?.full=full;self?.overlays.forEach {($0.contentView as? CaptureSelectionView)?.full=full} }
        toolbar.onVideo={ [weak self] in self?.video=$0 }
        toolbar.onClose={ [weak self] in self?.cancelSelection() }
        toolbar.grip.moved={ [weak self] in self?.toolbarOrigin=$0 }
        panel.contentView=toolbar;selectionToolbar=panel
        let screen=NSScreen.screens.first(where:{$0.frame.contains(toolbarOrigin ?? NSEvent.mouseLocation)}) ?? NSScreen.main
        let frame=screen?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:800)
        let origin=toolbarOrigin ?? NSPoint(x:frame.midX-155,y:frame.maxY-80)
        panel.setFrameOrigin(NSPoint(x:min(max(origin.x,frame.minX),frame.maxX-310),y:min(max(origin.y,frame.minY),frame.maxY-44)))
        panel.orderFrontRegardless()
    }
    func showReview(_ item:CaptureItem) {
        review?.close()
        let available=(NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? NSSize(width:1100,height:800)
        let panel=makePanel(size:NSSize(width:min(1050,available.width-40),height:min(780,available.height-40)))
        panel.contentView=CaptureHostingView(rootView:CaptureReviewView(store:store,itemID:item.id,close:{ [weak self] in self?.review?.orderOut(nil) }))
        review=panel;position(panel);NSApp.activate(ignoringOtherApps:true);panel.makeKeyAndOrderFront(nil)
    }
    func stopRecording() { guard store.recording else{return};Task { [weak self] in await self?.store.stopRecording() } }
    func close() {
        generation=UUID();recordingGeneration=nil;cancelSelection();review?.close();review=nil;setSession(false)
        if store.recording {Task {await store.stopRecording()}}
    }
    private func cancelSelection(endSession:Bool=true) {
        selecting=false
        if let monitor=escapeMonitor {NSEvent.removeMonitor(monitor);escapeMonitor=nil}
        overlays.forEach {$0.orderOut(nil);$0.close()};overlays.removeAll()
        selectionToolbar?.orderOut(nil);selectionToolbar?.close();selectionToolbar=nil
        if endSession {setSession(false)}
    }
    private func commit(screen:NSScreen,rect:CGRect?,video:Bool) {
        guard selecting else{return};cancelSelection(endSession:false)
        let token=UUID();generation=token
        // When invoked from Settings or Review, restore the previous app's menu before a still.
        if !video,NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            let external=lastExternalApplication.flatMap {$0.isTerminated ? nil:$0} ?? NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first
            external?.activate(options:[])
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds:120_000_000)
            guard let self,self.generation == token else{return}
            if video {
                self.recordingGeneration=token;self.previousRecordingItem=self.store.current?.id
                await self.store.startRecording(screen:screen,rect:rect)
                guard self.generation == token else{if self.store.recording {await self.store.stopRecording()};return}
                self.setSession(false)
                if !self.store.recording {self.scheduleRecordingReview()}
            } else {
                let previous=self.store.current?.id
                let ownMenuFallback=NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
                await self.store.capture(screen:screen,rect:rect)
                guard self.generation == token else{return};self.setSession(false)
                if let item=self.store.current,item.id != previous {
                    if ownMenuFallback {self.store.status += " Menu bar omitted to keep Petbitty controls out."}
                    self.showReview(item)
                }
            }
        }
    }
    private func makePanel(size:NSSize)->NSPanel {
        let panel=DashboardPanel(contentRect:NSRect(origin:.zero,size:size),styleMask:[.borderless],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false;panel.isOpaque=false;panel.backgroundColor = .clear
        panel.level = .floating;panel.hasShadow=false;panel.isMovableByWindowBackground=false
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];return panel
    }
    private func position(_ panel:NSPanel) {
        let screen=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main
        let frame=screen?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:800)
        panel.setFrameOrigin(NSPoint(x:frame.midX-panel.frame.width/2,y:frame.midY-panel.frame.height/2))
    }
}

private final class CaptureOverlayPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
}

@MainActor final class CaptureSelectionView:NSView {
    var full:Bool { didSet { start=nil;end=nil;needsDisplay=true } }
    private var start:NSPoint?
    private var end:NSPoint?
    var complete:((CGRect)->Void)?
    var cancel:(()->Void)?
    init(frame:NSRect,full:Bool) {self.full=full;super.init(frame:frame)}
    required init?(coder:NSCoder) {fatalError("Not used")}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func resetCursorRects() {addCursorRect(bounds,cursor:Self.pawCursor)}
    static let pawCursor:NSCursor = {
        let image=NSImage(size:NSSize(width:40,height:40),flipped:false) { _ in
            NSColor.white.setStroke();let cross=NSBezierPath();cross.lineWidth=3
            cross.move(to:NSPoint(x:1,y:29));cross.line(to:NSPoint(x:23,y:29));cross.move(to:NSPoint(x:12,y:18));cross.line(to:NSPoint(x:12,y:40));cross.stroke()
            NSColor.black.setStroke();cross.lineWidth=1;cross.stroke()
            if let paw=NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:nil) {
                let tinted=NSImage(size:paw.size,flipped:false) { rect in NSColor.systemOrange.set();rect.fill();paw.draw(in:rect,from:.zero,operation:.destinationIn,fraction:1);return true }
                tinted.draw(in:NSRect(x:18,y:1,width:21,height:21))
            };return true
        }
        return NSCursor(image:image,hotSpot:NSPoint(x:12,y:11))
    }()
    override func mouseDown(with event:NSEvent) {start=convert(event.locationInWindow,from:nil);end=start;needsDisplay=true}
    override func mouseDragged(with event:NSEvent) {end=convert(event.locationInWindow,from:nil);needsDisplay=true}
    override func mouseUp(with event:NSEvent) {
        end=convert(event.locationInWindow,from:nil)
        guard let start,let end else{return}
        let local=full ? bounds : CGRect(x:min(start.x,end.x),y:min(start.y,end.y),width:abs(start.x-end.x),height:abs(start.y-end.y)).intersection(bounds)
        guard local.width>=3,local.height>=3 else{return}
        complete?(window?.convertToScreen(local) ?? local)
    }
    override func keyDown(with event:NSEvent) {if event.keyCode == 53 {cancel?()}}
    override func draw(_ dirtyRect:NSRect) {
        NSColor.black.withAlphaComponent(0.22).setFill();bounds.fill()
        let label=full ? "Click this display to capture · Esc to cancel" : "Drag to select an area · Esc to cancel"
        let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:18,weight:.semibold),.foregroundColor:NSColor.white]
        NSAttributedString(string:label,attributes:attrs).draw(at:NSPoint(x:40,y:bounds.height-70))
        if let start,let end,!full {
            let rect=CGRect(x:min(start.x,end.x),y:min(start.y,end.y),width:abs(start.x-end.x),height:abs(start.y-end.y))
            NSColor.white.withAlphaComponent(0.12).setFill();rect.fill();NSColor.systemOrange.setStroke()
            let path=NSBezierPath(rect:rect);path.lineWidth=2;path.stroke()
        }
    }
}

@MainActor final class CaptureHostingView<Content:View>:NSHostingView<Content> {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {bounds.contains(convert(point,from:superview)) ? (super.hitTest(point) ?? self) : nil}
    override func mouseDown(with event:NSEvent) {window?.makeKey();super.mouseDown(with:event)}
    private var forwarding=false
    override func scrollWheel(with event:NSEvent) {
        guard !forwarding else{return};forwarding=true;defer{forwarding=false}
        func find(_ view:NSView)->NSScrollView? {if let scroll=view as? NSScrollView{return scroll};for child in view.subviews {if let result=find(child){return result}};return nil}
        find(self)?.scrollWheel(with:event)
    }
}
