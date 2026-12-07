import AppKit
import SwiftUI
import PetbittyCore

struct FileShelfView: View {
    @ObservedObject var shelf: FileShelf
    @State private var targeted = false
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Label("File Shelf",systemImage:"tray.2.fill").font(.title2.bold()); Spacer(); Text("\(shelf.entries.count)/100").foregroundStyle(.secondary) }
            Text("Drop files or folders here, or onto your companion. Drag a reference out to use its original file. Removing a reference never deletes the original.")
                .font(.callout).foregroundStyle(.secondary)
            HStack { Button("Add Files or Folders…",action:shelf.chooseFiles).buttonStyle(.borderedProminent); Button("Clear References",action:shelf.clear).disabled(shelf.entries.isEmpty) }
            if !shelf.entries.isEmpty {
                ShelfDragRow(shelf:shelf,ids:shelf.entries.map(\.id),title:"↗ Drag all \(shelf.entries.count) items")
                    .frame(height:36).background(Color.orange.opacity(0.12),in:RoundedRectangle(cornerRadius:8))
            }
            if shelf.entries.isEmpty {
                ContentUnavailableView("A little room for your files",systemImage:"tray",description:Text("Drop something here to keep it within reach."))
                    .frame(maxWidth:.infinity,minHeight:150)
            } else {
                ScrollView {
                    LazyVStack(spacing:10) {
                        ForEach(shelf.entries) { entry in shelfRow(entry) }
                    }
                }.frame(height:min(420,max(150,CGFloat(shelf.entries.count)*60)))
            }
            if let error = shelf.error { Text(error).font(.caption).foregroundStyle(.red) }
            Text("With click-through enabled, the character temporarily accepts file drags. You can always open the shelf from the menu bar.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(targeted ? Color.orange.opacity(0.12) : Color.clear,in:RoundedRectangle(cornerRadius:14))
        .dropDestination(for:URL.self) { urls,_ in
            do { try shelf.add(urls); return true } catch { shelf.error = error.localizedDescription; return false }
        } isTargeted: { targeted = $0 }
        .tint(.orange)
    }
    private func shelfRow(_ entry: ShelfEntry) -> some View {
        let available = shelf.isAvailable(entry)
        return HStack(spacing:10) {
            Image(systemName:available ? "doc.on.doc" : "questionmark.folder").foregroundStyle(available ? Color.orange : Color.secondary)
            VStack(alignment:.leading,spacing:3) {
                ShelfDragRow(shelf:shelf,ids:[entry.id],title:entry.name).frame(height:30).help(shelf.url(for:entry)?.path ?? entry.name)
                if !available { Text("Original unavailable · Reference only").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button("Open") { shelf.open(entry) }.disabled(!available)
            Button { shelf.reveal(entry) } label: { Image(systemName:"magnifyingglass") }.help("Show original in Finder").disabled(!available)
            Button(role:.destructive) { shelf.remove(entry.id) } label: { Image(systemName:"xmark") }.help("Remove reference only")
        }.padding(10).background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:10))

    }
}

