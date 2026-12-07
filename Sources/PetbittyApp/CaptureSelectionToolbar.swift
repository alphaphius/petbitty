import AppKit

/// Only this explicit grip moves capture windows; controls and canvases never drag them.
final class CaptureWindowDragView: NSView {
    var moved: ((NSPoint) -> Void)?
    private var initialMouse: NSPoint?
    private var initialOrigin: NSPoint?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        initialMouse = window.convertPoint(toScreen:event.locationInWindow)
        initialOrigin = window.frame.origin
        NSCursor.closedHand.push()
    }
    override func mouseDragged(with event: NSEvent) {
        guard let window,let initialMouse,let initialOrigin else { return }
        let mouse = window.convertPoint(toScreen:event.locationInWindow)
        var origin = NSPoint(x:initialOrigin.x+mouse.x-initialMouse.x,y:initialOrigin.y+mouse.y-initialMouse.y)
        if let screen = NSScreen.screens.first(where:{$0.frame.contains(mouse)}) ?? window.screen {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x,visible.minX),max(visible.minX,visible.maxX-window.frame.width))
            origin.y = min(max(origin.y,visible.minY),max(visible.minY,visible.maxY-window.frame.height))
        }
        window.setFrameOrigin(origin); moved?(origin)
    }
    override func mouseUp(with event:NSEvent) { initialMouse=nil;initialOrigin=nil;NSCursor.pop() }
    override func draw(_ dirtyRect:NSRect) {
        NSColor(calibratedRed:0.43,green:0.27,blue:0.18,alpha:1).setFill()
        for x in [bounds.midX-3,bounds.midX+3] { for y in [bounds.midY-6,bounds.midY,bounds.midY+6] { NSBezierPath(ovalIn:NSRect(x:x-1,y:y-1,width:2,height:2)).fill() } }
    }
}

@MainActor final class CaptureSelectionToolbar: NSView {
    static let cream=NSColor(calibratedRed:1,green:0.96,blue:0.88,alpha:1)
    static let orange=NSColor(calibratedRed:0.90,green:0.40,blue:0.15,alpha:1)
    static let cocoa=NSColor(calibratedRed:0.38,green:0.23,blue:0.15,alpha:1)
    let grip = CaptureWindowDragView()
    let area = NSButton(title:"Area",target:nil,action:nil)
    let screen = NSButton(title:"Screen",target:nil,action:nil)
    let video = NSButton(title:"Video",target:nil,action:nil)
    let closeButton = NSButton(title:"×",target:nil,action:nil)
    var onMode: ((Bool)->Void)?
    var onVideo: ((Bool)->Void)?
    var onClose: (()->Void)?
    override init(frame:NSRect) {
        super.init(frame:frame)
        appearance=NSAppearance(named:.aqua)
        wantsLayer=true;layer?.backgroundColor=Self.cream.cgColor;layer?.cornerRadius=22;layer?.borderWidth=1;layer?.borderColor=Self.orange.withAlphaComponent(0.5).cgColor
        grip.frame=NSRect(x:8,y:6,width:22,height:32);addSubview(grip)
        for (index,button) in [area,screen,video,closeButton].enumerated() {
            button.frame=NSRect(x:34+CGFloat(index)*78,y:7,width:index == 3 ? 34:74,height:30)
            button.bezelStyle = .rounded;button.isBordered=false;button.wantsLayer=true;button.layer?.cornerRadius=10;button.setButtonType(index == 3 ? .momentaryPushIn:.pushOnPushOff)
            button.target=self;button.action=#selector(clicked(_:));addSubview(button)
        }
        area.state = .on;video.toolTip="Record silent video instead of a screenshot"
        grip.setAccessibilityLabel("Move capture toolbar");updateColors()
    }
    required init?(coder:NSCoder) { fatalError("Not used") }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) { grip.mouseDown(with:event) }
    override func mouseDragged(with event:NSEvent) { grip.mouseDragged(with:event) }
    override func mouseUp(with event:NSEvent) { grip.mouseUp(with:event) }
    private func updateColors() {
        for button in [area,screen,video,closeButton] {
            let active=button !== closeButton && button.state == .on
            button.bezelColor=active ? Self.orange:Self.cream
            let textColor:NSColor=active ? .white:Self.cocoa
            button.contentTintColor=textColor
            button.layer?.backgroundColor=(active ? Self.orange:NSColor(calibratedRed:0.97,green:0.91,blue:0.81,alpha:1)).cgColor
            button.attributedTitle=NSAttributedString(string:button.title,attributes:[.foregroundColor:textColor,.font:NSFont.systemFont(ofSize:13,weight:.semibold)])
        }
    }
    @objc private func clicked(_ sender:NSButton) {
        if sender === closeButton {onClose?();return}
        if sender === video { updateColors();onVideo?(video.state == .on);return }
        let full=sender === screen;area.state=full ? .off:.on;screen.state=full ? .on:.off;updateColors();onMode?(full)
    }
}
