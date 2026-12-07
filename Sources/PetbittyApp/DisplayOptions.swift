import Foundation
import CoreGraphics

struct DisplayOptions: Codable, Equatable {
    var cornersEnabled = false
    var radius = 32.0
    var linkedCorners = true
    var topLeft = 32.0
    var topRight = 32.0
    var bottomLeft = 32.0
    var bottomRight = 32.0
    var allDisplays = true
    var customRange = false
    var start = 0.2
    var end = 0.8
    var showGuides = true
    mutating func normalize() {
        func bound(_ x:Double,_ low:Double,_ high:Double,_ fallback:Double) -> Double { x.isFinite ? min(high,max(low,x)) : fallback }
        radius=bound(radius,0,200,32)
        topLeft=bound(topLeft,0,200,32); topRight=bound(topRight,0,200,32)
        bottomLeft=bound(bottomLeft,0,200,32); bottomRight=bound(bottomRight,0,200,32)
        let a=bound(start,0,1,0.2),b=bound(end,0,1,0.8)
        start=min(a,b);end=max(a,b)
    }
    var radii:[Double] { linkedCorners ? Array(repeating:radius,count:4) : [topLeft,topRight,bottomLeft,bottomRight] }
}

enum WalkAreaGeometry {
    /// Endpoint markers bound the idle silhouette, not its transparent canvas.
    static func canvasRange(screen:CGRect,size:CGFloat,footprint:CGRect,options:DisplayOptions) -> ClosedRange<CGFloat> {
        var options=options;options.normalize()
        let start=screen.minX+screen.width*(options.customRange ? options.start : 0)
        let end=screen.minX+screen.width*(options.customRange ? options.end : 1)
        let low=start-footprint.minX*size, high=end-footprint.maxX*size
        if high >= low { return low...high }
        // A range smaller than the body becomes stationary at its centre.
        let center=(start+end)/2-footprint.midX*size
        let screenLow=screen.minX-footprint.minX*size,screenHigh=screen.maxX-footprint.maxX*size
        let x=min(max(screenLow,screenHigh),max(screenLow,center))
        return x...x
    }
}
