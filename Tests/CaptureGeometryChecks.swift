import AppKit

@main struct CaptureGeometryChecks {
    static func main() throws {
        precondition(CaptureEngine.excludesMenuBar(video:true,frontmostPID:23,ownPID:42))
        precondition(CaptureEngine.excludesMenuBar(video:false,frontmostPID:42,ownPID:42))
        precondition(!CaptureEngine.excludesMenuBar(video:false,frontmostPID:23,ownPID:42))
        let screen=CGRect(x:-1512,y:400,width:1512,height:982)
        let full=try CaptureGeometry(screenFrame:screen,selection:nil,scale:2)
        precondition(full.sourceRect == CGRect(x:0,y:0,width:1512,height:982) && full.pixelWidth == 3024)
        let fallback=try CaptureGeometry(screenFrame:screen,selection:nil,scale:2,excludedTopInset:38)
        precondition(fallback.sourceRect == CGRect(x:0,y:38,width:1512,height:944) && fallback.pixelHeight == 1888)
        let top=try CaptureGeometry(screenFrame:screen,selection:CGRect(x:-1400,y:1300,width:500,height:82),scale:2,excludedTopInset:38)
        precondition(top.sourceRect == CGRect(x:112,y:38,width:500,height:44))
        let lowerScreen=CGRect(x:200,y:-1000,width:1000,height:800)
        let lower=try CaptureGeometry(screenFrame:lowerScreen,selection:CGRect(x:220,y:-900,width:200,height:100),scale:1,excludedTopInset:40)
        precondition(lower.sourceRect == CGRect(x:20,y:600,width:200,height:100))
        do {
            _=try CaptureGeometry(screenFrame:screen,selection:CGRect(x:-1400,y:1360,width:20,height:20),scale:2,excludedTopInset:38)
            fatalError("Selection entirely inside excluded menu strip accepted")
        } catch {}
        print("PASS: Screenshot and video crop geometry handles negative origins, Retina, notches, top clipping and multiple displays without capture permission.")
    }
}
