import AppKit
import SwiftUI

/// A continuous cookie/cloud silhouette, including the pointer. The scallops
/// belong to the outline itself so the cream and peach layers stay aligned.
struct DashboardCookieShape: Shape {
    var tailOffset: CGFloat = 0
    var below = false
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let b = rect.insetBy(dx:inset+8,dy:inset+8)
        let top = b.minY + (below ? 20 : 0), bottom = b.maxY - (below ? 0 : 20)
        let left = b.minX, right = b.maxX, radius:CGFloat = 32, wave:CGFloat = 10
        let center = min(right-radius-24,max(left+radius+24,b.midX+tailOffset))
        var p = Path()
        p.move(to:CGPoint(x:left+radius,y:top))
        func topSegment(_ start:CGFloat,_ end:CGFloat) {
            let count = max(1,Int((end-start)/58)); let step = (end-start)/CGFloat(count)
            for i in 0..<count {
                let x = start+CGFloat(i)*step
                p.addQuadCurve(to:CGPoint(x:x+step,y:top),control:CGPoint(x:x+step/2,y:top-wave*2))
            }
        }
        if below {
            topSegment(left+radius,center-18)
            p.addQuadCurve(to:CGPoint(x:center,y:top-20),control:CGPoint(x:center-7,y:top-2))
            p.addQuadCurve(to:CGPoint(x:center+18,y:top),control:CGPoint(x:center+11,y:top-9))
            topSegment(center+18,right-radius)
        } else { topSegment(left+radius,right-radius) }
        p.addCurve(to:CGPoint(x:right,y:top+radius),control1:CGPoint(x:right+4,y:top-7),control2:CGPoint(x:right+12,y:top+13))
        let count = max(1,Int((bottom-top-radius*2)/66)), step = (bottom-top-radius*2)/CGFloat(count)
        for i in 0..<count {
            let y=top+radius+CGFloat(i)*step
            p.addQuadCurve(to:CGPoint(x:right,y:y+step),control:CGPoint(x:right+wave*2,y:y+step/2))
        }
        p.addCurve(to:CGPoint(x:right-radius,y:bottom),control1:CGPoint(x:right+10,y:bottom-10),control2:CGPoint(x:right-5,y:bottom+8))
        func bottomSegment(_ start:CGFloat,_ end:CGFloat) {
            let count=max(1,Int((start-end)/50)), step=(start-end)/CGFloat(count)
            for i in 0..<count {
                let x=start-CGFloat(i)*step
                p.addQuadCurve(to:CGPoint(x:x-step,y:bottom),control:CGPoint(x:x-step/2,y:bottom+wave*2))
            }
        }
        if !below {
            bottomSegment(right-radius,center+20)
            p.addQuadCurve(to:CGPoint(x:center-8,y:bottom+20),control:CGPoint(x:center+10,y:bottom+16))
            p.addQuadCurve(to:CGPoint(x:center-15,y:bottom),control:CGPoint(x:center-3,y:bottom+11))
            bottomSegment(center-15,left+radius)
        } else { bottomSegment(right-radius,left+radius) }
        p.addCurve(to:CGPoint(x:left,y:bottom-radius),control1:CGPoint(x:left+5,y:bottom+8),control2:CGPoint(x:left-10,y:bottom-10))
        for i in 0..<count {
            let y=bottom-radius-CGFloat(i)*step
            p.addQuadCurve(to:CGPoint(x:left,y:y-step),control:CGPoint(x:left-wave*2,y:y-step/2))
        }
        p.addCurve(to:CGPoint(x:left+radius,y:top),control1:CGPoint(x:left-12,y:top+13),control2:CGPoint(x:left-4,y:top-7))
        p.closeSubpath(); return p
    }
}

/// Native target/action avoids SwiftUI's label-only plain-button hit regions.
/// Each pill owns its full bounds and accepts clicks in an inactive panel.
struct DashboardPalette {
    let accent: NSColor

