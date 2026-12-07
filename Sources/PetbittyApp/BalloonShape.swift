import SwiftUI

/// One continuous material surface, border and shadow for both body and tail.
struct UnifiedBalloonShape: Shape {
    var tailHeight: CGFloat
    var tailOffset: CGFloat
    var belowCharacter: Bool
    func path(in rect: CGRect) -> Path {
        let tail = min(max(0, tailHeight), max(0, rect.height - 20))
        let body = CGRect(x: rect.minX, y: rect.minY + (belowCharacter ? tail : 0), width: rect.width, height: rect.height - tail)
        let r = min(20, body.width / 3, body.height / 3)
        let center = min(body.maxX - r - 10, max(body.minX + r + 10, body.midX + tailOffset))
        let half: CGFloat = min(9, body.width / 8)
        var p = Path()
        p.move(to: CGPoint(x: body.minX + r, y: body.minY))
        if belowCharacter {
            p.addLine(to: CGPoint(x: center - half, y: body.minY)); p.addLine(to: CGPoint(x: center, y: rect.minY)); p.addLine(to: CGPoint(x: center + half, y: body.minY))
        }
        p.addLine(to: CGPoint(x: body.maxX - r, y: body.minY))
        p.addQuadCurve(to: CGPoint(x: body.maxX, y: body.minY + r), control: CGPoint(x: body.maxX, y: body.minY))
        p.addLine(to: CGPoint(x: body.maxX, y: body.maxY - r))
        p.addQuadCurve(to: CGPoint(x: body.maxX - r, y: body.maxY), control: CGPoint(x: body.maxX, y: body.maxY))
        if !belowCharacter {
            p.addLine(to: CGPoint(x: center + half, y: body.maxY)); p.addLine(to: CGPoint(x: center, y: rect.maxY)); p.addLine(to: CGPoint(x: center - half, y: body.maxY))
        }
        p.addLine(to: CGPoint(x: body.minX + r, y: body.maxY))
        p.addQuadCurve(to: CGPoint(x: body.minX, y: body.maxY - r), control: CGPoint(x: body.minX, y: body.maxY))
        p.addLine(to: CGPoint(x: body.minX, y: body.minY + r))
        p.addQuadCurve(to: CGPoint(x: body.minX + r, y: body.minY), control: CGPoint(x: body.minX, y: body.minY))
        p.closeSubpath(); return p
    }
}
