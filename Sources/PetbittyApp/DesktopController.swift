import AppKit
import SwiftUI
import PetbittyCore

@MainActor final class DesktopController {
    private let state: AppState
    private let decorations=ScreenDecorations()
    private let pet: NSPanel
    private let bubble: NSPanel
    private let canvas: PetCanvas
    private var shelfWindow: NSWindow?
    private let dashboardPanel = DesktopController.panel(dashboard:true)
    private var shortcutHold = DashboardHold()
    private var previousChord: DashboardChord?
    var shortcutFlags: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    private let carryPanel = DesktopController.panel()
    var pointerLocation: () -> NSPoint = { NSEvent.mouseLocation }
    private var hoverBegan: Date?
    private var hoverLeft: Date?
    private var lastCarryCount = -1
    private var displayedBalloon: UUID?
    private var lastPoseKey = ""
    private var displayedStyle: BalloonStyle?
    private var balloonSize = CGSize.zero
    private var tailOffset: CGFloat = 0
    private var tailExtension: CGFloat = 0
    private var anchorTop: CGFloat?
    private var anchorBottom: CGFloat?
    private var balloonBelow = false
    private var lastCanvasFrame: CGRect?
    private var lastBalloonTick = ProcessInfo.processInfo.systemUptime
    private var dragPasteboardCount = NSPasteboard(name:.drag).changeCount
    private var fileDragCandidate = false

    init(state: AppState) {
        self.state = state
        canvas = PetCanvas(state: state)
        pet = Self.panel(character: true)
        bubble = Self.panel()
        pet.contentView = canvas
        pet.setAccessibilityLabel("Petbitty desktop character")
        bubble.ignoresMouseEvents = true
        bubble.title = "Petbitty Balloon"
        bubble.setAccessibilityLabel("Petbitty balloon")
        state.onTick = { [weak self] in self?.update() }
        state.showShelf = { [weak self] in self?.openShelf() }
        dashboardPanel.title = "Petbitty Dashboard"
        carryPanel.title = "Petbitty carried files"
        carryPanel.contentView = NSHostingView(rootView:CharacterShelfPopover(shelf:state.shelf,state:state))
        update()
    }

