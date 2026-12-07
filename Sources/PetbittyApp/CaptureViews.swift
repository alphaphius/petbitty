import AppKit
import SwiftUI
import AVKit

/// Preview pixels are bounded independently of the original export surface.
enum CapturePreviewSurface {
    static let maximumDimension = 1600
    static func downsample(_ image:NSImage,limit:CGFloat=CGFloat(maximumDimension))->(NSImage,CGFloat)? {
        guard let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) else{return nil}
        let factor=min(1,limit/CGFloat(max(cg.width,cg.height)))
        let width=max(1,Int(CGFloat(cg.width)*factor)),height=max(1,Int(CGFloat(cg.height)*factor))
        guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        context.interpolationQuality = .high
        context.draw(cg,in:CGRect(x:0,y:0,width:width,height:height))
        guard let scaled=context.makeImage() else{return nil}
        return (NSImage(cgImage:scaled,size:NSSize(width:width,height:height)),CGFloat(cg.width))
    }
    static func scaled(_ annotations:[CaptureAnnotation],factor:CGFloat)->[CaptureAnnotation] {
        annotations.map {annotation in var value=annotation;value.strokeWidth *= factor;value.fontSize *= factor;return value}
    }
}

@MainActor final class CapturePreviewCache:ObservableObject {
    @Published private(set) var image:NSImage?
    private(set) var base:NSImage?
    private var itemID:UUID?
    private var revision = -1
    private(set) var sourcePixelWidth:CGFloat=1
    func update(_ item:CaptureItem) {
        if itemID == item.id,revision == item.editRevision,image != nil{return}
        guard let source=item.image,let cg=source.cgImage(forProposedRect:nil,context:nil,hints:nil),let geometry=CaptureCanvasGeometry(imageSize:CGSize(width:cg.width,height:cg.height),canvas:item.canvas) else{return}
        let factor=min(1,CGFloat(CapturePreviewSurface.maximumDimension)/max(geometry.size.width,geometry.size.height))
        let limit=max(1,CGFloat(max(cg.width,cg.height))*factor)
        if itemID != item.id || base == nil || abs((base?.size.width ?? 0)-CGFloat(cg.width)*factor)>1 {
            guard let result=CapturePreviewSurface.downsample(source,limit:limit) else{return}
            base=result.0;sourcePixelWidth=result.1;itemID=item.id
        }
        guard let base else{return}
        revision=item.editRevision
        let pixelFactor=base.size.width/sourcePixelWidth
        var canvas=item.canvas
        canvas.paddingTop *= pixelFactor;canvas.paddingRight *= pixelFactor;canvas.paddingBottom *= pixelFactor;canvas.paddingLeft *= pixelFactor
        image=CaptureRenderer.render(image:base,annotations:CapturePreviewSurface.scaled(item.annotations,factor:pixelFactor),geometryScale:pixelFactor,canvas:canvas)
    }
}

struct CaptureShell<Content:View>:View {
    let title:String
    var close:(()->Void)?
    @ViewBuilder var content:()->Content
    var body:some View {
        VStack(spacing:12) {
            HStack {
                Image(systemName:"pawprint.fill").foregroundStyle(.orange)
                Text(title).font(.system(size:22,weight:.bold,design:.rounded))
                CaptureHeaderGrip().frame(maxWidth:.infinity).frame(height:25).overlay {Image(systemName:"line.3.horizontal").font(.system(size:12,weight:.bold)).foregroundStyle(.brown.opacity(0.3)).allowsHitTesting(false)}.help("Drag to move window")
                if let close {Button(action:close) {Image(systemName:"xmark").frame(width:28,height:28)}.buttonStyle(.plain).help("Close")}
            }
            content().frame(maxWidth:.infinity,maxHeight:.infinity)
        }.padding(.horizontal,35).padding(.top,28).padding(.bottom,45)
            .foregroundStyle(Color(red:0.29,green:0.19,blue:0.16))
            .background {
                ZStack {
                    DashboardCookieShape().fill(Color(red:1,green:0.72,blue:0.52)).offset(y:5).shadow(color:.brown.opacity(0.2),radius:8,y:4)
                    DashboardCookieShape().fill(LinearGradient(colors:[Color(red:1,green:0.98,blue:0.92),Color(red:1,green:0.94,blue:0.84)],startPoint:.top,endPoint:.bottom))
                    DashboardCookieShape().stroke(Color.orange.opacity(0.25))
                    DashboardCookieShape(inset:3).stroke(.white.opacity(0.8),lineWidth:1.5)
                }.allowsHitTesting(false)
            }.padding(10).tint(.orange)
    }
}

