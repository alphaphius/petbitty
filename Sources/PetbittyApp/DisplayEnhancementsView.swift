import SwiftUI
import AppKit

struct DisplayEnhancementsView: View {
    @ObservedObject var state:AppState
    private var options:DisplayOptions { state.preferences.displayOptions ?? DisplayOptions() }
    private func binding<T>(_ key:WritableKeyPath<DisplayOptions,T>) -> Binding<T> {
        Binding(get:{options[keyPath:key]},set:{ value in
            var next=options;next[keyPath:key]=value;next.normalize();state.preferences.displayOptions=next
        })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            GroupBox("Soft Corners") {
                VStack(alignment:.leading,spacing:12) {
                    Toggle("Enable Soft Corners",isOn:binding(\.cornersEnabled))
                    Toggle("Link all corners",isOn:binding(\.linkedCorners))
                    if options.linkedCorners { radius("Corner radius",key:\.radius) }
                    else {
                        radius("Top left",key:\.topLeft);radius("Top right",key:\.topRight)
                        radius("Bottom left",key:\.bottomLeft);radius("Bottom right",key:\.bottomRight)
                    }
                    Toggle("Apply to all displays",isOn:binding(\.allDisplays))
                    Text("Black corner masks let clicks pass through. Radius is measured in points.").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
            }
            GroupBox("Walking Area") {
                VStack(alignment:.leading,spacing:12) {
                    Picker("Travel",selection:binding(\.customRange)) {
                        Text("Full Width").tag(false);Text("Custom Range").tag(true)
                    }.pickerStyle(.segmented)
                    if options.customRange {
                        WalkingRangePreview(start:binding(\.start),end:binding(\.end),image:state.sprites.frame(state.preferences.character))
                            .frame(height:82)
                        HStack {
                            Text("Start \(Int(options.start*100))%")
                            Slider(value:binding(\.start),in:0...max(0,options.end)).accessibilityIdentifier("walk-range-start")
                            Text("End \(Int(options.end*100))%")
                            Slider(value:binding(\.end),in:min(1,options.start)...1).accessibilityIdentifier("walk-range-end")
                        }
                        Toggle("Show screen guides while adjusting",isOn:binding(\.showGuides))
                        Text("Drag the orange markers. Your companion stays between them; a range smaller than its body keeps it still.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(8)
            }
            GroupBox("Capture") {
                HStack(spacing:12) {
                    Image(systemName:"pawprint.fill").foregroundStyle(.orange)
                    VStack(alignment:.leading) {
                        Text("Command + Shift + 2").fontWeight(.semibold)
                        Text("Screenshots, silent video, annotation, local OCR and session pins.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Capture") { state.showCapture?() }
                }.padding(8)
            }
        }.onAppear { state.walkGuidesVisible=true }.onDisappear { state.walkGuidesVisible=false }
    }
    private func radius(_ title:String,key:WritableKeyPath<DisplayOptions,Double>) -> some View {
        HStack {
            Text(title).frame(width:110,alignment:.leading)
            Slider(value:binding(key),in:0...200,step:1)
            Text("\(Int(options[keyPath:key])) pt").monospacedDigit().frame(width:52,alignment:.trailing)
        }
    }
}
private struct WalkingRangePreview:View {
    @Binding var start:Double
    @Binding var end:Double
    var image:NSImage?
    var body:some View {
        GeometryReader { geo in
            let width=max(1,geo.size.width-28)
            ZStack(alignment:.topLeading) {
                RoundedRectangle(cornerRadius:12).fill(Color.orange.opacity(0.07))
                Capsule().fill(Color.gray.opacity(0.25)).frame(width:width,height:4).offset(x:14,y:62)
                Capsule().fill(Color.orange).frame(width:max(1,width*(end-start)),height:4).offset(x:14+width*start,y:62)
                if let image { Image(nsImage:image).resizable().scaledToFit().frame(width:56,height:56).offset(x:14+width*(start+end)/2-28,y:8) }
                handle.offset(x:14+width*start-8,y:56).gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("range")).onChanged { start=min(end,max(0,($0.location.x-14)/width)) })
                handle.offset(x:14+width*end-8,y:56).gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("range")).onChanged { end=max(start,min(1,($0.location.x-14)/width)) })
            }.coordinateSpace(name:"range")
        }
    }
    private var handle:some View { Circle().fill(.white).overlay(Circle().stroke(.orange,lineWidth:2)).frame(width:16,height:16) }
}
