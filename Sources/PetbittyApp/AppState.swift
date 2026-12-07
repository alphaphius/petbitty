import AppKit
import Combine
import UniformTypeIdentifiers
import QuartzCore
import PetbittyCore

struct BalloonContent: Identifiable {
    let id = UUID()
    var text: String
    var image: NSImage?
    var expires: Date
    var link: URL? = nil
    var kind: CompanionEventKind = .system
}

@MainActor final class AppState: ObservableObject {
    @Published var preferences: Preferences { didSet { save(); resetSchedulesIfNeeded(old: oldValue) } }
    @Published private(set) var runtime: PetRuntime
    @Published private(set) var action: AnimationName = .idle
    @Published private(set) var frameIndex = 0
    @Published private(set) var poseVersion = 0
    @Published private(set) var balloon: BalloonContent?
    @Published private(set) var snapshot = SystemSnapshot()
    private(set) var measurementHistory = MeasurementHistory()
    @Published var error: String?
    @Published var updateStatus = ""
    @Published var checkingUpdate = false
    @Published var updateURL: URL?
    @Published var modelRevision = 0
    let sprites: SpriteStore
    let tools = CompanionStore()
    let shelf = FileShelf()
    let fileTools = FileToolsStore()
    let audioMixer = SystemAudioMixer()
    let captures = CaptureStore()
    @Published var walkGuidesVisible = false
    var showCapture:(()->Void)?
    @Published var dashboardOpen = false
    @Published var dashboardTab = 0
    @Published var dropTargetActive = false
    var shelfHoverActive = false
    var shelfDragActive = false
    private var carryScale: CGFloat = 1
    var showShelf: (() -> Void)?
    private var balloonQueue = CompanionBalloonQueue()
    private var displayedEvent: CompanionEvent?
    private var interactionUntil: Date?
    var showSettings: (() -> Void)?
    var onTick: (() -> Void)?
    private(set) var walker = SmoothEdgeWalker(progress: 0.25)
    private var director: ActionDirector
    private let monitor = SystemMonitor()
    private var systemSchedule: BalloonSchedule
    private var photoSchedule: BalloonSchedule
    private var timers: [Timer] = []
    private var displayLink: CADisplayLink?
    private var driver: PetDisplayDriver?
    private var screenObserver: NSObjectProtocol?
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var behaviorAt = 0.0
    private var photoIndex = 0
    private var messageIndex = 0
    private var modeBeforePause: PetMode = .walk
    private var turnOrigin = 1.0

    init() throws {
        sprites = try SpriteStore()
        var prefs = (try? JSONDecoder().decode(Preferences.self, from: Data(contentsOf: AppFiles.settings))) ?? Preferences()
        prefs.normalize()
        if let until = prefs.hideUntil, until <= Date() { prefs.hideUntil = nil }
        if !sprites.entries.contains(where: { $0.id == prefs.character }) { prefs.character = sprites.defaultID }
        director = ActionDirector(pack: sprites.entries.first(where: { $0.id == prefs.character })!.pack)
        preferences = prefs
        var initialRuntime = PetRuntime(mode: prefs.mode)
        let now = Date().timeIntervalSince1970
        if let until = prefs.hideUntil, until.timeIntervalSince1970 > now {
            initialRuntime.hide(for: until.timeIntervalSince1970 - now, now: now)
        }
        runtime = initialRuntime
        systemSchedule = BalloonSchedule(interval: prefs.balloonMinutes * 60, duration: prefs.balloonSeconds, now: now)
        photoSchedule = BalloonSchedule(interval: prefs.photoMinutes * 60, duration: prefs.photoSeconds, now: now)
        snapshot = monitor.read(includeBatteryTemperature: prefs.isEnabled(.batteryTemperature))
        measurementHistory.append(snapshot)
        behaviorAt = now + 12
        sprites.prepare(prefs.character)
        tools.onEvent = { [weak self] event in self?.enqueue(event) }
        tools.onCancelEvents = { [weak self] kind in
            self?.balloonQueue.remove(kind:kind)
            if self?.balloon?.kind == kind { self?.balloon = nil; self?.displayedEvent = nil }
        }
        tools.onRuleAction = { [weak self] rule in
            guard let self else { return }
            if rule.action == .shortcut { tools.execute(CompanionQuickAction(title:"Rule shortcut",kind:.shortcut,value:rule.value)) }
            if rule.action == .photo, preferences.photos.contains(rule.value) { enqueue(CompanionEvent(text:preferences.photoMessage,kind:.photo,priority:65,key:"rule-\(rule.id)",photo:rule.value)) }
        }
    }

