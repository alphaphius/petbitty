import AppKit

@MainActor final class ScreenDecorations {
    private var corners:[NSPanel]=[]
    private var guide:NSPanel?
    private var previousKey=""
    func update(options:DisplayOptions,selected:NSScreen,guideVisible:Bool,ground:CGFloat) {
        let screens=options.allDisplays ? NSScreen.screens : [selected]
        let key="\(options.cornersEnabled)/\(options.radii)/\(screens.map { String(describing:$0.frame) })"
        if key != previousKey {
            previousKey=key
            corners.forEach { $0.close() };corners=[]
            if options.cornersEnabled {
                for screen in screens {
                    for (index,value) in options.radii.enumerated() where value > 0 {
                        let radius=min(CGFloat(value),min(screen.frame.width,screen.frame.height)/2)
                        let right=index == 1 || index == 3,top=index < 2
                        let frame=CGRect(x:right ? screen.frame.maxX-radius : screen.frame.minX,y:top ? screen.frame.maxY-radius : screen.frame.minY,width:radius,height:radius)
                        let panel=makePanel(frame)
                        panel.title="Petbitty Soft Corner"
                        panel.contentView=CornerMaskView(frame:NSRect(origin:.zero,size:frame.size),right:right,top:top)
                        panel.orderFrontRegardless();corners.append(panel)
                    }
                }
            }
        }
        if guideVisible && options.customRange && options.showGuides {
            let frame=CGRect(x:selected.visibleFrame.minX,y:ground-4,width:selected.visibleFrame.width,height:18)
            if guide == nil { guide=makePanel(frame);guide?.title="Petbitty Walking Guide" }
            guide?.setFrame(frame,display:false)
            if let view=guide?.contentView as? WalkingGuideView { view.start=options.start;view.end=options.end;view.needsDisplay=true }
            else { guide?.contentView=WalkingGuideView(frame:NSRect(origin:.zero,size:frame.size),start:options.start,end:options.end) }
            if guide?.isVisible != true { guide?.orderFrontRegardless() }
        } else { guide?.orderOut(nil) }
    }
    func close() { corners.forEach{$0.close()};corners=[];guide?.close();guide=nil;previousKey="" }
    private func makePanel(_ frame:CGRect) -> NSPanel {
        let panel=NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed=false;panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false
        panel.ignoresMouseEvents=true;panel.hidesOnDeactivate=false;panel.level = .screenSaver
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        return panel
    }
}
private final class CornerMaskView:NSView {
    let right:Bool,top:Bool
    init(frame:NSRect,right:Bool,top:Bool) { self.right=right;self.top=top;super.init(frame:frame) }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        let r=bounds.width
        c.saveGState()
        if right { c.translateBy(x:r,y:0);c.scaleBy(x:-1,y:1) }
        if !top { c.translateBy(x:0,y:r);c.scaleBy(x:1,y:-1) }
        // Top-left black region outside a quarter circle. Other corners mirror it.
        c.move(to:.zero);c.addLine(to:CGPoint(x:0,y:r));c.addLine(to:CGPoint(x:r,y:r))
        c.addCurve(to:.zero,control1:CGPoint(x:r*(1-0.55228475),y:r),control2:CGPoint(x:0,y:r*0.55228475))
        c.closePath();c.setFillColor(NSColor.black.cgColor);c.fillPath();c.restoreGState()
    }
}
private final class WalkingGuideView:NSView {
    var start:Double,end:Double
    init(frame:NSRect,start:Double,end:Double) { self.start=start;self.end=end;super.init(frame:frame) }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        let left=bounds.width*start,right=bounds.width*end
        NSColor.systemOrange.setStroke();let p=NSBezierPath();p.lineWidth=2;p.move(to:CGPoint(x:left,y:5));p.line(to:CGPoint(x:right,y:5));p.stroke()
        for x in [left,right] { NSColor.white.setFill();let dot=NSBezierPath(ovalIn:CGRect(x:x-5,y:0,width:10,height:10));dot.fill();NSColor.systemOrange.setStroke();dot.stroke() }
    }
}
