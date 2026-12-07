import AppKit
import Combine
import PetbittyCore

@MainActor final class CompanionStore: ObservableObject {
    @Published var data: CompanionData { didSet { if data != oldValue { save() } } }
    @Published private(set) var clock = Date()
    @Published private(set) var weatherReading: WeatherReading?
    @Published private(set) var calendarItems: [CompanionCalendarItem] = []
    @Published private(set) var track: String?
    @Published private(set) var playingMedia: PlayingMedia?
    @Published private(set) var activeDownloads = 0
    @Published var status = ""
    @Published var busy = false
    var onEvent: ((CompanionEvent) -> Void)?
    var onRuleAction: ((CompanionRule) -> Void)?
    var onCancelEvents: ((CompanionEventKind) -> Void)?
    private let storage: URL
    private lazy var weather = WeatherService(cache: storage.deletingLastPathComponent().appendingPathComponent("weather-cache.json"))
    private lazy var integrations = CompanionIntegrations()
    private var lastTick: Date?
    private var wellnessAt: Date?
    private var tipAt: Date?
    private var weatherAt: Date?
    private var calendarAt: Date?
    private var musicAt: Date?
    private var mediaGeneration = 0
    private var mediaTask: Task<Void,Never>?
    private var downloadsAt: Date?
    private var lastTrack: String?
    private var lastCity: String?
    private var notifiedEvents: Set<String> = []
    private var lastAlert: [String: Date] = [:]
    private var extensionAt: [String:Date] = [:]
    private var tipIndex = 0
    private var weatherRequest = false
    private var musicRequest = false
    private var calendarRequest = false
    private var downloadRequest = false
    private var previousWellness = false
    private var previousTips = false
    init(storage: URL = AppFiles.root.appendingPathComponent("companion.json")) {
        self.storage = storage
        if let size = try? storage.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 4_000_000,
           let bytes = try? Data(contentsOf:storage), let decoded = try? JSONDecoder().decode(CompanionData.self,from:bytes) { data = decoded }
        else { data = CompanionData() }
        if let bytes = try? Data(contentsOf:storage.deletingLastPathComponent().appendingPathComponent("weather-cache.json")) {
            if let reading = try? JSONDecoder().decode(WeatherReading.self,from:bytes), reading.isSane { weatherReading = reading }
        }
    }
    var effectiveProfile: CompanionProfile { data.profile == .normal && data.focus.isWorking ? .focus : data.profile }
    var focusRemaining: String {
        let value = Int(data.focus.remaining(at:clock)); return String(format:"%02d:%02d",value/60,value%60)
    }
    func setProfile(_ profile: CompanionProfile, minutes: Double = 30, now: Date = Date()) {
        data.profile = profile
        data.profileUntil = profile == .normal ? nil : now.addingTimeInterval(max(1,min(1440,minutes.isFinite ? minutes : 30))*60)
    }
    func startFocus(work: Double, rest: Double, now: Date = Date()) {
        data.focus.start(at:now,workMinutes:work,breakMinutes:rest)
        onEvent?(CompanionEvent(text:"Focus time · You've got this",kind:.focus,priority:80,createdAt:now,manual:true))
        evaluateRules(at:now,signal:.focusStarted)
    }
    func toggleFocusPause(now: Date = Date()) { if data.focus.isPaused { data.focus.resume(at:now) } else { data.focus.pause(at:now) } }
    func cancelFocus() { data.focus.cancel(); onCancelEvents?(.focus) }
    func addReminder(text: String, due: Date, repeatMinutes: Double?) {
        let clean = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty, data.reminders.count < 200 else { return }
        data.reminders.append(CompanionReminder(text:clean,due:due,repeatSeconds:repeatMinutes.map { max(1,min(525600,$0))*60 }))
    }
    func addTask(_ text: String) { let clean = text.trimmingCharacters(in:.whitespacesAndNewlines); if !clean.isEmpty && data.tasks.count < 500 { data.tasks.append(CompanionTask(text:clean)) } }
    @discardableResult func addRule(_ rule: CompanionRule, photos: [String]) -> Bool {
        guard rule.isValid(photoNames:photos), data.rules.count < 50 else { status = "Choose a valid condition and action value before adding the rule."; return false }
        data.rules.append(rule); return true
    }
    func toggleTask(_ id: UUID) { if let index = data.tasks.firstIndex(where: { $0.id == id }) { data.tasks[index].completedAt = data.tasks[index].completedAt == nil ? Date() : nil } }
    func addNote(_ text: String) { let clean = text.trimmingCharacters(in:.whitespacesAndNewlines); if !clean.isEmpty && data.notes.count < 100 { data.notes.append(CompanionNote(text:clean)) } }
    func addMood(_ feeling: String) { data.moods.append(CompanionMood(feeling:feeling)); if data.moods.count > 1000 { data.moods.removeFirst() } }
    func addClock(city: String, zone: String) {
        guard TimeZone(identifier:zone) != nil, !city.isEmpty, data.clocks.count < 20 else { status = "Choose a valid IANA time zone, such as Asia/Tokyo."; return }
        data.clocks.append(CompanionClock(city:city,timeZone:zone))
    }
    func preview(_ text: String, kind: CompanionEventKind = .tip) { onEvent?(CompanionEvent(text:text,kind:kind,priority:100,manual:true)) }
    func dailySummary(at date: Date = Date()) -> String {
        let calendar = Calendar.current
        let tasks = data.tasks.filter { $0.completedAt.map { calendar.isDate($0,inSameDayAs:date) } ?? false }.count
        let focus = data.completedFocus.filter { calendar.isDate($0,inSameDayAs:date) }.count
        let moods = data.moods.filter { calendar.isDate($0.date,inSameDayAs:date) }.count
        return "Today · \(tasks) tasks · \(focus) Focus sessions · \(moods) mood check-ins"
    }
    func execute(_ action: CompanionQuickAction) {
        guard let url = action.destination else { status = "Choose a valid web/file URL or an Apple Shortcut name."; return }
        NSWorkspace.shared.open(url)
    }
    func tick(at now: Date, snapshot: SystemSnapshot) {
        guard lastTick.map({ now.timeIntervalSince($0) >= 1 }) ?? true else { return }
        lastTick = now; clock = now
        if let until = data.profileUntil, now >= until { data.profile = .normal; data.profileUntil = nil }
        var updated = data
        var completedWork = false
        if let completion = updated.focus.advance(at:now) {
            if completion == .workComplete { updated.completedFocus.append(now) }
            var event = CompanionEvent(text:completion == .workComplete ? "Focus complete · Time for a gentle break" : "Break complete · Ready when you are",kind:.focus,priority:80,createdAt:now,key:"focus-state",reaction:completion == .workComplete ? .stretch : .idle)
            event.validUntil = now.addingTimeInterval(900)
            onEvent?(event)
            completedWork = completion == .workComplete
        }
        for index in updated.reminders.indices where updated.reminders[index].takeDue(at:now) {
            let reminder = updated.reminders[index]
            onEvent?(CompanionEvent(text:"Reminder · \(reminder.text)",kind:.reminder,priority:85,createdAt:now,key:"reminder-\(reminder.id)"))
        }
        if updated != data { data = updated }
        if completedWork { evaluateRules(at:now,signal:.focusComplete) }
        if data.wellnessEnabled {
            if wellnessAt == nil || !previousWellness { wellnessAt = now.addingTimeInterval(data.wellnessMinutes*60) }
            if now >= wellnessAt! {
                let messages = ["Rest your eyes · Look into the distance for a moment", "A gentle stretch · Relax your shoulders", "A little water break?"]
                onEvent?(CompanionEvent(text:messages[tipIndex % messages.count],kind:.wellness,priority:30,createdAt:now,key:"wellness"))
                tipIndex += 1; wellnessAt = now.addingTimeInterval(max(60,data.wellnessMinutes*60))
            }
        } else { wellnessAt = nil }
        previousWellness = data.wellnessEnabled
        if data.tipsEnabled {
            if tipAt == nil || !previousTips { tipAt = now.addingTimeInterval(data.tipMinutes*60) }
            if now >= tipAt! {
                let choices = data.notes.map(\.text) + data.clocks.map { $0.display(at:now) }
                let text = choices.isEmpty ? "One small step is enough to get started." : choices[tipIndex % choices.count]
                onEvent?(CompanionEvent(text:text,kind:.tip,priority:10,createdAt:now,key:"daily-tip")); tipIndex += 1
                tipAt = now.addingTimeInterval(max(60,data.tipMinutes*60))
            }
        } else { tipAt = nil }
        previousTips = data.tipsEnabled
        for item in data.extensions where item.enabled && item.isValid {
            if extensionAt[item.id] == nil { extensionAt[item.id] = now.addingTimeInterval(item.intervalMinutes*60) }
            if now >= extensionAt[item.id]! {
                onEvent?(CompanionEvent(text:item.messages[tipIndex % item.messages.count],kind:.tip,priority:10,createdAt:now,key:"extension-\(item.id)"))
                tipIndex += 1; extensionAt[item.id] = now.addingTimeInterval(item.intervalMinutes*60)
            }
        }
        evaluateRules(at:now,snapshot:snapshot)
        if data.alertsEnabled {
            if let value = snapshot.battery, value <= Int(data.batteryAlert), !snapshot.charging { alert("battery",text:"Battery \(value)% · A good time to plug in",at:now) }
            if let value = snapshot.cpu, Double(value) >= data.cpuAlert { alert("cpu",text:"CPU \(value)% · Your Mac is working hard",at:now) }
            if let value = snapshot.diskGB, Double(value) <= data.diskAlertGB { alert("disk",text:"Storage is getting low · \(value) GB free",at:now) }
        }
        pollConnections(at:now)
    }
    private func alert(_ key: String, text: String, at now: Date) {
        guard now.timeIntervalSince(lastAlert[key] ?? .distantPast) >= 1800 else { return }; lastAlert[key] = now
        onEvent?(CompanionEvent(text:text,kind:.alert,priority:70,createdAt:now,key:"alert-\(key)"))
    }
    private func evaluateRules(at now: Date, snapshot: SystemSnapshot = SystemSnapshot(), signal: CompanionRule.Trigger? = nil) {
        for index in data.rules.indices {
            let rule = data.rules[index]
            guard rule.threshold.isFinite else { continue }
            if data.profile.hidesCharacter && [.profile,.shortcut].contains(rule.action) { continue }
            let active: Bool
            switch rule.trigger {
            case .batteryBelow: active = snapshot.battery.map { Double($0) <= rule.threshold && !snapshot.charging } ?? false
            case .cpuAbove: active = snapshot.cpu.map { Double($0) >= rule.threshold } ?? false
            case .diskBelow: active = snapshot.diskGB.map { Double($0) <= rule.threshold } ?? false
            case .focusStarted, .focusComplete: active = signal == rule.trigger
            case .rain: active = signal == .rain
            case .location: active = signal == .location && (rule.conditionText?.isEmpty == false) && data.weather.city.localizedCaseInsensitiveContains(rule.conditionText!)
            case .hour: active = Calendar.current.component(.hour,from:now) == Int(rule.threshold) && Calendar.current.component(.minute,from:now) == 0
            }
            if data.rules[index].fireIfEligible(active:active,at:now) {
                if rule.action == .message { onEvent?(CompanionEvent(text:rule.value,kind:.rule,priority:65,createdAt:now,key:"rule-\(rule.id)")) }
                else if rule.action == .profile, let profile = CompanionProfile(rawValue:rule.value) { setProfile(profile,now:now) }
                else { onRuleAction?(rule) }
            }
        }
    }
    func refreshWeather() {
        guard data.weather.enabled, !weatherRequest else { return }; weatherRequest = true
        let configuration = data.weather; status = "Updating the forecast…"
        Task { @MainActor in
            defer { weatherRequest = false }
            do {
                let reading = try await weather.fetch(configuration)
                guard data.weather == configuration else { return }
                weatherReading = reading; status = "Forecast updated · MET Norway (CC BY 4.0)"
                if !reading.isStale(at:Date()) {
                    onEvent?(CompanionEvent(text:reading.summary,kind:.weather,priority:20,key:"weather"))
                    if configuration.rainAlerts, (reading.rainMM ?? 0) >= 0.1 { onEvent?(CompanionEvent(text:"\(reading.city) · Rain forecast in the next hour",kind:.weather,priority:55,key:"rain")); evaluateRules(at:Date(),signal:.rain) }
                    lastCity = configuration.city
                }
            } catch { status = error.localizedDescription }
        }
    }
    func findCity(_ city: String) {
        guard !busy else { return }; busy = true
        Task { @MainActor in
            defer { busy = false }
            do { let result = try await weather.findCity(city); data.weather.city = result.0; data.weather.latitude = result.1; data.weather.longitude = result.2; data.weather.usesLocation = false; weatherReading = nil; status = "City selected. Enable weather and refresh when ready." }
            catch { status = error.localizedDescription }
        }
    }
    func useCurrentCity() {
        guard !busy else { return }; busy = true
        weather.useCurrentLocation { [weak self] result in
            guard let self else { return }; busy = false
            switch result {
            case .success(let place):
                updateCurrentCity(place.0,latitude:place.1,longitude:place.2)
                status = "Current city selected. Precise coordinates are rounded before forecast requests."
            case .failure(let error): status = error.localizedDescription
            }
        }
    }
    func updateCurrentCity(_ city: String, latitude: Double, longitude: Double) {
        let changed = lastCity != city
        data.weather.city = city; data.weather.latitude = latitude; data.weather.longitude = longitude; data.weather.usesLocation = true
        weatherReading = nil; lastCity = city
        if changed { evaluateRules(at:Date(),signal:.location) }
    }
    func connectCalendar() {
        Task { @MainActor in
            do { data.calendarEnabled = try await integrations.connectCalendar(); calendarItems = await integrations.upcoming(at:Date()); status = data.calendarEnabled ? "Calendar connected · Read-only" : "Calendar permission was not granted." }
            catch { data.calendarEnabled = false; status = error.localizedDescription }
        }
    }
    func disconnectCalendar() { data.calendarEnabled = false; calendarItems = []; notifiedEvents.removeAll(); onCancelEvents?(.calendar) }
    @Published var playerVolumes: [String:Int] = [:]
    @Published var mediaControlBusy = false
    @Published var mediaControlStatus = ""
    func mediaEnabled(_ player: String) -> Bool { player == "Music" ? data.musicEnabled : player == "Spotify" && data.spotifyEnabled == true }
    func mediaCommand(_ player: String, _ command: MediaCommand) {
        guard !mediaControlBusy, mediaEnabled(player) else { return }
        let generation = mediaGeneration
        mediaControlBusy = true
        Task { @MainActor in
            defer { mediaControlBusy = false }
            do {
                let result = try await integrations.controlMedia(player:player,command:command,allowed:{ [weak self] in self?.mediaGeneration == generation && self?.mediaEnabled(player) == true })
                guard generation == mediaGeneration else { return }
                if let result { playerVolumes[player] = min(100,max(0,result)) }
                mediaControlStatus = "\(player) updated."
                switch command {
                case .playPause, .next, .previous:
                    mediaGeneration += 1; mediaTask?.cancel(); musicRequest = false; musicAt = nil
                    refreshMedia()
                default: break
                }
            } catch { if generation == mediaGeneration { mediaControlStatus = error.localizedDescription } }
        }
    }
    func disconnectMusic() { data.musicEnabled = false; resetMedia() }
    func disconnectSpotify() { data.spotifyEnabled = false; resetMedia() }
    private func resetMedia() { playerVolumes = [:]; mediaControlStatus = ""; mediaGeneration += 1; mediaTask?.cancel(); musicRequest = false; track = nil; playingMedia = nil; lastTrack = nil; musicAt = nil; onCancelEvents?(.music) }
    func connectSpotify() { data.spotifyEnabled = true; resetMedia(); refreshMedia() }
    func connectMusic() { data.musicEnabled = true; resetMedia(); refreshMedia() }
    private func refreshMedia(announceAt now: Date? = nil) {
        guard !musicRequest, data.musicEnabled || data.spotifyEnabled == true else { return }
        let generation = mediaGeneration
        let music = data.musicEnabled, spotify = data.spotifyEnabled == true
        musicRequest = true
        musicAt = (now ?? Date()).addingTimeInterval(5)
        mediaTask = Task { @MainActor in
            defer { if generation == mediaGeneration { musicRequest = false } }
            guard generation == mediaGeneration, !Task.isCancelled else { return }
            do {
                let value = try await integrations.readPlayingMedia(includeMusic:music,includeSpotify:spotify)
                guard generation == mediaGeneration, !Task.isCancelled,
                      data.musicEnabled == music, (data.spotifyEnabled == true) == spotify else { return }
                playingMedia = value; track = value?.balloonText
                if let now, let value, value.isPlaying, value.balloonText != lastTrack {
                    lastTrack = value.balloonText
                    onEvent?(CompanionEvent(text:value.balloonText,kind:.music,priority:10,createdAt:now,key:"music",reaction:.play))
                }
                if value == nil { lastTrack = nil }
                if now == nil { status = value == nil ? "Play something in a connected Music or Spotify app." : "Media connected." }
            } catch {
                if generation == mediaGeneration && !Task.isCancelled {
                    playingMedia = nil; track = nil; lastTrack = nil
                    status = error.localizedDescription
                }
            }
        }
    }
    func chooseDownloads() {
        let picker = NSOpenPanel(); picker.canChooseFiles = false; picker.canChooseDirectories = true; picker.message = "Monitor only this folder for .download, .crdownload, .part transfers. No files are changed."
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do { data.downloadFolder = try url.bookmarkData(options:[.withSecurityScope],includingResourceValuesForKeys:nil,relativeTo:nil); downloadsAt = nil; status = "Watching \(url.lastPathComponent). Existing files do not produce completion alerts." }
        catch { status = error.localizedDescription }
    }
    private func pollConnections(at now: Date) {
        if data.weather.enabled, !weatherRequest, now >= (weatherAt ?? .distantPast) { weatherAt = now.addingTimeInterval(max(1800,data.weather.intervalMinutes*60)); refreshWeather() }
        if data.calendarEnabled, !calendarRequest, now >= (calendarAt ?? .distantPast) {
            calendarAt = now.addingTimeInterval(30); calendarRequest = true
            Task { @MainActor in
                defer { calendarRequest = false }
                let items = await integrations.upcoming(at:now)
                guard data.calendarEnabled else { return }
                calendarItems = items
                for item in items where !item.allDay && item.start >= now && item.start.timeIntervalSince(now) <= data.calendarLeadMinutes*60 && !notifiedEvents.contains(item.id) {
                    notifiedEvents.insert(item.id)
                    var event = CompanionEvent(text:"Next · \(item.title) · \(item.start.formatted(date:.omitted,time:.shortened))",kind:.calendar,priority:80,createdAt:now,key:"calendar-\(item.id)",link:item.meetingURL)
                    event.validUntil = item.start.addingTimeInterval(60)
                    onEvent?(event)
                }
                notifiedEvents.formIntersection(Set(items.map(\.id)))
            }
        }
        if (data.musicEnabled || data.spotifyEnabled == true), !musicRequest, now >= (musicAt ?? .distantPast) {
            refreshMedia(announceAt:now)
        }
        if let bookmark = data.downloadFolder, !downloadRequest, now >= (downloadsAt ?? .distantPast) {
            downloadsAt = now.addingTimeInterval(3); downloadRequest = true
            Task { @MainActor in
                defer { downloadRequest = false }
                let result = await integrations.inspectDownloads(bookmark:bookmark)
                guard data.downloadFolder == bookmark else { return }
                activeDownloads = result.active
                for name in result.completed { onEvent?(CompanionEvent(text:"Download complete · \(name)",kind:.download,priority:65,createdAt:now,key:"download-\(name)",reaction:.play)) }
            }
        }
    }