struct DailyToolsView: View {
    @ObservedObject var store: CompanionStore
    @State private var work = 25.0
    @State private var rest = 5.0
    @State private var reminder = ""
    @State private var due = Date().addingTimeInterval(300)
    @State private var repeatMinutes = 0.0
    @State private var customRepeatMinutes = 30.0
    @State private var task = ""
    @State private var note = ""
    @State private var city = "Tokyo"
    @State private var zone = "Asia/Tokyo"
    @State private var allTasks = false
    @State private var allReminders = false
    @State private var allNotes = false
    var body: some View {
        VStack(alignment:.leading,spacing:22) {
            focusBox; tasksBox; remindersBox; wellnessBox; notesBox; clocksBox
            Text(store.status).font(.caption).foregroundStyle(.secondary)
        }
    }
    private var focusBox: some View {
        GroupBox("Focus & breaks") {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    VStack(alignment:.leading) {
                        Text(store.data.focus.phase == .idle ? "Ready when you are" : store.data.focus.phase == .work ? "Focus" : "Break").font(.headline)
                        Text(store.data.focus.phase == .idle ? "25:00" : store.focusRemaining).font(.system(size:36,weight:.medium,design:.rounded)).monospacedDigit()
                    }
                    Spacer()
                    if store.data.focus.phase == .idle { Button("Start Focus") { store.startFocus(work:work,rest:rest) }.buttonStyle(.borderedProminent) }
                    else {
                        Button(store.data.focus.isPaused ? "Resume" : "Pause") { store.toggleFocusPause() }
                        Button("End Session") { store.cancelFocus() }
                    }
                }
                HStack {
                    Stepper("Work \(Int(work)) min",value:$work,in:1...240)
                    Stepper("Break \(Int(rest)) min",value:$rest,in:1...120)
                }.disabled(store.data.focus.phase != .idle)
                Text("During Focus your companion rests, becomes more transparent and defers routine balloons. Time-sensitive reminders bypass the routine hourly cap, but still follow quiet hours. Timers survive restarting.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var tasksBox: some View {
        GroupBox("Today's small steps") {
            VStack(alignment:.leading,spacing:12) {
                HStack { TextField("One thing to do",text:$task); Button("Add") { store.addTask(task); task = "" }.disabled(task.trimmingCharacters(in:.whitespaces).isEmpty || store.data.tasks.count >= 500) }
                if store.data.tasks.count > 20 { Toggle("Show all tasks (\(store.data.tasks.count))",isOn:$allTasks).toggleStyle(.switch) }
                ForEach(Array(store.data.tasks.suffix(allTasks ? store.data.tasks.count : 20))) { item in
                    HStack {
                        Toggle(item.text,isOn:Binding(get:{ item.completedAt != nil },set:{ _ in store.toggleTask(item.id) })).toggleStyle(.checkbox)
                        Spacer()
                        Button(role:.destructive) { store.data.tasks.removeAll { $0.id == item.id } } label: { Image(systemName:"minus.circle") }
                    }
                }
                Button("Show Daily Summary") { store.preview(store.dailySummary()) }
                Text(store.dailySummary()).font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var remindersBox: some View {
        GroupBox("Personal reminders") {
            VStack(alignment:.leading,spacing:12) {
                TextField("What should your companion remind you?",text:$reminder)
                HStack {
                    DatePicker("When",selection:$due,displayedComponents:[.date,.hourAndMinute])
                    Picker("Repeat",selection:$repeatMinutes) { Text("Once").tag(0.0); Text("Hourly").tag(60.0); Text("Every 24 hours").tag(1440.0); Text("Every 7 days").tag(10080.0); Text("Custom").tag(-1.0) }.frame(maxWidth:210)
                }
                if repeatMinutes < 0 { Stepper("Repeat every \(Int(customRepeatMinutes)) minutes",value:$customRepeatMinutes,in:1...10080) }
                Button("Add Reminder") { store.addReminder(text:reminder,due:due,repeatMinutes:repeatMinutes < 0 ? customRepeatMinutes : repeatMinutes > 0 ? repeatMinutes : nil); reminder = "" }.disabled(reminder.trimmingCharacters(in:.whitespaces).isEmpty || store.data.reminders.count >= 200)
                if store.data.reminders.count > 20 { Toggle("Show all reminders (\(store.data.reminders.count))",isOn:$allReminders).toggleStyle(.switch) }
                ForEach(Array(store.data.reminders.suffix(allReminders ? store.data.reminders.count : 20))) { item in
                    HStack {
                        VStack(alignment:.leading,spacing:3) {
                            Text(item.text)
                            Text("\(item.due.formatted(date:.abbreviated,time:.shortened))\(item.repeatSeconds.map { " · Every \(Int($0 / 60)) min" } ?? " · Once")").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("Enabled",isOn:Binding(get:{ item.enabled },set:{ value in if let i = store.data.reminders.firstIndex(where:{$0.id == item.id}) { store.data.reminders[i].enabled = value } })).labelsHidden()
                        Button(role:.destructive) { store.data.reminders.removeAll { $0.id == item.id } } label: { Image(systemName:"minus.circle") }
                    }
                }
            }.padding(12)
        }
    }
    private var wellnessBox: some View {
        GroupBox("Gentle wellness reminders") {
            VStack(alignment:.leading,spacing:12) {
                Toggle("Remind me to rest my eyes, stretch and drink water",isOn:$store.data.wellnessEnabled)
                Stepper("Every \(Int(store.data.wellnessMinutes)) minutes",value:$store.data.wellnessMinutes,in:1...240)
                Text("These are optional break prompts, not health tracking. They wait while you focus or interact with the character.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var notesBox: some View {
        GroupBox("Notes, vocabulary & mood") {
            VStack(alignment:.leading,spacing:12) {
                Toggle("Occasionally share my notes, vocabulary and world clocks",isOn:$store.data.tipsEnabled)
                Stepper("Every \(Int(store.data.tipMinutes)) minutes",value:$store.data.tipMinutes,in:1...1440)
                HStack { TextField("A little note or word to remember",text:$note); Button("Add") { store.addNote(note); note = "" }.disabled(note.isEmpty || store.data.notes.count >= 100) }
                Button("Import Text…",action:store.importNotes)
                if store.data.notes.count > 8 { Toggle("Show all notes (\(store.data.notes.count))",isOn:$allNotes).toggleStyle(.switch) }
                ForEach(Array(store.data.notes.suffix(allNotes ? store.data.notes.count : 8))) { item in
                    HStack { Text(item.text).lineLimit(2); Spacer(); Button("Show") { store.preview(item.text) }; Button(role:.destructive) { store.data.notes.removeAll { $0.id == item.id } } label: { Image(systemName:"minus.circle") } }
                }
                Text("How are you feeling?").font(.headline)
                HStack {
                    ForEach(["Happy","Calm","Neutral","Tired","Stressed"],id:\.self) { feeling in Button(feeling) { store.addMood(feeling) } }
                }
                if let mood = store.data.moods.last { Text("Last check-in · \(mood.feeling) · \(mood.date.formatted(date:.abbreviated,time:.shortened))").font(.caption).foregroundStyle(.secondary) }
                if !store.data.moods.isEmpty {
                    DisclosureGroup("Mood history (\(store.data.moods.count))") {
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:10) {
                                ForEach(store.data.moods.reversed()) { mood in
                                    HStack {
                                        Text("\(mood.feeling) · \(mood.date.formatted(date:.abbreviated,time:.shortened))")
                                        Spacer()
                                        Button(role:.destructive) { store.data.moods.removeAll { $0.id == mood.id } } label: { Image(systemName:"minus.circle") }
                                    }
                                }
                            }
                        }.frame(height:180)
                        Button("Clear Mood History",role:.destructive) { store.data.moods.removeAll() }.padding(.top,8)
                    }
                }
                Text("Notes and mood history stay on this Mac. Nothing is sent to a cloud service.").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private var clocksBox: some View {
        GroupBox("World clocks") {
            VStack(alignment:.leading,spacing:12) {
                HStack { TextField("City label",text:$city); TextField("IANA time zone",text:$zone); Button("Add Clock") { store.addClock(city:city,zone:zone) } }
                Text("Examples: Asia/Tokyo · Europe/London · America/New_York").font(.caption).foregroundStyle(.secondary)
                ForEach(store.data.clocks) { item in
                    HStack { Text(item.display(at:store.clock)).monospacedDigit(); Spacer(); Button("Show") { store.preview(item.display(at:Date())) }; Button(role:.destructive) { store.data.clocks.removeAll { $0.id == item.id } } label: { Image(systemName:"minus.circle") } }
                }
            }.padding(12)
        }
    }
}

struct WeatherSettingsView: View {
    @ObservedObject var store: CompanionStore
    @State private var query = "Bangkok"
    var body: some View {
        VStack(alignment:.leading,spacing:22) {
            GroupBox("City & forecast") {
                VStack(alignment:.leading,spacing:14) {
                    Toggle("Enable weather balloons",isOn:$store.data.weather.enabled)
                    HStack { TextField("Find a city",text:$query); Button("Find City") { store.findCity(query) }.disabled(store.busy || query.isEmpty); Button("Use Current City",action:store.useCurrentCity).disabled(store.busy) }
                    TextField("Place label",text:$store.data.weather.city)
                    HStack {
                        TextField("Latitude",value:$store.data.weather.latitude,format:.number.precision(.fractionLength(0...4)))
                        TextField("Longitude",value:$store.data.weather.longitude,format:.number.precision(.fractionLength(0...4)))
                    }
                    Text(store.data.weather.usesLocation ? "City selected from Location Services. Use Current City again when you move; no continuous background tracking." : "Manual city · Location access is not required.").font(.caption).foregroundStyle(.secondary)
                    TextField("Contact URL or email for MET Norway",text:$store.data.weather.contact)
                    Text("The free MET Norway API requires an identifying contact, such as your GitHub project URL or email. No account, key or payment is needed. Approximate coordinates are sent directly from your Mac only when enabled; requests are cached for at least 30 minutes.").font(.caption).foregroundStyle(.secondary)
                    Stepper("Share weather every \(Int(store.data.weather.intervalMinutes)) minutes",value:$store.data.weather.intervalMinutes,in:30...1440,step:30)
                    Toggle("Tell me when rain is forecast in the next hour",isOn:$store.data.weather.rainAlerts)
                    Button("Refresh Forecast",action:store.refreshWeather).buttonStyle(.borderedProminent).disabled(!store.data.weather.enabled || !WeatherService.validContact(store.data.weather.contact) || !store.data.weather.validCoordinates)
                    Link("MET Norway · CC BY 4.0 · Service terms",destination:URL(string:"https://api.met.no/doc/TermsOfService")!)
                }.padding(12)
            }
            if let reading = store.weatherReading {
                GroupBox("Latest forecast") {
                    VStack(alignment:.leading,spacing:12) {
                        Text(reading.summary).font(.title3.bold())
                        Text("Humidity \(reading.humidity.map { "\(Int($0))%" } ?? "unavailable") · Wind \(reading.wind.map { String(format:"%.1f m/s",$0) } ?? "unavailable")")
                        Text("Rain next hour · \(reading.rainMM.map { String(format:"%.1f mm",$0) } ?? "unavailable")")
                        Text("Forecast time \(reading.forecastAt.formatted(date:.abbreviated,time:.shortened)) · Checked \(reading.fetchedAt.formatted(date:.abbreviated,time:.shortened))").font(.caption).foregroundStyle(.secondary)
                        if reading.isStale(at:store.clock) { Label("Cached forecast · May be out of date",systemImage:"clock.badge.exclamationmark").foregroundStyle(.orange) }
                        Button("Show Forecast") { store.preview("\(reading.isStale(at:Date()) ? "Cached · " : "")\(reading.summary)",kind:.weather) }
                        Text("Source: MET Norway. This is model forecast data. Feels-like temperature and rain probability are not supplied by this adapter.").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                }
            }
            Text(store.status).font(.callout).foregroundStyle(.secondary)
        }.onAppear { query = store.data.weather.city }
    }
}
