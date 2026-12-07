import AppKit
import SwiftUI
import PetbittyCore

struct AutomationSettingsView: View {
    @ObservedObject var store: CompanionStore
    var photos: [String]
    @State private var profile: CompanionProfile = .normal
    @State private var minutes = 30.0
    @State private var trigger: CompanionRule.Trigger = .batteryBelow
    @State private var action: CompanionRule.Action = .message
    @State private var threshold = 20.0
    @State private var value = "Time to plug in"
    @State private var condition = ""
    @State private var selectedProfile: CompanionProfile = .focus
    @State private var selectedPhoto = ""
    @State private var shortcutName = ""
    @State private var cooldown = 30.0
    var body: some View {
        VStack(alignment:.leading,spacing:22) {
            profileBox; alertsBox; rulesBox; extensionsBox
            Text(store.status).font(.caption).foregroundStyle(.secondary)
        }.onAppear { profile = store.data.profile }
    }
    private var profileBox: some View {
        GroupBox("Context & balloon queue") {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Picker("Mode",selection:$profile) { ForEach(CompanionProfile.allCases,id:\.self) { Text($0.title).tag($0) } }
                    Stepper("\(Int(minutes)) min",value:$minutes,in:1...1440)
                    Button("Apply") { store.setProfile(profile,minutes:minutes) }.buttonStyle(.borderedProminent)
                }
                Text("Current · \(store.effectiveProfile.title)\(store.data.profileUntil.map { " · Returns at \($0.formatted(date:.omitted,time:.shortened))" } ?? "")").font(.headline)
                Text("Focus rests and dims the companion; Relax slows its travel. Meeting and Presentation hide it and defer balloons until the selected time. Normal returns to your saved movement settings.").font(.caption).foregroundStyle(.secondary)
                Stepper(store.data.maximumBalloonsPerHour == 0 ? "Routine balloon limit · Unlimited" : "At most \(store.data.maximumBalloonsPerHour) routine balloons per hour",value:$store.data.maximumBalloonsPerHour,in:0...120)
                Text("Manual previews and time-sensitive messages bypass the routine cap. Quiet hours and Meeting/Presentation still suppress automatic balloons. Pending duplicates keep their latest content.").font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Message priorities") {
                    VStack(spacing:10) {
                        ForEach(CompanionEventKind.allCases.filter { $0 != .interaction },id:\.self) { source in
                            Picker(source.rawValue.capitalized,selection:Binding(get:{ store.data.priorityOverrides?[source.rawValue] ?? -1 },set:{ selected in
                                var overrides = store.data.priorityOverrides ?? [:]
                                if selected < 0 { overrides.removeValue(forKey:source.rawValue) } else { overrides[source.rawValue] = selected }
                                store.data.priorityOverrides = overrides
                            })) {
                                Text("Automatic").tag(-1); Text("Quiet").tag(10); Text("Normal").tag(40); Text("Important").tag(85)
                            }
                        }
                    }.padding(.top,8)
                }

            }.padding(12)
        }
    }
    private var alertsBox: some View {
        GroupBox("System alerts") {
            VStack(alignment:.leading,spacing:12) {
                Toggle("Tell me when my Mac needs attention",isOn:$store.data.alertsEnabled)
                Stepper("Battery at or below \(Int(store.data.batteryAlert))%",value:$store.data.batteryAlert,in:1...100)
                Stepper("CPU at or above \(Int(store.data.cpuAlert))%",value:$store.data.cpuAlert,in:1...100)
                Stepper("Disk space at or below \(Int(store.data.diskAlertGB)) GB",value:$store.data.diskAlertGB,in:1...10000)
                Text("Each alert repeats at most once per 30 minutes while its condition remains active. Unavailable readings are skipped.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var rulesBox: some View {
        GroupBox("Your rules") {
            VStack(alignment:.leading,spacing:12) {
                Picker("When",selection:$trigger) { ForEach(CompanionRule.Trigger.allCases,id:\.self) { Text($0.label).tag($0) } }
                if [.batteryBelow,.cpuAbove,.diskBelow,.hour].contains(trigger) { TextField(trigger == .hour ? "Hour (0–23, local time)" : "Threshold (% or GB)",value:$threshold,format:.number) }
                if trigger == .location { TextField("City name to match",text:$condition) }
                Picker("Then",selection:$action) { ForEach(CompanionRule.Action.allCases,id:\.self) { Text($0.rawValue.capitalized).tag($0) } }
                if action == .profile {
                    Picker("Profile",selection:$selectedProfile) { ForEach(CompanionProfile.allCases,id:\.self) { Text($0.title).tag($0) } }
                } else if action == .photo {
                    Picker("Saved photo",selection:$selectedPhoto) { Text("Choose a photo").tag(""); ForEach(photos,id:\.self) { Text($0).tag($0) } }
                } else if action == .shortcut { TextField("Apple Shortcut name",text:$shortcutName) }
                else { TextField("Message",text:$value) }
                Stepper("Cooldown \(Int(cooldown)) minutes",value:$cooldown,in:1...1440)
                Button("Add Rule") {
                    guard threshold.isFinite, trigger != .hour || (0...23).contains(threshold), trigger != .location || !condition.isEmpty, store.data.rules.count < 50 else { store.status = "Check the threshold or city condition."; return }
                    store.addRule(candidateRule,photos:photos)
                }.disabled(!candidateRule.isValid(photoNames:photos) || store.data.rules.count >= 50)
                ForEach(store.data.rules) { item in
                    HStack {
                        Toggle("\(item.trigger.label) → \(item.action.rawValue.capitalized)",isOn:Binding(get:{ item.enabled },set:{ enabled in if let i = store.data.rules.firstIndex(where:{$0.id == item.id}) { store.data.rules[i].enabled = enabled } }))
                        Spacer()
                        Button(role:.destructive) { store.data.rules.removeAll { $0.id == item.id } } label: { Image(systemName:"minus.circle") }
                    }
                }
                Text("Hour rules use local time at the start of the selected hour. Rain rules use fresh forecasts. City arrival rules run after you explicitly update Current City; continuous location tracking is off. Shortcut actions run only the name you configure.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var candidateRule: CompanionRule {
        let payload = action == .profile ? selectedProfile.rawValue : action == .photo ? selectedPhoto : action == .shortcut ? shortcutName : value
        var rule = CompanionRule(trigger:trigger,threshold:threshold,action:action,value:payload)
        rule.conditionText = condition; rule.cooldownMinutes = cooldown; return rule
    }
    private var extensionsBox: some View {
        GroupBox("Local message extensions") {
            VStack(alignment:.leading,spacing:12) {
                Button("Import Message Pack…",action:store.importExtension)
                Text("A bounded JSON pack contains id, name, messages, intervalMinutes and enabled. This first extension format adds local balloon content; it cannot execute scripts or fetch remote code.").font(.caption).foregroundStyle(.secondary)
                ForEach(store.data.extensions) { item in
                    HStack {
                        Toggle(item.name,isOn:Binding(get:{ item.enabled },set:{ enabled in if let i = store.data.extensions.firstIndex(where:{$0.id == item.id}) { store.data.extensions[i].enabled = enabled } }))
                        Spacer()
                        Button("Preview") { if let text = item.messages.first { store.preview(text) } }
                        Button(role:.destructive) { store.data.extensions.removeAll { $0.id == item.id } } label: { Image(systemName:"minus.circle") }
                    }
                }
            }.padding(12)
        }
    }
}

extension CompanionRule.Trigger {
    var label: String {
        switch self {
        case .batteryBelow: return "Battery is low"
        case .cpuAbove: return "CPU usage is high"
        case .diskBelow: return "Disk space is low"
        case .focusStarted: return "Focus starts"
        case .focusComplete: return "Focus completes"
        case .rain: return "Rain is forecast"
        case .location: return "Current city changes"
        case .hour: return "At a local hour"
        }
    }
}

struct ConnectionsSettingsView: View {
    @ObservedObject var store: CompanionStore
    @State private var actionTitle = ""
    @State private var actionValue = ""
    @State private var kind: CompanionQuickAction.Kind = .openURL
    var body: some View {
        VStack(alignment:.leading,spacing:22) {
            calendarBox; musicBox; downloadsBox; shortcutsBox
            Text(store.status).font(.callout).foregroundStyle(.secondary)
        }
    }
    private var calendarBox: some View {
        GroupBox("Calendar · Read-only") {
            VStack(alignment:.leading,spacing:12) {
                Toggle("Share upcoming appointments",isOn:Binding(get:{ store.data.calendarEnabled },set:{ enabled in if enabled { store.connectCalendar() } else { store.disconnectCalendar() } }))
                Button("Connect Calendar…",action:store.connectCalendar)
                Stepper("Remind me \(Int(store.data.calendarLeadMinutes)) minutes before",value:$store.data.calendarLeadMinutes,in:1...60)
                ForEach(store.calendarItems) { item in
                    HStack {
                        VStack(alignment:.leading) { Text(item.title); Text(item.allDay ? "All day" : item.start.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        if let url = item.meetingURL { Button("Open Meeting") { NSWorkspace.shared.open(url) } }
                    }
                }
                Text("macOS asks for calendar access only when you connect. Petbitty reads the next 24 hours and never creates, edits or uploads events.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var musicBox: some View {
        GroupBox("Now playing · Media sources") {
            VStack(alignment:.leading,spacing:12) {
                Toggle("Apple Music",isOn:Binding(get:{ store.data.musicEnabled },set:{ value in if value { store.connectMusic() } else { store.disconnectMusic() } }))
                Toggle("Spotify",isOn:Binding(get:{ store.data.spotifyEnabled == true },set:{ value in if value { store.connectSpotify() } else { store.disconnectSpotify() } }))
                Text("The player name appears with the title and artist.").font(.caption).foregroundStyle(.secondary)
                Text(store.track ?? "No supported track is playing.").foregroundStyle(.secondary)
                Button("Show Track") { if let text = store.track { store.preview(text,kind:.music) } }.disabled(store.track == nil)
                Text("Connect each player separately. macOS may ask for Automation permission. Only running Apple Music and Spotify apps are read; browser video and other players are not supported. If both play, Music takes priority.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var downloadsBox: some View {
        GroupBox("Download folder") {
            VStack(alignment:.leading,spacing:12) {
                HStack { Button("Choose Folder…",action:store.chooseDownloads); if store.data.downloadFolder != nil { Button("Disconnect") { store.data.downloadFolder = nil } } }
                Text(store.data.downloadFolder == nil ? "Not connected" : "Observed partial downloads: \(store.activeDownloads)")
                Text("Watches only your chosen folder. A completion is reported when an observed .download, .crdownload or .part item becomes its finished file. Existing destination files and .aria2 sidecars are not announced because completion cannot be confirmed. Only readable files are observed. Byte progress is not guessed.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var shortcutsBox: some View {
        GroupBox("Quick actions & Apple Shortcuts") {
            VStack(alignment:.leading,spacing:12) {
                HStack { TextField("Action title",text:$actionTitle); Picker("Type",selection:$kind) { Text("Website / file URL").tag(CompanionQuickAction.Kind.openURL); Text("Apple Shortcut").tag(CompanionQuickAction.Kind.shortcut) } }
                TextField(kind == .shortcut ? "Shortcut name" : "https://… or file:///…",text:$actionValue)
                HStack {
                    Button("Add Action") {
                        let item = CompanionQuickAction(title:actionTitle,kind:kind,value:actionValue)
                        guard item.destination != nil, store.data.quickActions.count < 50 else { store.status = "Use a valid web/file URL or Shortcut name."; return }
                        store.data.quickActions.append(item); actionTitle = ""; actionValue = ""
                    }.disabled(actionTitle.isEmpty || actionValue.isEmpty)
                    Button("Choose App, File or Folder…") {
                        let picker = NSOpenPanel(); picker.canChooseFiles = true; picker.canChooseDirectories = true
                        guard picker.runModal() == .OK, let url = picker.url, store.data.quickActions.count < 50 else { return }
                        store.data.quickActions.append(CompanionQuickAction(title:url.deletingPathExtension().lastPathComponent,kind:.openURL,value:url.absoluteString))
                    }
                }
                ForEach(store.data.quickActions) { item in
                    HStack { Text(item.title); Spacer(); Button("Run") { store.execute(item) }; Button(role:.destructive) { store.data.quickActions.removeAll { $0.id == item.id } } label: { Image(systemName:"minus.circle") } }
                }
                Text("Actions also appear in the menu bar. They run only when selected or invoked by a rule you configure. Petbitty does not execute arbitrary shell commands.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
}