    private static func panel(character: Bool = false, dashboard: Bool = false) -> NSPanel {
        let panel: NSPanel
        if character { panel = CharacterPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false) }
        else if dashboard { panel = DashboardPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false) }
        else { panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false) }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }

    func update() {
        let flags = shortcutFlags().intersection([.option,.command,.control,.shift])
        let chord = state.preferences.dashboardChord ?? .optionCommand
        let expected: NSEvent.ModifierFlags = chord == .optionCommand ? [.option,.command] : chord == .controlOption ? [.control,.option] : [.control,.command]
        if previousChord != chord {
            shortcutHold = DashboardHold()
            previousChord = chord
        }
        if shortcutHold.update(pressed: flags == expected, at: ProcessInfo.processInfo.systemUptime,
                               duration: state.preferences.dashboardHoldDuration) { state.openDashboard() }
        let decorOptions=state.preferences.displayOptions ?? DisplayOptions()
        decorations.update(options:decorOptions,selected:state.selectedScreen,guideVisible:state.walkGuidesVisible && state.isVisible,ground:DesktopGeometry.base(state.preferences.characterPosition.reference,screen:state.selectedScreen.frame,visible:state.selectedScreen.visibleFrame)+state.preferences.characterPosition.offset)
        guard state.isVisible else { pet.orderOut(nil); bubble.orderOut(nil); carryPanel.orderOut(nil); dashboardPanel.orderOut(nil); state.shelfHoverActive = false; hoverBegan = nil; return }
        let settings = state.preferences
        let screen = state.selectedScreen.visibleFrame
        let fullScreen = state.selectedScreen.frame
        let size = state.desktopSize
        let walkRange=state.walkingCanvasRange
        let x = walkRange.lowerBound + (walkRange.upperBound-walkRange.lowerBound) * state.walker.progress
        let y = DesktopGeometry.canvasY(position: settings.characterPosition, screen: fullScreen, visible: screen,
                                        size: size, groundInset: state.idleFootprint.minY * size,
                                        bodyHeight: state.idleFootprint.height * size)
        let frame = NSRect(x: x, y: y, width: size, height: size)
        // Compare intended geometry: NSPanel can round fractional coordinates.
        if lastCanvasFrame?.minY != y || lastCanvasFrame?.size != frame.size { anchorTop = nil; anchorBottom = nil }
        lastCanvasFrame = frame
        if pet.frame != frame { pet.setFrame(frame, display: false) }
        pet.alphaValue = settings.opacity * (state.tools.effectiveProfile == .focus ? 0.65 : 1)
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        let dragBoard = NSPasteboard(name:.drag)
        if !pressed { fileDragCandidate = false; state.dropTargetActive = false }
        if dragBoard.changeCount != dragPasteboardCount {
            dragPasteboardCount = dragBoard.changeCount
            fileDragCandidate = pressed && (dragBoard.types?.contains(.fileURL) ?? false)
        }
        let draggingFiles = pressed && fileDragCandidate
        if state.dashboardOpen { carryPanel.orderOut(nil); state.shelfHoverActive = false }
        else { updateCarryHover(frame:frame,screen:screen,draggingFiles:draggingFiles) }
        updateDashboard(frame:frame,screen:screen)
        let visibleArt = state.currentImage.map { SpriteGeometry.screenBounds(image:$0,visibleBounds:state.currentVisibleBounds,canvas:frame,mirrored:state.presentationMirror,scaleX:state.presentationScaleX) } ?? frame
        let overCarriedArt = !state.shelf.entries.isEmpty && visibleArt.insetBy(dx:-12,dy:-12).contains(pointerLocation())
        pet.ignoresMouseEvents = settings.clickThrough && !draggingFiles && !overCarriedArt && !state.shelfDragActive
        if lastCarryCount != state.shelf.entries.count {
            lastCarryCount = state.shelf.entries.count; canvas.needsDisplay = true
            canvas.setAccessibilityValue("Carrying \(state.shelf.entries.count) files")
        }
        if !pet.isVisible { pet.orderFrontRegardless() }
        if state.poseKey != lastPoseKey {
            lastPoseKey = state.poseKey
            canvas.needsDisplay = true
        }
        if let content = state.balloon, !state.dashboardOpen, !state.shelfHoverActive, !state.shelfDragActive, !state.dropTargetActive {
            bubble.ignoresMouseEvents = content.link == nil
            let style = BalloonStyle(characterSize: size)
            if displayedBalloon != content.id || displayedStyle != style {
                displayedBalloon = content.id
                displayedStyle = style
                tailOffset = 0
                tailExtension = 0
                anchorTop = nil
                anchorBottom = nil
                balloonBelow = false
                let host = NSHostingView(rootView: BalloonView(content: content, style: style, tailOffset: 0))
                bubble.contentView = host
                host.layoutSubtreeIfNeeded()
                balloonSize = CGSize(width: style.width, height: ceil(host.fittingSize.height))
            }
            let image = state.currentImage
            let localBounds = state.currentVisibleBounds
            let visible = image.map { SpriteGeometry.screenBounds(image: $0, visibleBounds: localBounds, canvas: frame, mirrored: state.presentationMirror, scaleX: state.presentationScaleX) } ?? frame
            let envelopeBounds = state.sprites.envelopeBounds(settings.character, clip: state.presentationClip, transition: state.usesTransitionAtlas)
            let envelope = image.map { SpriteGeometry.screenBounds(image: $0, visibleBounds: envelopeBounds, canvas: frame, mirrored: state.presentationMirror, scaleX: state.presentationScaleX) } ?? visible
            let balloonArea = CGRect(x: screen.minX, y: fullScreen.minY, width: screen.width, height: screen.maxY - fullScreen.minY)
            let below = BalloonGeometry.placeBelow(character: envelope, contentHeight: balloonSize.height, screen: balloonArea)
            let uptime = ProcessInfo.processInfo.systemUptime
            anchorTop = BalloonGeometry.anchorTop(current: anchorTop, visibleTop: visible.maxY, envelopeTop: envelope.maxY, elapsed: uptime - lastBalloonTick)
            anchorBottom = -BalloonGeometry.anchorTop(current: anchorBottom.map { -$0 }, visibleTop: -visible.minY, envelopeTop: -envelope.minY, elapsed: uptime - lastBalloonTick)
            lastBalloonTick = uptime
            let extensionHeight = below ? max(0, visible.minY - (anchorBottom ?? visible.minY)) : max(0, (anchorTop ?? visible.maxY) - visible.maxY)
            let bubbleFrame = BalloonGeometry.integralWindowFrame(BalloonGeometry.frame(character: visible, contentSize: CGSize(width: balloonSize.width, height: balloonSize.height + extensionHeight), screen: balloonArea, below: below))
            let offset = min(style.width / 2 - 22, max(-style.width / 2 + 22, visible.midX - bubbleFrame.midX))
            if (below != balloonBelow || abs(offset - tailOffset) > 0.5 || abs(extensionHeight - tailExtension) > 0.1), let host = bubble.contentView as? NSHostingView<BalloonView> {
                tailOffset = offset
                tailExtension = extensionHeight
                balloonBelow = below
                host.rootView = BalloonView(content: content, style: style, tailOffset: offset, tailExtension: extensionHeight, belowCharacter: below)
            }
            if bubble.frame != bubbleFrame { bubble.setFrame(bubbleFrame, display: true) }
            if !bubble.isVisible { bubble.orderFrontRegardless() }
        } else { bubble.orderOut(nil); displayedBalloon = nil; displayedStyle = nil; anchorTop = nil; anchorBottom = nil }
    }
    private func updateDashboard(frame: CGRect, screen: CGRect) {
        guard state.dashboardOpen else { dashboardPanel.orderOut(nil); return }
        let footprint = state.idleFootprint
        let art = CGRect(x:frame.minX+footprint.minX*frame.width,y:frame.minY+footprint.minY*frame.height,width:footprint.width*frame.width,height:footprint.height*frame.height)
        let width = min(570,max(280,screen.width-20))
        let above = screen.maxY-art.maxY-6
        let belowSpace = art.minY-screen.minY-6
        let below = belowSpace > above
        let height = min(610,max(180,below ? belowSpace : above))
        let x = min(screen.maxX-width-8,max(screen.minX+8,art.midX-width/2))
        let y = below ? max(screen.minY,art.minY-height-4) : min(screen.maxY-height,art.maxY+4)
        let target = CGRect(x:x,y:y,width:width,height:height)
        let offset = art.midX-target.midX
        if let host = dashboardPanel.contentView as? NSHostingView<DashboardBalloonView> {
            if abs(host.rootView.tailOffset-offset) > 0.5 || host.rootView.below != below {
                host.rootView = DashboardBalloonView(state:state,tailOffset:offset,below:below)
            }
        } else { dashboardPanel.contentView = DashboardHostingView(rootView:DashboardBalloonView(state:state,tailOffset:offset,below:below)) }
        if dashboardPanel.frame != target { dashboardPanel.setFrame(target,display:true) }
        dashboardPanel.ignoresMouseEvents = false
        if !dashboardPanel.isVisible { dashboardPanel.orderFrontRegardless() }
    }

    private func updateCarryHover(frame: CGRect, screen: CGRect, draggingFiles: Bool) {
        guard !state.shelf.entries.isEmpty else {
            carryPanel.orderOut(nil); state.shelfHoverActive = false; hoverBegan = nil; hoverLeft = nil; return
        }
        let pointer = pointerLocation()
        let art = state.currentImage.map { SpriteGeometry.screenBounds(image:$0,visibleBounds:state.currentVisibleBounds,canvas:frame,mirrored:state.presentationMirror,scaleX:state.presentationScaleX) } ?? frame
        let overPet = art.insetBy(dx:-12,dy:-12).contains(pointer)
        let overList = carryPanel.isVisible && carryPanel.frame.insetBy(dx:-10,dy:-10).contains(pointer)
        let now = Date()
        if overPet || overList || state.shelfDragActive {
            hoverLeft = nil
            if hoverBegan == nil { hoverBegan = now }
            state.shelfHoverActive = true
            if !draggingFiles && !state.shelfDragActive && now.timeIntervalSince(hoverBegan!) >= 0.35 {
                let height: CGFloat = min(390,220 + CGFloat(state.shelf.entries.count)*38)
                let y = frame.maxY + height + 4 <= screen.maxY ? frame.maxY+4 : max(screen.minY,frame.minY-height-4)
                let x = min(screen.maxX-328,max(screen.minX,frame.midX-164))
                let target = NSRect(x:x,y:y,width:328,height:height)
                if carryPanel.frame != target { carryPanel.setFrame(target,display:true) }
                if !carryPanel.isVisible { carryPanel.orderFrontRegardless() }
            }
        } else {
            if hoverLeft == nil { hoverLeft = now }
            if now.timeIntervalSince(hoverLeft!) > 0.5 {
                carryPanel.orderOut(nil); state.shelfHoverActive = false; hoverBegan = nil
            }
        }
    }

    private func openShelf() {
        if shelfWindow == nil {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:460,height:380),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
            window.title = "Petbitty File Shelf"; window.isReleasedWhenClosed = false; window.level = .floating
            window.minSize = NSSize(width:380,height:260)
            window.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
            window.contentView = NSHostingView(rootView:ScrollView { FileShelfView(shelf:state.shelf).padding(18) })
            shelfWindow = window
        }
        let screen = state.selectedScreen.visibleFrame
        shelfWindow?.setFrameOrigin(NSPoint(x:min(screen.maxX-470,max(screen.minX+10,pet.frame.midX-230)),y:min(screen.maxY-400,max(screen.minY+10,pet.frame.maxY+8))))
        NSApplication.shared.activate(ignoringOtherApps:true); shelfWindow?.makeKeyAndOrderFront(nil)
    }

}