    func start() {
        guard displayLink == nil else { return }
        let driver = PetDisplayDriver(state: self)
        self.driver = driver
        restartDisplayLink()
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in if self?.displayLink != nil { self?.restartDisplayLink() } }
        }
        lastTick = ProcessInfo.processInfo.systemUptime
        let system = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let snapshot = self.monitor.read(includeBatteryTemperature: self.preferences.isEnabled(.batteryTemperature))
                self.measurementHistory.append(snapshot)
                self.snapshot = snapshot
            }
        }
        RunLoop.main.add(system, forMode: .common)
        timers = [system]
        if preferences.checkUpdatesOnLaunch { Task { await checkForUpdates() } }
    }

    private func restartDisplayLink() {
        guard let driver else { return }
        displayLink?.invalidate()
        let link = selectedScreen.displayLink(target: driver, selector: #selector(PetDisplayDriver.step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        audioMixer.stop()
        captures.cleanup()
        displayLink?.invalidate(); displayLink = nil; driver = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }; screenObserver = nil
        timers.forEach { $0.invalidate() }; timers = []; save()
    }
    var walkingCanvasRange:ClosedRange<CGFloat> { WalkAreaGeometry.canvasRange(screen:selectedScreen.visibleFrame,size:desktopSize,footprint:idleFootprint,options:preferences.displayOptions ?? DisplayOptions()) }
    var walkingTravel:CGFloat { walkingCanvasRange.upperBound-walkingCanvasRange.lowerBound }
    var selectedPack: SpritePack { sprites.entries.first(where: { $0.id == preferences.character })!.pack }
    var isTransitioning: Bool { director.isTransitioning }
    private var turningClip: SpriteClip? {
        walker.turnProgress != nil && !director.isTransitioning && action == .walk ? selectedPack.transition(from: .walk, to: .walk) : nil
    }
    var presentationClip: SpriteClip { turningClip ?? director.clip }
    var usesTransitionAtlas: Bool { turningClip != nil ? selectedPack.transitionImage != nil : director.usesTransitionAtlas }
    var presentationMirror: Bool {
        if turningClip != nil, let progress = walker.turnProgress {
            let opposite = selectedPack.turnFrame(at: progress)?.oppositeFacing ?? false
            return (turnOrigin < 0) != opposite
        }
        let directional = action == .walk || director.transitionTo == .walk || selectedPack.id == "pebble" || selectedPack.walkCycleDistance != nil
        let mirror = directional && walker.direction < 0
        return mirror != (selectedPack.defaultFacingLeft == true)
    }
    var presentationScaleX: Double {
        guard turningClip == nil, let progress = walker.turnProgress else { return 1 }
        return max(0.12, abs(cos(progress * .pi)))
    }
    var poseKey: String { "\(preferences.character)/\(presentationClip.row)/\(frameIndex)/\(usesTransitionAtlas)/\(presentationMirror)/\(Int(presentationScaleX * 100))" }
    var currentImage: NSImage? { sprites.frame(preferences.character, clip: presentationClip, index: frameIndex, transition: usesTransitionAtlas) }
    var currentVisibleBounds: CGRect { sprites.visibleBounds(preferences.character, clip: presentationClip, index: frameIndex, transition: usesTransitionAtlas) }
    var isVisible: Bool { runtime.mode != .hidden && !tools.effectiveProfile.hidesCharacter }
    var interactionActive: Bool { dashboardOpen || dropTargetActive || shelfHoverActive || shelfDragActive || interactionUntil.map { Date() < $0 } == true }

    func interact(_ action: AnimationName, text: String) {
        interactionUntil = Date().addingTimeInterval(5)
        requestAction(action)
        enqueue(CompanionEvent(text:text,kind:.interaction,priority:100,manual:true))
    }

    func openDashboard() {
        guard isVisible else { return }
        dismissBalloon(); dashboardOpen = true
        walker = SmoothEdgeWalker(progress:walker.progress,direction:walker.direction)
        requestAction(.idle); onTick?()
    }
    func closeDashboard() { dashboardOpen = false; if runtime.mode == .walk { requestAction(.walk) }; onTick?() }
    func receiveFiles(_ urls: [URL]) -> Bool {
        do {
            try shelf.add(urls)
            dropTargetActive = false
            dismissBalloon()
            requestAction(.idle)
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    var isQuiet: Bool {
        preferences.quietEnabled && QuietHours.contains(hour: Calendar.current.component(.hour, from: Date()), start: preferences.quietStart, end: preferences.quietEnd)
    }

    func setMode(_ mode: PetMode) {
        if mode == .paused {
            if runtime.mode != .paused && runtime.mode != .hidden { modeBeforePause = runtime.mode }
            runtime.setMode(.paused)
            preferences.mode = .paused
            preferences.hideUntil = nil
            balloon = nil
            onTick?()
            return
        }
        runtime.setMode(mode)
        if mode != .hidden { preferences.mode = mode }
        preferences.hideUntil = nil
        balloon = nil
        let reduced = preferences.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        requestAction(mode == .walk && !reduced ? .walk : .idle)
        behaviorAt = Date().timeIntervalSince1970 + 12
        onTick?()
    }

    func resumeAnimation() {
        guard runtime.mode == .paused else { return }
        runtime.setMode(modeBeforePause)
        preferences.mode = modeBeforePause
        lastTick = ProcessInfo.processInfo.systemUptime
        onTick?()
    }

    func requestAction(_ target: AnimationName) {
        if target == director.action && !director.isTransitioning { director.cancelPendingRequest() }
        else { director.request(target) }
        behaviorAt = Date().timeIntervalSince1970 + (target == .sleep ? 30 : target == .walk ? 18 : 10)
    }

    func hide(minutes: Double) {
        runtime.hide(for: minutes * 60, now: Date().timeIntervalSince1970)
        preferences.hideUntil = Date().addingTimeInterval(minutes * 60)
        balloon = nil
        onTick?()
    }

    func showNow() { setMode(preferences.mode) }
    func resetPosition() {
        walker = SmoothEdgeWalker(progress: 0.25)
        alignToScreenBottom()
    }

    func alignToScreenBottom() {
        preferences.characterPosition = CharacterPosition(reference: .screen, offset: 0)
        onTick?()
    }

    var desktopSize: CGFloat { min(preferences.size * carryScale, selectedScreen.visibleFrame.width, selectedScreen.visibleFrame.height) }

    // One stable idle footprint compensates for transparent image padding
    // without cancelling intentional lifts or jumps in other animation poses.
    var idleFootprint: CGRect {
        guard let image = sprites.frame(preferences.character), image.size.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let bounds = sprites.envelopeBounds(preferences.character, clip: selectedPack.clip(for: .idle), transition: false)
        return CGRect(x: bounds.minX / image.size.width, y: bounds.minY / image.size.height,
                      width: bounds.width / image.size.width, height: bounds.height / image.size.height)
    }

    var verticalOffsetRange: ClosedRange<Double> {
        DesktopGeometry.offsetRange(reference: preferences.characterPosition.reference,
                                    screen: selectedScreen.frame, visible: selectedScreen.visibleFrame,
                                    size: desktopSize, groundInset: idleFootprint.minY * desktopSize,
                                    bodyHeight: idleFootprint.height * desktopSize)
    }

    var verticalOffset: Double {
        get { min(verticalOffsetRange.upperBound, max(verticalOffsetRange.lowerBound, preferences.characterPosition.offset)) }
        set {
            var position = preferences.characterPosition
            position.offset = newValue.isFinite ? min(verticalOffsetRange.upperBound, max(verticalOffsetRange.lowerBound, newValue)) : 0
            preferences.characterPosition = position
            onTick?()
        }
    }

    var bottomReference: BottomReference {
        get { preferences.characterPosition.reference }
        set {
            var position = preferences.characterPosition
            position.reference = newValue
            preferences.characterPosition = position
            onTick?()
        }
    }

    fileprivate func tick() {
        let uptime = ProcessInfo.processInfo.systemUptime
        let elapsed = min(1, max(0, uptime - lastTick))
        lastTick = uptime
        let carryTarget: CGFloat = shelf.entries.isEmpty && !dropTargetActive ? 1 : 1.12
        if preferences.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { carryScale = carryTarget }
        else if abs(carryTarget-carryScale) < 0.0005 { carryScale = carryTarget }
        else { carryScale += (carryTarget - carryScale) * min(1, elapsed * 10) }

        let now = Date().timeIntervalSince1970
        if runtime.mode == .hidden, let deadline = runtime.hiddenUntil, now >= deadline {
            runtime.tick(now: now)
            preferences.hideUntil = nil
        }
        tools.tick(at:Date(),snapshot:snapshot)
        if isVisible && runtime.mode != .paused {
            let previousPose = poseKey
            let reduced = preferences.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            if now >= behaviorAt {
                let choices: [AnimationName] = runtime.mode == .walk ? [.walk, .walk, .idle, .groom, .sleep, .stretch, .play, .eat] : [.idle, .idle, .groom, .sleep, .eat]
                let pack = selectedPack
                let options = pack.walkCycleDistance == nil ? choices : choices.filter {
                    pack.actions[$0.rawValue] != nil || pack.clips?[$0.rawValue] != nil
                }
                let next = reduced || interactionActive || tools.effectiveProfile == .focus ? AnimationName.idle : options.randomElement() ?? .idle
                requestAction(next)
                behaviorAt = now + (next == .walk ? Double.random(in: 12...25) : next == .sleep ? Double.random(in: 20...40) : Double.random(in: 7...15))
            }
            if reduced {
                if director.action != .idle || director.isTransitioning { director.reset(pack: selectedPack, action: .idle) }
                director.cancelPendingRequest()
            }
            if (tools.effectiveProfile == .focus || dropTargetActive || shelfHoverActive || shelfDragActive || dashboardOpen), director.action == .walk { requestAction(.idle) }
            let speed = preferences.speed * (selectedPack.speedMultiplier ?? 1) * (tools.effectiveProfile == .relax ? 0.6 : 1)
            let previousProgress = walker.progress
            let previousTurn = walker.turnProgress
            let previousDirection = walker.direction
            let turnDuration = selectedPack.transition(from: .walk, to: .walk)?.durations.reduce(0, +) ?? 0.35
            if !dashboardOpen { walker.advance(elapsed: elapsed, targetSpeed: speed, travel: max(1, walkingTravel),
                           walking: walkingTravel > 0 && action == .walk && !director.isTransitioning && runtime.mode == .walk && !reduced && !interactionActive && tools.effectiveProfile != .focus, turnDuration: turnDuration) }
            if previousTurn == nil && walker.turnProgress != nil { turnOrigin = previousDirection }
            if walker.turnProgress == nil {
                let rate = director.action == .walk && !director.isTransitioning
                    ? selectedPack.walkPlaybackRate(
                        distance: selectedPack.walkCycleDistance == nil ? abs(walker.velocity) * elapsed : abs(walker.progress - previousProgress) * walkingTravel,
                        elapsed: elapsed, displaySize: desktopSize, finishingCycle: director.requestedAction != nil
                    )
                    : reduced ? 0.55 : 1
                director.advance(by: elapsed, rate: rate)
            }
            if action != director.action { action = director.action }
            let nextFrame: Int
            if turningClip != nil, let progress = walker.turnProgress, let pose = selectedPack.turnFrame(at: progress) {
                nextFrame = pose.index
            } else {
                nextFrame = director.frameIndex
            }
            if frameIndex != nextFrame { frameIndex = nextFrame }
            if previousPose != poseKey { poseVersion &+= 1 }
        }
        if let content = balloon, content.expires <= Date() { balloon = nil }
        let allowed = isVisible && runtime.mode != .paused && !isQuiet && balloon == nil && !interactionActive && !tools.effectiveProfile.silencesRoutine
        if photoSchedule.poll(now: now, allowed: allowed && preferences.photosEnabled && !preferences.photos.isEmpty) {
            showPhoto(manual:false)
        }
        if systemSchedule.poll(now: now, allowed: allowed && balloon == nil && preferences.systemBalloons) {
            showSystemBalloon(manual:false)
        }
        dispatchBalloon()
        onTick?()
    }

    var selectedScreen: NSScreen {
        NSScreen.screens.first(where: { screenID($0) == preferences.displayID }) ?? NSScreen.screens.first!
    }
    func screenID(_ screen: NSScreen) -> String { String(describing: screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] ?? "primary") }

    func showSystemBalloon() { showSystemBalloon(manual:true) }

    func showSystemBalloon(manual: Bool) {
        let messages = snapshot.messages(preferences: preferences)
        guard !messages.isEmpty else { return }
        let text = messages[messageIndex % messages.count]
        messageIndex += 1
        enqueue(CompanionEvent(text:text,kind:.system,priority:manual ? 100 : 20,duration:preferences.balloonSeconds,manual:manual))
    }

    func showPhoto() { showPhoto(manual:true) }

    func showPhoto(manual: Bool) {
        guard !preferences.photos.isEmpty else { return }
        let name = preferences.photos[photoIndex % preferences.photos.count]
        photoIndex += 1
        guard NSImage(contentsOf: AppFiles.photos.appendingPathComponent(name)) != nil else { return }
        enqueue(CompanionEvent(text:preferences.photoMessage,kind:.photo,priority:manual ? 100 : 20,duration:preferences.photoSeconds,photo:name,manual:manual))
    }

    func enqueue(_ input: CompanionEvent) {
        var event = input
        if !event.manual, let priority = tools.data.priorityOverrides?[event.kind.rawValue] { event.priority = min(90,max(10,priority)) }
        if event.kind != .system && event.kind != .photo { event.duration = preferences.balloonSeconds }
        if event.manual { balloon = nil }
        balloonQueue.enqueue(event)
        dispatchBalloon()
        onTick?()
    }

    private func dispatchBalloon() {
        if let displayedEvent, !eventSourceAllowed(displayedEvent) { balloon = nil }
        if balloon == nil { displayedEvent = nil }
        guard balloon == nil else { return }
        balloonQueue.remove { !eventSourceAllowed($0) }
        let allowed = isVisible && runtime.mode != .paused && !isQuiet && !dropTargetActive && !shelfHoverActive && !shelfDragActive && !dashboardOpen
        guard let event = balloonQueue.next(at:Date(),allowed:allowed,routineAllowed:!tools.effectiveProfile.silencesRoutine && !interactionActive,maximumPerHour:tools.data.maximumBalloonsPerHour) else { return }
        var image: NSImage?
        if let filename = event.photo, preferences.photos.contains(filename) { image = NSImage(contentsOf:AppFiles.photos.appendingPathComponent(filename)) }
        balloon = BalloonContent(text:event.text,image:image,expires:Date().addingTimeInterval(event.duration),link:event.link,kind:event.kind)
        displayedEvent = event
        if let reaction = event.reaction, runtime.mode != .paused, !preferences.reduceMotion, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            interactionUntil = Date().addingTimeInterval(min(3,event.duration))
            requestAction(reaction)
        }
    }

    private func eventSourceAllowed(_ event: CompanionEvent) -> Bool {
        if event.manual { return true }
        if event.key.hasPrefix("rule-"), !tools.data.rules.contains(where:{ "rule-\($0.id)" == event.key && $0.enabled }) { return false }
        switch event.kind {
        case .calendar: return tools.data.calendarEnabled
        case .music: return tools.data.musicEnabled || tools.data.spotifyEnabled == true
        case .weather: return tools.data.weather.enabled
        case .download: return tools.data.downloadFolder != nil
        case .wellness: return tools.data.wellnessEnabled
        case .system: return preferences.systemBalloons && (preferences.battery || preferences.cpu || preferences.memory || preferences.disk || ExtraMetric.allCases.contains(where:preferences.isEnabled))
        case .photo: return preferences.photosEnabled && event.photo.map { preferences.photos.contains($0) } == true
        case .tip:
            if event.key.hasPrefix("extension-") { return tools.data.extensions.contains { "extension-\($0.id)" == event.key && $0.enabled } }
            return tools.data.tipsEnabled
        case .reminder: return tools.data.reminders.contains { "reminder-\($0.id)" == event.key && ($0.enabled || $0.repeatSeconds == nil) }
        default: return true
        }
    }

    func dismissBalloon() { balloon = nil }

    func importPhotos() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.png, .jpeg, .heic, .webP, .tiff]
        picker.allowsMultipleSelection = true
        picker.message = "Choose photos to keep in Petbitty on this Mac."
        guard picker.runModal() == .OK else { return }
        do { try addPhotos(from: picker.urls) } catch { self.error = error.localizedDescription }
    }

    func addPhotos(from urls: [URL]) throws {
        try FileManager.default.createDirectory(at: AppFiles.photos, withIntermediateDirectories: true)
        for url in urls {
            let raw = try SpriteStore.readImage(url)
            let ratio = min(1, 600.0 / Double(max(raw.width, raw.height)))
            let width = max(1, Int(Double(raw.width) * ratio))
            let height = max(1, Int(Double(raw.height) * ratio))
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw PackError.invalidImage }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            NSImage(cgImage: raw, size: NSSize(width: raw.width, height: raw.height))
                .draw(in: NSRect(x: 0, y: 0, width: width, height: height))
            NSGraphicsContext.restoreGraphicsState()
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw PackError.invalidImage }
            let name = UUID().uuidString + ".png"
            try png.write(to: AppFiles.photos.appendingPathComponent(name), options: .atomic)
            preferences.photos.append(name)
        }
    }

    func removePhoto(_ name: String) {
        do {
            try FileManager.default.removeItem(at: AppFiles.photos.appendingPathComponent(name))
            preferences.photos.removeAll { $0 == name }
            balloon = nil
        } catch { self.error = error.localizedDescription }
    }

    func importCharacter() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.message = "Choose a character folder containing manifest.json and its sprite image."
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        do {
            preferences.character = try sprites.importPack(from: folder)
            modelRevision += 1
        } catch { self.error = error.localizedDescription }
    }

    func removeCharacter(_ id: String) {
        do {
            try sprites.removePack(id)
            if preferences.character == id { preferences.character = sprites.defaultID }
            modelRevision += 1
        } catch { self.error = error.localizedDescription }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: AppFiles.root, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(preferences).write(to: AppFiles.settings, options: .atomic)
        } catch { self.error = "Could not save settings: \(error.localizedDescription)" }
    }

    private func resetSchedulesIfNeeded(old: Preferences) {
        let now = Date().timeIntervalSince1970
        if old.balloonMinutes != preferences.balloonMinutes || old.balloonSeconds != preferences.balloonSeconds || old.systemBalloons != preferences.systemBalloons {
            systemSchedule = BalloonSchedule(interval: preferences.balloonMinutes * 60, duration: preferences.balloonSeconds, now: now)
        }
        if old.photoMinutes != preferences.photoMinutes || old.photoSeconds != preferences.photoSeconds || old.photosEnabled != preferences.photosEnabled {
            photoSchedule = BalloonSchedule(interval: preferences.photoMinutes * 60, duration: preferences.photoSeconds, now: now)
        }
        if old.character != preferences.character {
            sprites.prepare(preferences.character)
            director.reset(pack: selectedPack)
            action = director.action
            frameIndex = director.frameIndex
            walker = SmoothEdgeWalker(progress: walker.progress, direction: walker.direction)
            behaviorAt = now + 6
            poseVersion &+= 1
        }
    }
}

@MainActor private final class PetDisplayDriver: NSObject {
    weak var state: AppState?
    init(state: AppState) { self.state = state }
    @objc func step(_ link: CADisplayLink) { state?.tick() }
}