    init(rgb: UInt32) {
        accent = NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                         green: CGFloat((rgb >> 8) & 255) / 255,
                         blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    func wash(_ fraction: CGFloat) -> NSColor {
        NSColor.white.blended(withFraction: fraction, of: accent) ?? accent
    }

    var activeInk: NSColor {
        let fill = wash(0.86).usingColorSpace(.sRGB) ?? accent
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(fill.redComponent) + 0.7152 * linear(fill.greenComponent) + 0.0722 * linear(fill.blueComponent)
        return luminance > 0.179 ? .black : .white
    }

    static func rgb(from color: NSColor) -> UInt32 {
        guard let rgb = color.usingColorSpace(.sRGB) else { return 0xF48135 }
        func byte(_ component: CGFloat) -> UInt32 { UInt32((min(1, max(0, component)) * 255).rounded()) }
        return byte(rgb.redComponent) << 16 | byte(rgb.greenComponent) << 8 | byte(rgb.blueComponent)
    }
}

struct DashboardPill: NSViewRepresentable {
    var title: String
    var symbol: String
    var selected: Bool
    var identifier: String
    var palette = DashboardPalette(rgb: 0xF48135)
    var action: () -> Void
    func makeNSView(context:Context) -> DashboardPillButton {
        let button=DashboardPillButton(title:title,target:nil,action:nil)
        button.target=button;button.action=#selector(DashboardPillButton.invoke)
        button.isBordered=false;button.setButtonType(.momentaryPushIn)
        button.setContentHuggingPriority(.defaultLow,for:.horizontal)
        return button
    }
    func updateNSView(_ button:DashboardPillButton,context:Context) {
        button.title=title;button.symbol=symbol;button.selected=selected;button.onPress=action;button.palette=palette
        button.identifier=NSUserInterfaceItemIdentifier(identifier)
        button.setAccessibilityLabel(title);button.setAccessibilityValue(selected ? "Selected":"")
        button.needsDisplay=true
    }
}
final class DashboardPillButton: NSButton {
    var symbol="pawprint.fill"
    var selected=false
    var palette = DashboardPalette(rgb: 0xF48135)
    var onPress:(() -> Void)?
    override var intrinsicContentSize:NSSize { NSSize(width:110,height:38) }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    @objc func invoke() { onPress?() }
    override func draw(_ dirtyRect:NSRect) {
        let r=bounds.insetBy(dx:1,dy:2)
        let path=NSBezierPath(roundedRect:r,xRadius:13,yRadius:13)
        NSGraphicsContext.saveGraphicsState()
        let shadow=NSShadow();shadow.shadowColor=NSColor(calibratedRed:0.61,green:0.30,blue:0.13,alpha:0.22);shadow.shadowOffset=NSSize(width:0,height:-2);shadow.shadowBlurRadius=3;shadow.set()
        let upper = palette.wash(selected ? 0.84 : 0.09)
        let lower = palette.wash(selected ? 0.88 : 0.22)
        NSGradient(starting:upper,ending:lower)?.draw(in:path,angle:-90)
        NSGraphicsContext.restoreGraphicsState()
        (selected ? NSColor.white.withAlphaComponent(0.55) : palette.wash(0.44)).setStroke()
        path.lineWidth=1;path.stroke()
        let ink = selected ? palette.activeInk : NSColor(calibratedRed:0.29,green:0.19,blue:0.16,alpha:1)
        let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:12,weight:.semibold),.foregroundColor:ink]
        let text=NSAttributedString(string:title,attributes:attrs), size=text.size()
        let groupWidth=size.width+21, x=(bounds.width-groupWidth)/2
        if let icon=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:13,weight:.semibold)) {
            let tinted=NSImage(size:icon.size,flipped:false) { rect in
                ink.set();rect.fill();icon.draw(in:rect,from:.zero,operation:.destinationIn,fraction:1);return true
            }
            tinted.draw(in:NSRect(x:x,y:(bounds.height-15)/2,width:15,height:15))
        }
        text.draw(at:NSPoint(x:x+21,y:(bounds.height-size.height)/2))
        if isHighlighted { NSColor.white.withAlphaComponent(0.17).setFill();path.fill() }
        if window?.firstResponder === self { NSColor.keyboardFocusIndicatorColor.setStroke();path.lineWidth=2;path.stroke() }
    }
}

/// Borderless NSPanel otherwise refuses key status. Native sliders, keyboard
/// focus and first-click controls require an eligible, nonactivating panel.
final class DashboardPanel: NSPanel {
    override var canBecomeKey:Bool { true }
    override var canBecomeMain:Bool { false }
}
