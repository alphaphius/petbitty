import SwiftUI
import AppKit
import PetbittyCore

struct DashboardBalloonView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var shelf: FileShelf
    @MainActor init(state:AppState,tailOffset:CGFloat = 0,below:Bool = false) {
        self.state=state; self.shelf=state.shelf; self.tailOffset=tailOffset; self.below=below
    }
    var tailOffset: CGFloat = 0
    var below = false
    private let cocoa = Color(red:0.29,green:0.19,blue:0.16)
    private var palette: DashboardPalette { DashboardPalette(rgb: state.preferences.dashboardAccent) }
    private var accent: Color { Color(nsColor: palette.accent) }
    var body: some View {
        let shape = DashboardCookieShape(tailOffset:tailOffset,below:below)
        VStack(spacing:12) {
            if below { Color.clear.frame(height:16) }
            ZStack(alignment:.topTrailing) {
                VStack(spacing:1) {
                    Image(systemName:"pawprint.fill").font(.system(size:27,weight:.bold)).foregroundStyle(accent)
                        .shadow(color:.white,radius:0,x:0,y:2)
                    Text("Petbitty").font(.system(size:29,weight:.heavy,design:.rounded))
                        .shadow(color:.white,radius:0,x:0,y:1)
                    Text("Your little desktop dashboard").font(.system(size:13,weight:.medium,design:.rounded))
                }.frame(maxWidth:.infinity)
                HStack(spacing:6) {
                    Button { state.showSettings?() } label: { Image(systemName:"gearshape").frame(width:30,height:30) }
                        .buttonStyle(.plain).contentShape(Circle()).help("Open Settings")
                    Button { state.closeDashboard() } label: {
                        Image(systemName:"xmark").font(.system(size:14,weight:.bold)).frame(width:32,height:32)
                            .background(.white.opacity(0.65),in:Circle())
                            .overlay(Circle().stroke(accent.opacity(0.2)).allowsHitTesting(false))
                    }.buttonStyle(.plain).help("Close dashboard and let your companion move again")
                }
            }.overlay(alignment:.bottomLeading) {
                Image(systemName:"pawprint.fill").font(.system(size:27)).rotationEffect(.degrees(-20))
                    .foregroundStyle(accent.opacity(0.22)).padding(.leading,5).allowsHitTesting(false)
            }
            VStack(spacing:5) {
            HStack(spacing:5) {
                tab("Measurements",icon:"chart.bar.fill",index:0)
                tab("Files \(state.shelf.entries.count)",icon:"doc.fill",index:1)
                tab("Media",icon:"music.note",index:2)
                tab("App Volume",icon:"speaker.wave.2.fill",index:3)
            }.frame(height:40)
            HStack(spacing:5) {
                tab("Image & Link Tools",icon:"wand.and.stars",index:4)
                tab("Favorite Folders",icon:"folder.fill",index:5)
                tab("Captures",icon:"camera.fill",index:6)
            }.frame(height:36)
            }
            ScrollView {
                Group {
                    switch state.dashboardTab {
                    case 1: FileShelfView(shelf:state.shelf)
                    case 2: DashboardMediaView(store:state.tools)
                    case 3: DashboardVolumeView(mixer:state.audioMixer)
                    case 4: FileToolsView(store:state.fileTools)
                    case 5: FavoriteFoldersView(store:state.fileTools,favorites:state.fileTools.favorites)
                    case 6: CapturesDashboardView(store:state.captures)
                    default: measurements
                    }
                }.frame(maxWidth:.infinity,alignment:.topLeading).padding(.bottom,6)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
            HStack(spacing:6) {
                Image(systemName:"pawprint.fill").foregroundStyle(accent.opacity(0.45))
                Text(state.dashboardTab == 0 ? "Live readings · Updated every 5 seconds" : "Stays open until you close it · Companion stays still").font(.system(size:10,weight:.medium,design:.rounded))
                Image(systemName:"pawprint.fill").foregroundStyle(accent.opacity(0.45))
            }.frame(maxWidth:.infinity)
            if !below { Color.clear.frame(height:16) }
        }.padding(.horizontal,28).padding(.vertical,22).foregroundStyle(cocoa)
            .background {
                ZStack {
                    shape.fill(Color(nsColor: palette.wash(0.58))).offset(y:5)
                        .shadow(color:Color(red:0.36,green:0.16,blue:0.12).opacity(0.28),radius:10,x:0,y:7)
                    shape.fill(LinearGradient(colors:[Color(nsColor: palette.wash(0.055)), Color(nsColor: palette.wash(0.15))],startPoint:.top,endPoint:.bottom))
                    shape.stroke(Color(nsColor: palette.wash(0.56)),lineWidth:1)
                    DashboardCookieShape(tailOffset:tailOffset,below:below,inset:3).stroke(.white.opacity(0.8),lineWidth:1.5)
                }.allowsHitTesting(false)
            }
            .padding(10).tint(accent)
    }
    private func tab(_ title:String,icon:String,index:Int) -> some View {
        DashboardPill(title:title,symbol:icon,selected:state.dashboardTab == index,identifier:"dashboard-tab-\(index)",palette:palette) {
            state.dashboardTab = index
        }.frame(maxWidth:.infinity)
    }
    private var measurements: some View {
        VStack(alignment:.leading,spacing:10) {
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                ForEach(Array(tiles.enumerated()),id:\.offset) { index,tile in
                    let color=colors[index % colors.count]
                    HStack(spacing:10) {
                        ZStack {
                            Circle().stroke(color.opacity(0.17),lineWidth:6)
                            if let progress=metricProgress(index) {
                                Circle().trim(from:0,to:progress).stroke(color,style:StrokeStyle(lineWidth:6,lineCap:.round)).rotationEffect(.degrees(-90))
                            }
                            Image(systemName:tile.2).font(.system(size:15, weight:.semibold)).foregroundStyle(color)
                        }.frame(width:38,height:38).padding(3)
                        VStack(alignment:.leading,spacing:4) {
                            Text(tile.0).font(.system(size:11,weight:.medium,design:.rounded))
                            Text(tile.1).font(.system(size:15,weight:.bold,design:.rounded)).monospacedDigit()
                                .fixedSize(horizontal:false,vertical:true)
                            if let samples = metricHistory(tile.0), samples.compactMap({ $0 }).count >= 2 {
                                MeasurementTrend(samples: samples, color: color).frame(height: 14)
                            }
                            if tile.0 == "Battery", let estimate = state.snapshot.batteryEstimate {
                                Text(estimate).font(.caption2)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.padding(11).frame(maxWidth:.infinity,minHeight:72,alignment:.leading)
                        .background(LinearGradient(colors:[.white.opacity(0.9),Color(red:1,green:0.96,blue:0.90)],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:16))
                        .overlay(RoundedRectangle(cornerRadius:16).stroke(accent.opacity(0.18)).allowsHitTesting(false))
                        .shadow(color:accent.opacity(0.08),radius:2,x:0,y:2)
                }
            }
            if tiles.isEmpty { ContentUnavailableView("Choose your measurements",systemImage:"pawprint",description:Text("Turn on readings in Settings → System Info.")) }
            Button("Choose measurements in Settings…") { state.showSettings?() }.buttonStyle(.bordered)
        }.padding(2)
    }
    /// Only percentage readings draw a progress arc. Other badges stay neutral;
    /// decorative invented charts would imply history we have not measured.
    private func metricProgress(_ index:Int) -> CGFloat? {
        let name=tiles[index].0
        let value: Int?
        switch name {
        case "Battery": value=state.snapshot.battery
        case "CPU": value=state.snapshot.cpu
        case "Memory": value=state.snapshot.memory
        default: value=nil
        }
        return value.map { CGFloat(min(100,max(0,$0)))/100 }
    }
    private func metricHistory(_ title: String) -> [Int?]? {
        switch title {
        case "Battery": return state.measurementHistory.battery
        case "CPU": return state.measurementHistory.cpu
        case "Memory": return state.measurementHistory.memory
        default: return nil
        }
    }

    private let colors:[Color] = [.green,.blue,.purple,.orange,.pink,.teal]
    private var tiles:[(String,String,String)] {
        let s=state.snapshot, p=state.preferences
        var result:[(String,String,String)] = []
        if p.battery { result.append(("Battery",s.battery.map { "\($0)%" + (s.charging ? " · Charging" : "") } ?? "Unavailable","battery.75")) }
        if p.cpu { result.append(("CPU",s.cpu.map { "\($0)%" } ?? "Unavailable","cpu")) }
        if p.memory { result.append(("Memory",s.memory.map { percent in
            if let used=s.memoryUsedGiB, let total=s.memoryTotalGiB { return String(format:"%d%% · %.1f / %.0f GiB",percent,used,total) }
            return "\(percent)%"
        } ?? "Unavailable","memorychip")) }
        if p.disk { result.append(("Disk free",s.diskGB.map { "\($0) GB" } ?? "Unavailable","internaldrive")) }
        for metric in ExtraMetric.allCases where p.isEnabled(metric) { result.append((metric.title,s.detail(for:metric) ?? "Unavailable",metric.icon)) }
        return result
    }
}

private struct MeasurementTrend: View {
    let samples: [Int?]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let values = Array(samples.suffix(12))
            var path = Path()
            var previousWasValid = false
            for (index, value) in values.enumerated() {
                guard let value else { previousWasValid = false; continue }
                let point = CGPoint(x: CGFloat(index) * size.width / CGFloat(max(1, values.count - 1)),
                                    y: 1 + (1 - CGFloat(value) / 100) * max(0, size.height - 2))
                if previousWasValid { path.addLine(to: point) } else { path.move(to: point) }
                previousWasValid = true
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityLabel("Recent readings, sampled every five seconds")
    }
}

struct DashboardVolumeView: View {
    @ObservedObject var mixer: SystemAudioMixer
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label("A softer soundtrack",systemImage:"pawprint.fill").font(.system(size:21,weight:.bold,design:.rounded))
            if mixer.isRunning {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("App audio mixer").font(.headline)
                        if let output = mixer.outputName {
                            Label(output, systemImage: "hifispeaker").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Refresh") { mixer.refresh() }
                    Button("Stop mixer") { mixer.stop() }
                }
                if mixer.apps.isEmpty {
                    Text("Play audio in an app, then refresh to find its audio stream.").foregroundStyle(.secondary)
                }
                ForEach(mixer.apps) { app in
                    HStack(spacing:10) {
                        if let icon=app.icon { Image(nsImage:icon).resizable().frame(width:26,height:26) }
                        else { Image(systemName:"speaker.wave.2.fill").frame(width:26,height:26).foregroundStyle(.orange) }
                        VStack(alignment:.leading,spacing:4) {
                            HStack {
                                Text(app.name).font(.system(size:13,weight:.semibold,design:.rounded))
                                Spacer()
                                Text(app.canAdjust ? "\(Int((app.volume * 100).rounded()))%" : "Unavailable").font(.caption).monospacedDigit()
                            }
                            Slider(value: Binding(
                                get: { mixer.apps.first(where: { $0.id == app.id })?.volume ?? 1 },
                                set: { mixer.setVolume(id: app.id, value: $0) }
                            ), in: 0...AudioMixerDSP.maximumGain, step: 0.01)
                            .accessibilityLabel("\(app.name) volume")
                            .disabled(!app.canAdjust)
                            Picker("Output", selection: Binding(
                                get: { mixer.selectedOutputs[app.id] ?? "" },
                                set: { mixer.setOutput(id: app.id, uid: $0) }
                            )) {
                                Text("System Default").tag("")
                                let outputs = mixer.outputs
                                ForEach(outputs) { output in
                                    let duplicate = outputs.filter { $0.name == output.name }.count > 1
                                    let position = (outputs.filter { $0.name == output.name }.firstIndex { $0.id == output.id } ?? 0) + 1
                                    Text(duplicate ? "\(output.name) (\(position))" : output.name).tag(output.id)
                                }
                                if let selected = mixer.selectedOutputs[app.id], !outputs.contains(where: { $0.id == selected }) {
                                    Text("Disconnected output").tag(selected)
                                }
                            }.font(.caption)
                            if !app.canAdjust { Text("Audio stream unavailable").font(.caption2).foregroundStyle(.secondary) }
                        }
                        Button { mixer.toggleMute(id: app.id) } label: {
                            Image(systemName: app.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 25, height: 25)
                        }.disabled(!app.canAdjust).help(app.muted ? "Unmute" : "Mute")
                        Button { mixer.setVolume(id: app.id, value: 1) } label: {
                            Image(systemName: "arrow.counterclockwise").frame(width: 24, height: 25)
                        }.disabled(!mixer.canReset(id: app.id)).help("Restore original volume")
                    }.padding(12).background(.white.opacity(0.75),in:RoundedRectangle(cornerRadius:15))
                }
                Text("100% preserves the original level. Boost reaches 200%; loud peaks may distort. Stop mixer restores native playback.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Adjust sound from apps, including browser audio, independently.").font(.system(size:14,design:.rounded))
                Text("Start enables local audio processing and may request macOS system audio permission. Audio is played back on this Mac; it is never saved or uploaded.").font(.caption).foregroundStyle(.secondary)
                Button("Start app audio mixer") { mixer.start() }.buttonStyle(.borderedProminent)
            }
            Text(mixer.status).font(.caption).foregroundStyle(.secondary)
            if let error=mixer.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
        }.padding(6)
    }
}