struct CapturePaletteView:View {
    @ObservedObject var store:CaptureStore
    let begin:(Bool,Bool)->Void
    let close:()->Void
    @State private var video=false
    @State private var full=false
    var body:some View {
        CaptureShell(title:"Capture a moment",close:close) {
            VStack(spacing:16) {
                HStack {
                    DashboardPill(title:"Screenshot",symbol:"camera.fill",selected:!video,identifier:"capture-screenshot") {video=false}
                    DashboardPill(title:"Video",symbol:"video.fill",selected:video,identifier:"capture-video") {video=true}
                }.frame(height:40)
                Picker("Capture",selection:$full) {Text("Selected Area").tag(false);Text("Full Screen").tag(true)}.pickerStyle(.segmented)
                if video {Text("Silent video · No microphone or system audio").font(.caption)}
                if let error=store.error {Text(error).font(.caption).foregroundStyle(.red).lineLimit(3)}
                Button(full ? (video ? "Choose display & record" : "Choose display & capture") : (video ? "Choose area & record" : "Choose area & capture"),systemImage:video ? "record.circle" : "viewfinder") {begin(video,full)}.buttonStyle(.borderedProminent)
                Text(video ? "Escape cancels · Videos use temporary files until Save" : "Escape cancels · Screenshots stay in memory until Save").font(.system(size:10))
            }
        }
    }
}