@MainActor private final class DashboardHostingView: NSHostingView<DashboardBalloonView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point:NSPoint) -> NSView? {
        let local=convert(point,from:superview)
        guard bounds.contains(local) else{return nil}
        return super.hitTest(point) ?? self
    }
    override func mouseDown(with event:NSEvent) {window?.makeKey();super.mouseDown(with:event)}
    private var forwardingScroll = false
    override func scrollWheel(with event:NSEvent) {
        guard !forwardingScroll else{return}
        forwardingScroll = true
        defer{forwardingScroll = false}
        func scrollView(in view:NSView)->NSScrollView? {
            if let scroll=view as? NSScrollView{return scroll}
            for child in view.subviews {if let scroll=scrollView(in:child){return scroll}}
            return nil
        }
        if let scroll=scrollView(in:self) {scroll.scrollWheel(with:event)}
        // Consume blank-area/edge scroll rather than passing into another app.
    }
}

private final class CharacterPanel: NSPanel {
    // Geometry constrains the visible idle silhouette. AppKit's default top
    // constraint instead clamps the transparent canvas and leaves a large gap.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor final class PetCanvas: NSView {
    let state: AppState
    private let dragCoordinator: ShelfDragCoordinator

    init(state: AppState) {
        self.state = state
        dragCoordinator = ShelfDragCoordinator(shelf:state.shelf,state:state)
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityLabel("Petbitty character. Double-click to open settings.")
    }
    required init?(coder: NSCoder) { fatalError("Not used") }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)
        guard let image = state.currentImage else { return }
        NSGraphicsContext.saveGraphicsState()
        if state.presentationMirror || state.presentationScaleX != 1 {
            let transform = AffineTransform(translationByX: bounds.midX, byY: 0)
            (transform as NSAffineTransform).concat()
            let mirror = AffineTransform(scaleByX: state.presentationScaleX * (state.presentationMirror ? -1 : 1), byY: 1)
            (mirror as NSAffineTransform).concat()
            let restore = AffineTransform(translationByX: -bounds.midX, byY: 0)
            (restore as NSAffineTransform).concat()
        }
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high])
        NSGraphicsContext.restoreGraphicsState()
        if !state.shelf.entries.isEmpty {
            let visible = state.currentVisibleBounds
            let iconBounds = state.currentImage.map { SpriteGeometry.screenBounds(image:$0,visibleBounds:visible,canvas:bounds,mirrored:state.presentationMirror,scaleX:state.presentationScaleX) } ?? bounds
            let text = "\(state.shelf.entries.count)" as NSString
            let attributes: [NSAttributedString.Key:Any] = [.font:NSFont.boldSystemFont(ofSize:12),.foregroundColor:NSColor.white]
            let size = text.size(withAttributes:attributes)
            let rect = NSRect(x:min(bounds.maxX-30,iconBounds.maxX-20),y:min(bounds.maxY-24,iconBounds.maxY-18),width:max(24,size.width+12),height:23)
            NSColor.systemOrange.setFill(); NSBezierPath(roundedRect:rect,xRadius:11,yRadius:11).fill()
            text.draw(at:NSPoint(x:rect.midX-size.width/2,y:rect.midY-size.height/2),withAttributes:attributes)
        }
        if state.dropTargetActive {
            NSColor.systemOrange.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect:bounds.insetBy(dx:4,dy:4),xRadius:16,yRadius:16).fill()
        }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !(sender.draggingSource is ShelfDragCoordinator) else { return [] }
        guard sender.draggingPasteboard.canReadObject(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) else { return [] }
        state.dropTargetActive = true; state.requestAction(.idle); needsDisplay = true; return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { state.dropTargetActive = false; needsDisplay = true }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = (sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]) ?? []
        defer { state.dropTargetActive = false; needsDisplay = true }
        return !urls.isEmpty && state.receiveFiles(urls)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDragged(with event: NSEvent) {
        _ = dragCoordinator.begin(ids:state.shelf.entries.map(\.id),from:self,event:event)
    }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 { state.showSettings?(); return }
        if !state.shelf.entries.isEmpty { return }
        state.showSystemBalloon()
    }
    override func rightMouseDown(with event: NSEvent) { state.showSettings?() }
}