    func importExtension() {
        let picker = NSOpenPanel(); picker.allowedContentTypes = [.json]; picker.message = "Import a local message pack. JSON data only; no executable scripts."
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            guard let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 64000 else { throw CocoaError(.fileReadTooLarge) }
            let item = try JSONDecoder().decode(CompanionExtension.self,from:Data(contentsOf:url))
            guard item.isValid, data.extensions.count < 30, !data.extensions.contains(where: { $0.id == item.id }) else { status = "Invalid, duplicate or oversized message pack."; return }
            data.extensions.append(item)
        } catch { status = error.localizedDescription }
    }
    func importNotes() {
        let picker = NSOpenPanel(); picker.allowedContentTypes = [.plainText]; picker.message = "Import UTF-8 notes or vocabulary, one entry per line (up to 100)."
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            guard let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 64000 else { throw CocoaError(.fileReadTooLarge) }
            let text = try String(contentsOf:url,encoding:.utf8)
            for line in text.components(separatedBy:.newlines).prefix(100) { addNote(line) }
        } catch { status = error.localizedDescription }
    }
    private func save() {
        do { try FileManager.default.createDirectory(at:storage.deletingLastPathComponent(),withIntermediateDirectories:true); try JSONEncoder().encode(data).write(to:storage,options:.atomic) }
        catch { status = "Could not save daily tools: \(error.localizedDescription)" }
    }
}