struct CaptureReviewView:View {
    @ObservedObject var store:CaptureStore
    let itemID:UUID
    var close:()->Void = {}
    @State private var tool:CaptureAnnotation.Kind = .text
    @State private var selecting=true
    @State private var selectedID:UUID?
    @State private var future:[CaptureEditorSnapshot]=[]
    @State private var color:Color = .orange
    @State private var stroke:Double = 5
    @State private var fontSize:Double = 28
    @State private var text="A little note"
    @State private var ocr:String?
    @State private var recognizing=false
    @State private var editing=true
    @State private var history:[CaptureEditorSnapshot]=[]
    @StateObject private var preview=CapturePreviewCache()
    private var item:CaptureItem? {store.items.first(where:{$0.id == itemID}) ?? (store.current?.id == itemID ? store.current : nil)}
    var body:some View {
        CaptureShell(title:item?.videoURL == nil ? "Your screenshot" : "Your silent video",close:closeReview) {
            if let item {
                VStack(spacing:10) {
                    if let url=item.videoURL {CaptureVideoPreview(url:url).frame(maxWidth:.infinity,maxHeight:.infinity)}
                    else if item.image != nil {
                        if editing {editorTools}
                        HStack(alignment:.top,spacing:12) {
                            Group {
                                if let base=preview.base {
                                    CaptureAnnotationCanvas(image:base,sourcePixelWidth:preview.sourcePixelWidth,enabled:editing,selecting:selecting,annotations:item.annotations,canvas:item.canvas,selectedID:selectedID,tool:tool,text:text,color:NSColor(color),stroke:stroke,fontSize:fontSize,select:{selectedID=$0},change:{commit($0,canvas:item.canvas)},add:{annotation in
                                        commit(item.annotations+[annotation],canvas:item.canvas);selectedID=annotation.id;selecting=true
                                    })
                                } else {ProgressView("Preparing preview…")}
                            }.frame(maxWidth:.infinity,maxHeight:.infinity).clipShape(RoundedRectangle(cornerRadius:12))
                            if editing {inspector(item).frame(width:190)}
                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                            .onAppear {preview.update(item)}
                            .onChange(of:item.editRevision) {_,_ in preview.update(item)}
                    }
                    if let ocr {
                        Text("Recognized text").font(.caption.bold())
                        ScrollView {Text(ocr.isEmpty ? "No text found." : ocr).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.frame(height:90)
                        Button("Copy text") {NSPasteboard.general.clearContents();NSPasteboard.general.setString(ocr,forType:.string)}
                    }
                    if let error=store.error {Text(error).foregroundStyle(.red).font(.caption).lineLimit(2)}
                    HStack {
                        if item.videoURL == nil {Button(editing ? "Done editing" : "Edit",systemImage:"pencil") {editing.toggle()}.tint(editing ? .orange : .secondary)}
                        Button("Copy",systemImage:"doc.on.doc") {store.copy(item)}.help("Copy without saving a file")
                        Button("Save…",systemImage:"square.and.arrow.down") {store.save(item)}
                        Button("Discard",systemImage:"trash",role:.destructive) {store.remove(item);close()}
                        if item.videoURL == nil {Button(recognizing ? "Reading…" : "OCR",systemImage:"text.viewfinder") {
                            recognizing=true
                            Task {ocr=await store.recognizeText(item);recognizing=false}
                        }.disabled(recognizing).help("Recognize text locally")}
                        Spacer()
                        Button(item.isPinned ? "Pinned" : "Pin to Dashboard",systemImage:"pin.fill") {store.pin(item)}.disabled(item.isPinned)
                    }.buttonStyle(.bordered)
                    Text(store.status).font(.system(size:10)).lineLimit(2)
                }
            } else {ContentUnavailableView("Capture removed",systemImage:"photo")}
        }
    }
    private var editorTools:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:5) {
                CaptureToolPill(title:"Select",symbol:"cursorarrow",selected:selecting,identifier:"capture-tool-select") {selecting=true}.frame(width:86,height:32)
                toolButton("Text",.text,"textformat")
                toolButton("Pen",.pen,"pencil.tip")
                toolButton("Rectangle",.rectangle,"rectangle")
                toolButton("Arrow",.arrow,"arrow.up.right")
                toolButton("Callout",.callout,"text.bubble")
                Button("Undo",systemImage:"arrow.uturn.backward") {undo()}.disabled(history.isEmpty)
                Button("Redo",systemImage:"arrow.uturn.forward") {redo()}.disabled(future.isEmpty)
                Text("Fit").font(.caption).foregroundStyle(.secondary).padding(5)
            }.buttonStyle(.bordered)
        }.frame(height:36)
    }
    private func inspector(_ item:CaptureItem)->some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Label("Make it yours",systemImage:"pawprint.fill").font(.system(.headline,design:.rounded))
                if let selected=item.annotations.first(where:{$0.id == selectedID}) {
                    Text("Selected \(selected.kind.rawValue)").font(.caption).foregroundStyle(.secondary)
                    if selected.kind == .text || selected.kind == .callout {
                        TextField("Your words",text:Binding(get:{selected.text},set:{value in editSelected { $0.text=String(value.prefix(4000)) }}),axis:.vertical).textFieldStyle(.roundedBorder)
                        Text("Font size").font(.caption)
                        Slider(value:Binding(get:{Double(selected.fontSize)},set:{value in editSelected {$0.fontSize=value}}),in:8...150)
                    }
                    ColorPicker("Stroke",selection:Binding(get:{Color(nsColor:selected.color)},set:{value in editSelected {$0.color=NSColor(value)}}))
                    ColorPicker("Fill",selection:Binding(get:{Color(nsColor:selected.fillColor)},set:{value in editSelected {$0.fillColor=NSColor(value)}}))
                    if selected.kind == .text || selected.kind == .callout {ColorPicker("Text",selection:Binding(get:{Color(nsColor:selected.textColor)},set:{value in editSelected {$0.textColor=NSColor(value)}}))}
                    Text("Line width").font(.caption)
                    Slider(value:Binding(get:{Double(selected.strokeWidth)},set:{value in editSelected {$0.strokeWidth=value}}),in:1...30)
                    if selected.kind == .callout {
                        Picker("Tail",selection:Binding(get:{selected.tailStyle},set:{value in editSelected {$0.tailStyle=value}})) {Text("Speech").tag(CaptureAnnotation.TailStyle.speech);Text("Straight").tag(CaptureAnnotation.TailStyle.straight);Text("Elbow").tag(CaptureAnnotation.TailStyle.elbow)}
                    }
                    if selected.kind == .callout || selected.kind == .arrow {
                        Picker("End",selection:Binding(get:{selected.tipStyle},set:{value in editSelected {$0.tipStyle=value}})) {Text("None").tag(CaptureAnnotation.TipStyle.none);Text("Dot").tag(CaptureAnnotation.TipStyle.dot);Text("Arrow").tag(CaptureAnnotation.TipStyle.arrow)}
                    }
                    Button("Delete selected",role:.destructive) {commit(item.annotations.filter{$0.id != selectedID},canvas:item.canvas);selectedID=nil}
                } else {
                    TextField("Text to place",text:$text,axis:.vertical).textFieldStyle(.roundedBorder)
                    ColorPicker("Color",selection:$color)
                    Text("Line width").font(.caption);Slider(value:$stroke,in:1...30)
                    Text("Text size").font(.caption);Slider(value:$fontSize,in:8...150)
                    Text(selecting ? "Click an object to move or resize it. Click blank space to deselect." : "Drag to draw. Text places with one click.").font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                Label("Canvas",systemImage:"arrow.up.left.and.arrow.down.right").font(.headline)
                Text("Add room around your photo").font(.caption).foregroundStyle(.secondary)
                Button("Add space",systemImage:"plus.rectangle.on.rectangle") {var options=item.canvas;options.paddingTop += 80;options.paddingRight += 80;options.paddingBottom += 80;options.paddingLeft += 80;commit(item.annotations,canvas:options)}.buttonStyle(.bordered)
                ForEach(["Top","Right","Bottom","Left"],id:\.self) {edge in
                    HStack {Text(edge).font(.caption);Spacer();TextField("px",text:Binding(get:{String(Int(padding(item.canvas,edge)))},set:{value in guard let number=Double(value) else{return};var options=item.canvas;setPadding(&options,edge,number);commit(item.annotations,canvas:options)})).frame(width:65).textFieldStyle(.roundedBorder)}
                }
                Picker("Background",selection:Binding(get:{item.canvas.background},set:{value in var options=item.canvas;options.background=value;commit(item.annotations,canvas:options)})) {
                    Text("Transparent").tag(CaptureCanvasBackground.transparent);Text("White").tag(CaptureCanvasBackground.white);Text("Cream").tag(CaptureCanvasBackground.cream);Text("Black").tag(CaptureCanvasBackground.black);Text("Custom").tag(CaptureCanvasBackground.custom)
                }
                if item.canvas.background == .custom {ColorPicker("Canvas color",selection:Binding(get:{Color(nsColor:item.canvas.customColor)},set:{value in var options=item.canvas;options.customColor=NSColor(value);commit(item.annotations,canvas:options)}))}
                Text("Original photo stays intact. Pins last for this session.").font(.system(size:10)).foregroundStyle(.secondary)
            }.padding(12)
        }.background(.white.opacity(0.5),in:RoundedRectangle(cornerRadius:14))
    }
    private func padding(_ canvas:CaptureCanvasOptions,_ edge:String)->CGFloat {
        switch edge {case "Top":return canvas.paddingTop;case "Right":return canvas.paddingRight;case "Bottom":return canvas.paddingBottom;default:return canvas.paddingLeft}
    }
    private func setPadding(_ canvas:inout CaptureCanvasOptions,_ edge:String,_ value:CGFloat) {
        let value=min(3000,max(0,value));switch edge {case "Top":canvas.paddingTop=value;case "Right":canvas.paddingRight=value;case "Bottom":canvas.paddingBottom=value;default:canvas.paddingLeft=value}
    }
    private func commit(_ annotations:[CaptureAnnotation],canvas:CaptureCanvasOptions) {
        guard let item else{return};history.append(CaptureEditorSnapshot(annotations:item.annotations,canvas:item.canvas));if history.count>60 {history.removeFirst()};future=[]
        store.updateDocument(annotations:annotations,canvas:canvas,for:item)
    }
    private func editSelected(_ edit:(inout CaptureAnnotation)->Void) {
        guard let item,let index=item.annotations.firstIndex(where:{$0.id == selectedID}) else{return};var values=item.annotations;edit(&values[index]);commit(values,canvas:item.canvas)
    }
    private func undo() {
        guard let item,let previous=history.popLast() else{return};future.append(CaptureEditorSnapshot(annotations:item.annotations,canvas:item.canvas));store.updateDocument(annotations:previous.annotations,canvas:previous.canvas,for:item)
    }
    private func redo() {
        guard let item,let next=future.popLast() else{return};history.append(CaptureEditorSnapshot(annotations:item.annotations,canvas:item.canvas));store.updateDocument(annotations:next.annotations,canvas:next.canvas,for:item)
    }
    private func toolButton(_ title:String,_ kind:CaptureAnnotation.Kind,_ symbol:String)->some View {
        CaptureToolPill(title:title,symbol:symbol,selected:!selecting && tool == kind,identifier:"capture-tool-\(kind.rawValue)") {tool=kind;selecting=false;selectedID=nil}.frame(width:kind == .rectangle ? 108 : 86,height:32)
    }
    private func closeReview() {
        if let item,!item.isPinned {store.remove(item)}
        close()
    }
}