struct BalloonView: View {
    let content: BalloonContent
    let style: BalloonStyle
    let tailOffset: CGFloat
    var tailExtension: CGFloat = 0
    var belowCharacter = false
    var body: some View {
        let height = style.tailHeight + tailExtension
        let shape = UnifiedBalloonShape(tailHeight:height,tailOffset:tailOffset,belowCharacter:belowCharacter)
        VStack(spacing:0) {
            if belowCharacter { Color.clear.frame(height:height) }
            VStack(spacing:9) {
                if let image = content.image {
                    Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:style.photoHeight)
                        .clipShape(RoundedRectangle(cornerRadius:10))
                }
                if !content.text.isEmpty {
                    Text(content.text).font(.system(size:style.fontSize,weight:.medium))
                        .multilineTextAlignment(.center).lineLimit(3).foregroundStyle(.primary)
                }
                if let link = content.link {
                    Button("Open Meeting") { NSWorkspace.shared.open(link) }.font(.caption).buttonStyle(.borderedProminent)
                }
            }.padding(style.padding).frame(maxWidth:.infinity)
            if !belowCharacter { Color.clear.frame(height:height) }
        }
        .background(.regularMaterial,in:shape)
        .overlay(shape.stroke(.primary.opacity(0.08),lineWidth:1))
        .padding(.horizontal,4).padding(belowCharacter ? .bottom : .top,4)
        .frame(width:style.width).fixedSize(horizontal:false,vertical:true)
        .accessibilityElement(children:.combine)
    }
}
