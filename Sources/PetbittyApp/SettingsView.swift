// Petbitty's approved macOS mockup: native sidebar, orange selection,
// character artwork, live preview and plain English settings. Operate mode.
import SwiftUI
import AppKit
import PetbittyCore

private enum Page: String, CaseIterable, Identifiable {
    case characters = "Characters", display = "Display", movement = "Movement"
    case balloons = "Balloons", system = "System Info", schedule = "Schedule"
    case daily = "Daily Tools", files = "File Shelf", weather = "City & Weather", automation = "Modes & Rules", connections = "Connections"
    case updates = "Updates & About"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .characters: return "pawprint"
        case .display: return "display"
        case .movement: return "figure.walk"
        case .balloons: return "bubble.left.and.bubble.right"
        case .system: return "cpu"
        case .schedule: return "clock"
        case .updates: return "arrow.down.circle"
        case .daily: return "timer"
        case .files: return "tray.2"
        case .weather: return "cloud.sun"
        case .automation: return "slider.horizontal.3"
        case .connections: return "link"
        }
    }
    var subtitle: String {
        switch self {
        case .characters: return "A little company, just the way you like it."
        case .display: return "Find the right size and presence for your workspace."
        case .movement: return "A familiar path along the bottom of your screen."
        case .balloons: return "Little thoughts, photos and messages from your companion."
        case .system: return "Choose what your companion tells you about your Mac."
        case .schedule: return "Give your companion a break, or some quiet time."
        case .updates: return "Free, local and made for your desktop."
        case .daily: return "Small steps, gentle breaks and a little focus."
        case .files: return "A temporary home for references, with originals left in place."
        case .weather: return "Your city and an occasional forecast, on your terms."
        case .automation: return "Make your companion fit the moment."
        case .connections: return "Connect only the things you choose to share."
        }
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State private var page: Page = .characters
    @State private var characterSearch = ""
    @State private var hideAmount = 30.0
    @State private var hideUnit = 1.0
    @State private var photoUnit = 1.0
    @State private var systemIntervalUnit = 60.0

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(page == .characters ? "Choose your companion" : page.rawValue)
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                        Text(page.subtitle).foregroundStyle(.secondary).font(.system(size: 13))
                    }
                    switch page {
                    case .characters: characterPage
                    case .display: displayPage
                    case .movement: movementPage
                    case .balloons: balloonPage
                    case .system: systemPage
                    case .schedule: schedulePage
                    case .updates: updatesPage
                    case .daily: DailyToolsView(store:state.tools)
                    case .files: FileShelfView(shelf:state.shelf)
                    case .weather: WeatherSettingsView(store:state.tools)
                    case .automation: AutomationSettingsView(store:state.tools,photos:state.preferences.photos)
                    case .connections: ConnectionsSettingsView(store:state.tools)
                    }
                    Spacer(minLength: 0)
                }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .controlBackgroundColor))
            if page == .characters || page == .display || page == .movement {
                Divider()
                previewPanel.frame(width: 240)
            }
        }
        .tint(.orange)
        .frame(minWidth: 950, minHeight: 590)
        .onAppear {
            let seconds = state.preferences.systemBalloonIntervalSeconds
            systemIntervalUnit = seconds < 60 ? 1 : seconds < 3600 ? 60 : 3600
        }
        .alert("Petbitty", isPresented: Binding(get: { state.error != nil }, set: { if !$0 { state.error = nil } })) {
            Button("OK") { state.error = nil }
        } message: { Text(state.error ?? "") }
    }

    private var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.8.1" }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Image(systemName: "pawprint.fill").foregroundStyle(.orange).font(.title2)
                Text("Petbitty").font(.system(size: 20, weight: .bold, design: .rounded))
            }.padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 16)
            ScrollView { VStack(spacing:7) { ForEach(Page.allCases) { item in
                Button { page = item } label: {
                    Label(item.rawValue, systemImage: item.icon)
                        .font(.system(size: 13, weight: page == item ? .semibold : .regular))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 12)
                        .foregroundStyle(page == item ? Color.primary : Color.secondary)
                        .background(page == item ? Color.orange.opacity(0.17) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            } }
            Spacer(minLength:0)
            Text("v\(appVersion)").font(.caption).foregroundStyle(.secondary).padding(.horizontal,12).padding(.vertical,8)
        }.padding(.horizontal, 12).padding(.bottom, 8).frame(width: 180)
            .background(.bar)
    }

    private var characterPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            TextField("Search characters", text: $characterSearch).textFieldStyle(.roundedBorder)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
                ForEach(state.sprites.entries.filter {
                    characterSearch.isEmpty || $0.pack.name.localizedStandardContains(characterSearch)
                }) { entry in
                    let selected = state.preferences.character == entry.id
                    Button { state.preferences.character = entry.id } label: {
                        VStack(spacing: 6) {
                            ZStack(alignment: .topTrailing) {
                                if let image = state.sprites.frame(entry.id) {
                                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(height: 112).frame(maxWidth: .infinity)
                                }
                                if selected {
                                    Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .orange).font(.system(size: 21)).padding(4)
                                }
                            }
                            Text(entry.pack.name).font(.system(size: 14, weight: .semibold))
                            Text(selected ? "Your companion" : entry.custom ? "Imported character" : "Ready to join you")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        .padding(12).frame(maxWidth: .infinity)
                        .background(selected ? Color.orange.opacity(0.06) : Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Color.orange : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
                    }.buttonStyle(.plain).accessibilityLabel("Choose \(entry.pack.name)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .contextMenu {
                            if entry.custom { Button("Remove Character", role: .destructive) { state.removeCharacter(entry.id) } }
                        }
                }
            }
            HStack {
                Button(action: state.importCharacter) { Label("Import Character…", systemImage: "folder.badge.plus") }.buttonStyle(.borderedProminent)
                Button("Open Character Folder") { NSWorkspace.shared.open(AppFiles.characters) }.buttonStyle(.bordered)
            }
            HStack {
                Button(state.preferences.character == "going-merry" ? "Wave" : "Pet") { state.interact(.groom,text:state.preferences.character == "going-merry" ? "Ahoy!" : "A little affection goes a long way") }
                Button(state.preferences.character == "going-merry" ? "Resupply" : state.preferences.character == "sprout" ? "Water" : "Feed") { state.interact(.eat,text:state.preferences.character == "going-merry" ? "Ready for another adventure" : state.preferences.character == "sprout" ? "A little drink for your leaves" : "Snack time") }
                Button("Play") { state.interact(.play,text:"A tiny moment of fun") }
                Button("Open File Shelf") { state.showShelf?() }
            }
            Text("Import a folder with manifest.json and a sprite sheet. Your characters stay on this Mac.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Live preview").font(.headline)
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 14).fill(Color.orange.opacity(0.09))
                Rectangle().fill(Color.orange.opacity(0.35)).frame(height: 2).padding(.bottom, 14)
                if let image = state.currentImage {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                        .frame(width: min(190, state.preferences.size), height: min(190, state.preferences.size))
                        .scaleEffect(x: state.presentationScaleX * (state.presentationMirror ? -1 : 1), y: 1)
                        .opacity(state.preferences.opacity).padding(.bottom, 14)
                }
            }.frame(height: 190).accessibilityLabel("Live animated character preview")
            VStack(spacing: 18) {
                slider("Size", value: $state.preferences.size, range: 70...260, suffix: "px")
                slider("Opacity", value: $state.preferences.opacity, range: 0.15...1, percent: true)
                slider("Speed", value: $state.preferences.speed, range: 10...120, suffix: "px/s")
            }
            Divider()
            Text("Show in balloons").font(.headline)
            VStack(spacing: 12) {
                switchRow("Battery", icon: "battery.75percent", value: $state.preferences.battery)
                switchRow("CPU", icon: "cpu", value: $state.preferences.cpu)
                switchRow("Memory", icon: "memorychip", value: $state.preferences.memory)
            }
            Button("Preview Balloon", action: state.showSystemBalloon).buttonStyle(.bordered)
            Spacer(minLength: 0)
        }.padding(20).frame(maxHeight: .infinity)
    }

    private var displayPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            GroupBox("Dashboard Balloon") {
                VStack(alignment:.leading,spacing:10) {
                    Picker("Shortcut",selection:Binding(get:{ state.preferences.dashboardChord ?? .optionCommand },set:{ state.preferences.dashboardChord = $0 })) {
                        ForEach(DashboardChord.allCases,id:\.self) { chord in Text(chord.title).tag(chord) }
                    }
                    Stepper(value: Binding(get: { state.preferences.dashboardHoldDuration },
                                           set: { state.preferences.dashboardHoldSeconds = $0 }),
                            in: DashboardHold.durationRange, step: 0.25) {
                        LabeledContent("Hold duration", value: "\(state.preferences.dashboardHoldDuration.formatted()) s")
                    }
                    ColorPicker("Dashboard color", selection: Binding(
                        get: { Color(nsColor: DashboardPalette(rgb: state.preferences.dashboardAccent).accent) },
                        set: { state.preferences.dashboardAccentRGB = DashboardPalette.rgb(from: NSColor($0)) }
                    ), supportsOpacity: false)
                    Button("Reset color") { state.preferences.dashboardAccentRGB = nil }
                    Text("The dashboard stays open and your companion stays still until you close it.").font(.caption).foregroundStyle(.secondary)
                    Button("Open Dashboard",action:state.openDashboard)
                }.padding(12)
            }

            GroupBox("Desktop presence") {
                VStack(alignment: .leading, spacing: 18) {
                    slider("Size", value: $state.preferences.size, range: 70...260, suffix: "px")
                    slider("Opacity", value: $state.preferences.opacity, range: 0.15...1, percent: true)
                    Toggle("Let clicks pass through the character", isOn: $state.preferences.clickThrough)
                    Text("Use the menu bar to control Petbitty. With click-through off, double-click your companion to open Settings.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            GroupBox("Vertical position · \(state.selectedPack.name)") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Bottom reference", selection: Binding(get: { state.bottomReference }, set: { state.bottomReference = $0 })) {
                        Text("Screen bottom").tag(BottomReference.screen)
                        Text("Above the Dock").tag(BottomReference.dock)
                    }
                    HStack {
                        Text("Vertical offset")
                        Spacer()
                        TextField("Vertical offset", value: Binding(get: { state.verticalOffset }, set: { state.verticalOffset = $0 }), format: .number.precision(.fractionLength(0...1)))
                            .frame(width: 76).textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Vertical offset")
                        Text("pt").foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(get: { state.verticalOffset }, set: { state.verticalOffset = $0 }), in: state.verticalOffsetRange)
                        .accessibilityLabel("Vertical position")
                    HStack {
                        Button { state.verticalOffset -= 1 } label: { Label("Lower", systemImage: "arrow.down") }
                        Button { state.verticalOffset += 1 } label: { Label("Higher", systemImage: "arrow.up") }
                        Spacer()
                        Button("Align to Screen Bottom", action: state.alignToScreenBottom)
                    }
                    Text("Negative values move down; positive values move up. Saved separately for each character. Alignment compensates for transparent padding and follows size changes.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            GroupBox("Display") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Screen", selection: $state.preferences.displayID) {
                        Text("Primary display").tag("primary")
                        ForEach(NSScreen.screens, id: \.localizedName) { screen in
                            Text(screen.localizedName).tag(state.screenID(screen))
                        }
                    }
                    Text("Your companion walks at the selected height. If a display disconnects, it returns to the primary display and stays within reach.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Reset Position", action: state.resetPosition)
                }.padding(12)
            }
            DisplayEnhancementsView(state:state)
        }
    }

    private var movementPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            GroupBox("Movement") {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("Mode", selection: Binding(get: { state.runtime.mode }, set: { state.setMode($0) })) {
                        Text("Walk").tag(PetMode.walk)
                        Text("Stay in Place").tag(PetMode.stay)
                        Text("Pause").tag(PetMode.paused)
                        if state.runtime.mode == .hidden { Text("Hidden").tag(PetMode.hidden) }
                    }.pickerStyle(.segmented)
                    Text("Walk follows the bottom edge, with little breaks to rest, eat and play. Stay in Place keeps the position fixed while idle animations continue.")
                        .foregroundStyle(.secondary).font(.callout)
                    slider("Walking speed", value: $state.preferences.speed, range: 10...120, suffix: "px/s")
                    Toggle("Reduce movement", isOn: $state.preferences.reduceMotion)
                    Text("Your Mac's Reduce Motion setting is also respected. Pause freezes the current frame.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            Label("Bottom edge", systemImage: "rectangle.bottomthird.inset.filled").foregroundStyle(.secondary)
            Text("Other screen edges are planned for a future release.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var balloonPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            GroupBox("Photo thoughts") {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle("Show my photos occasionally", isOn: $state.preferences.photosEnabled)
                    TextField("Message", text: $state.preferences.photoMessage).textFieldStyle(.roundedBorder)
                    HStack {
                        Text("Show every")
                        TextField("Interval", value: Binding(get: { state.preferences.photoMinutes / photoUnit }, set: { state.preferences.photoMinutes = max(1, min(10080, $0 * photoUnit)) }), format: .number)
                            .frame(width: 70).textFieldStyle(.roundedBorder)
                        Picker("Unit", selection: $photoUnit) { Text("minutes").tag(1.0); Text("hours").tag(60.0) }.labelsHidden().frame(width: 105)
                        Spacer()
                    }
                    slider("Show for", value: $state.preferences.photoSeconds, range: 2...120, suffix: "seconds")
                    if state.preferences.photos.isEmpty {
                        Label("Add a photo to get started", systemImage: "photo.on.rectangle.angled").foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 12) {
                            ForEach(state.preferences.photos, id: \.self) { name in
                                VStack {
                                    if let image = NSImage(contentsOf: AppFiles.photos.appendingPathComponent(name)) {
                                        Image(nsImage: image).resizable().scaledToFit().frame(height: 86).clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    Button("Remove", role: .destructive) { state.removePhoto(name) }.font(.caption)
                                }
                            }
                        }
                    }
                    HStack {
                        Button(action: state.importPhotos) { Label("Add Photos…", systemImage: "plus") }.buttonStyle(.borderedProminent)
                        Button("Preview", action: state.showPhoto).disabled(state.preferences.photos.isEmpty)
                    }
                    Text("Photos are copied into Petbitty on this Mac. Nothing is uploaded. Images keep their proportions and scale with your companion.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            systemBalloonSettings
            Button("Choose System Information") { page = .system }
        }
    }

    private var systemBalloonSettings: some View {
        GroupBox("System balloon timing") {
            VStack(alignment: .leading, spacing: 16) {
                Toggle("Show occasional system information", isOn: $state.preferences.systemBalloons)
                HStack {
                    Text("Show every").frame(width: 110, alignment: .leading)
                    CommittedNumberField("System balloon interval", value: Binding(
                        get: { state.preferences.systemBalloonIntervalSeconds / systemIntervalUnit },
                        set: { state.preferences.systemBalloonIntervalSeconds = $0 * systemIntervalUnit }
                    ), fractionDigits: 3)
                        .frame(width: 85).textFieldStyle(.roundedBorder)
                    Picker("Interval unit", selection: $systemIntervalUnit) {
                        Text("seconds").tag(1.0)
                        Text("minutes").tag(60.0)
                        Text("hours").tag(3600.0)
                    }.labelsHidden().frame(width: 115)
                    Spacer()
                }
                HStack {
                    Text("Hide after").frame(width: 110, alignment: .leading)
                    CommittedNumberField("System balloon duration", value: Binding(
                        get: { state.preferences.balloonSeconds },
                        set: { if $0.isFinite { state.preferences.balloonSeconds = min(60, max(1, $0)) } }
                    ), fractionDigits: 2)
                        .frame(width: 85).textFieldStyle(.roundedBorder)
                    Text("seconds").foregroundStyle(.secondary)
                    Spacer()
                }
                Text("Interval: 1 second–24 hours. Visible for: 1–60 seconds. Selected readings take turns. If another balloon is visible, that round is skipped.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Quiet hours, Pause and temporary hiding suppress scheduled balloons.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }

    private var systemPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            systemBalloonSettings
            GroupBox("Information to share") {
                VStack(spacing: 20) {
                    switchRow("Battery percentage & charging", icon: "battery.75percent", value: $state.preferences.battery, detail: state.snapshot.battery.map { "\($0)%" } ?? "No battery")
                    switchRow("CPU usage", icon: "cpu", value: $state.preferences.cpu, detail: state.snapshot.cpu.map { "\($0)%" } ?? "Sampling…")
                    switchRow("Memory usage", icon: "memorychip", value: $state.preferences.memory, detail: state.snapshot.memory.map { "\($0)%" } ?? "Unavailable")
                    switchRow("Available disk space", icon: "internaldrive", value: $state.preferences.disk, detail: state.snapshot.diskGB.map { "\($0) GB" } ?? "Unavailable")
                }.padding(14)
            }
            GroupBox("More information") {
                VStack(spacing: 20) {
                    ForEach(ExtraMetric.allCases, id: \.rawValue) { metric in
                        switchRow(metric.title, icon: metric.icon,
                                  value: Binding(get: { state.preferences.isEnabled(metric) },
                                                 set: { state.preferences.setEnabled(metric, $0) }),
                                  detail: state.snapshot.detail(for: metric) ?? (metric == .network ? "Sampling…" : "Unavailable"))
                    }
                }.padding(14)
            }
            Text("Network rates average physical Ethernet/Wi-Fi traffic between samples; VPN and loopback traffic are not counted again. Awake time excludes sleep. Load average is the average number of runnable or waiting tasks over 1, 5 and 15 minutes, not a percentage. Thermal pressure is a macOS status, not a temperature in °C.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Battery temperature uses the physical battery sensor when this Mac exposes it. CPU temperature is unavailable; thermal pressure is reported separately.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Preview System Balloon", action: state.showSystemBalloon).buttonStyle(.borderedProminent)
            Text("Unavailable information is skipped. Memory is a usage estimate and may differ from Activity Monitor's memory pressure.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var schedulePage: some View {
        VStack(alignment: .leading, spacing: 22) {
            GroupBox("Hide for a while") {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        TextField("Duration", value: $hideAmount, format: .number).frame(width: 70).textFieldStyle(.roundedBorder)
                        Picker("Unit", selection: $hideUnit) { Text("minutes").tag(1.0); Text("hours").tag(60.0) }.labelsHidden().frame(width: 105)
                        Button("Hide Now") { state.hide(minutes: max(1, min(10080, hideAmount * hideUnit))) }.buttonStyle(.borderedProminent)
                        Button("Show Now", action: state.showNow)
                    }
                    if let until = state.preferences.hideUntil, until > Date() {
                        Label("Your companion returns at \(until.formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                    } else { Text("Your companion returns automatically in its previous mode.").foregroundStyle(.secondary) }
                    Text("The menu bar stays available while hidden. The timer also survives restarting Petbitty.").font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            GroupBox("Quiet hours") {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle("Keep balloons quiet during these hours", isOn: $state.preferences.quietEnabled)
                    HStack {
                        Picker("From", selection: $state.preferences.quietStart) { ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) } }
                        Picker("Until", selection: $state.preferences.quietEnd) { ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) } }
                    }.frame(maxWidth: 360)
                    Text("Uses your Mac's local time. Your companion still animates. No sound is played by this build.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
        }
    }

    private var updatesPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            GroupBox("Petbitty \(appVersion)") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tiny characters for your desktop.").font(.headline)
                    Text("A native macOS app. Free to use. No account, subscription or paid server. Your photos and settings stay on this Mac.")
                    Text("Local preview · Ad-hoc signed · Not notarized by Apple").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            GroupBox("GitHub Releases") {
                VStack(alignment: .leading, spacing: 14) {
                    TextField("GitHub owner/repository", text: $state.preferences.githubRepository).textFieldStyle(.roundedBorder)
                    Toggle("Check for updates when Petbitty opens", isOn: $state.preferences.checkUpdatesOnLaunch)
                    HStack {
                        Button(state.checkingUpdate ? "Checking…" : "Check for Updates") { Task { await state.checkForUpdates() } }.disabled(state.checkingUpdate)
                        if let url = state.updateURL { Link("Download Update…", destination: url) }
                        if state.checkingUpdate { ProgressView().controlSize(.small) }
                    }
                    if !state.updateStatus.isEmpty { Text(state.updateStatus).font(.callout) }
                    Text("The public repository has not been configured yet. Once releases are published, the app can check and open the download page. Automatic installation is planned.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            Button("Open Local Data Folder") { NSWorkspace.shared.open(AppFiles.root) }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String = "", percent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(percent ? "\(Int(value.wrappedValue * 100))%" : "\(Int(value.wrappedValue)) \(suffix)")
                    .monospacedDigit().foregroundStyle(.secondary).font(.caption)
            }
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }

    private func switchRow(_ title: String, icon: String, value: Binding<Bool>, detail: String? = nil) -> some View {
        Toggle(isOn: value) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                if let detail { Text(detail).foregroundStyle(.secondary).monospacedDigit() }
            }
        }.toggleStyle(.switch).controlSize(.small)
    }
}


// The native field editor owns its draft until Return or focus loss. AppState
// publishes animation frames continuously; rendering a formatted model value
// into an active editor would erase empty/partial numbers and move its caret.
private struct CommittedNumberField: NSViewRepresentable {
    let title: String
    @Binding var value: Double
    let fractionDigits: Int

    init(_ title: String, value: Binding<Double>, fractionDigits: Int) {
        self.title = title
        self._value = value
        self.fractionDigits = fractionDigits
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: "")
        field.isEditable = true
        field.isSelectable = true
        field.bezelStyle = .roundedBezel
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.setAccessibilityLabel(title)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        guard field.currentEditor() == nil else { return }
        let text = formattedValue
        if field.stringValue != text { field.stringValue = text }
    }

    private var formatter: NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = fractionDigits
        return formatter
    }

    private var formattedValue: String {
        formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CommittedNumberField
        init(_ parent: CommittedNumberField) { self.parent = parent }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let separator = parent.formatter.decimalSeparator ?? "."
            let draft = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: separator, with: ".")
            if let number = Double(draft), number.isFinite {
                parent.value = number
            }
            // Binding setters enforce bounds. Invalid drafts restore the last
            // committed value instead of changing persisted preferences.
            field.stringValue = parent.formattedValue
        }
    }
}