private struct CaptureVideoPreview:View {
    let url:URL
    @State private var player:AVPlayer?
    var body:some View {
        VideoPlayer(player:player).onAppear {player=AVPlayer(url:url)}.onDisappear {player?.pause();player=nil}
    }
}

struct CapturesDashboardView:View {
    @ObservedObject var store:CaptureStore
    @State private var preview:CaptureItem?
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Pinned captures").font(.headline)
            Text("Session only · Screenshots and silent videos · ⌘⇧2 to capture").font(.caption)
            let pinned=store.items.filter(\.isPinned)
            if pinned.isEmpty {ContentUnavailableView("Keep a little moment",systemImage:"camera",description:Text("Capture with ⌘⇧2, then Pin to Dashboard."))}
            ForEach(pinned) {item in
                HStack {
                    if item.image != nil {CaptureThumbnailView(item:item).frame(width:75,height:55)}
                    else {Image(systemName:"video.fill").font(.title2).frame(width:75,height:55)}
                    VStack(alignment:.leading) {Text(item.title).lineLimit(1);Text(item.createdAt,style:.time).font(.caption)}
                    Spacer()
                    Button("Preview") {preview=item}
                    Button("Copy") {store.copy(item)}
                    Button("Remove",role:.destructive) {store.remove(item)}
                }.padding(9).background(.white.opacity(0.6),in:RoundedRectangle(cornerRadius:12))
            }
        }.sheet(item:$preview) {item in
            CaptureReviewView(store:store,itemID:item.id,close:{preview=nil}).frame(width:900,height:680)
        }
    }
}

private struct CaptureThumbnailView:View {
    let item:CaptureItem
    @StateObject private var preview=CapturePreviewCache()
    var body:some View {
        Group {if let image=preview.image {Image(nsImage:image).resizable().scaledToFit()}else{ProgressView()}}
            .onAppear {preview.update(item)}
            .onChange(of:item.editRevision) {_,_ in preview.update(item)}
    }
}

private struct CaptureEditorSnapshot {var annotations:[CaptureAnnotation];var canvas:CaptureCanvasOptions}

/// Reuses the dashboard's native branded button while accepting the editor's compact proposal.
private struct CaptureToolPill:NSViewRepresentable {
    let title:String
    let symbol:String
    let selected:Bool
    let identifier:String
    let action:()->Void
    func makeNSView(context:Context)->DashboardPillButton {
        let button=DashboardPillButton(title:title,target:nil,action:nil)
        button.target=button;button.action=#selector(DashboardPillButton.invoke)
        button.isBordered=false;button.setButtonType(.momentaryPushIn)
        button.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        button.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        return button
    }
    func updateNSView(_ button:DashboardPillButton,context:Context) {
        button.title=title;button.symbol=symbol;button.selected=selected;button.onPress=action
        button.identifier=NSUserInterfaceItemIdentifier(identifier)
        button.setAccessibilityLabel(title);button.setAccessibilityValue(selected ? "Selected":"")
        button.needsDisplay=true
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:DashboardPillButton,context:Context)->CGSize? {
        CGSize(width:proposal.width ?? 86,height:proposal.height ?? 32)
    }
}
