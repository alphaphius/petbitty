import AppKit
import PetbittyCore

@main struct AppChecks {
    @MainActor static func main() {
        do { try run() } catch { print("FAIL: \(error.localizedDescription)"); exit(1) }
    }
    @MainActor private static func run() throws {
        _ = NSApplication.shared
        let dataRoot = AppFiles.root
        guard ProcessInfo.processInfo.environment["PETBITTY_DATA_DIR"] != nil else { print("FAIL: Checks require isolated data"); exit(1) }
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) {
            guard condition() else { print("FAIL: \(name)"); exit(1) }
            count += 1
            print("PASS: \(name)")
        }
        if CommandLine.arguments.contains("--verify-failure-reporting") { check(false, "Requested failure is reported without a crash") }
        var prefs = Preferences()
        prefs.size = .nan
        prefs.opacity = -.infinity
        prefs.photos = ["ok.png", "../outside.png", "/absolute.png"]
        prefs.normalize()
        check(prefs.size == 140 && prefs.opacity == 1 && prefs.photos == ["ok.png"], "Normalize unsafe saved preferences")
        var positionJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences())) as! [String: Any]
        positionJSON["positions"] = ["somjeed": ["reference": "screen", "offset": -12.0], "mochi": ["reference": "dock", "offset": 180.0]]
        let positioned = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: positionJSON))
        let savedPositions = try JSONSerialization.jsonObject(with: JSONEncoder().encode(positioned)) as! [String: Any]
        check((savedPositions["positions"] as? [String: [String: Any]])?["somjeed"]?["offset"] as? Double == -12, "Signed per-character positions survive saving without losing settings")
        var legacyJSON = positionJSON
        legacyJSON.removeValue(forKey: "positions")
        legacyJSON["edgeOffset"] = 37.0
        legacyJSON["opacity"] = 0.6
        let legacy = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: legacyJSON))
        check(legacy.characterPosition == CharacterPosition(reference: .dock, offset: 37) && legacy.opacity == 0.6, "Old preferences retain Dock distance and other settings")
        var separate = positioned
        separate.character = "mochi"
        check(separate.characterPosition == CharacterPosition(reference: .dock, offset: 180), "Switching characters restores that character's position")
        separate.characterPosition = CharacterPosition(reference: .screen, offset: 250)
        separate.character = "somjeed"
        check(separate.characterPosition.offset == -12, "Editing one character leaves the other's position intact")
        separate.characterPosition = CharacterPosition(reference: .screen, offset: .nan)
        check(separate.characterPosition.offset == 0, "Invalid vertical input is made finite before saving")
        var timing = Preferences()
        timing.balloonMinutes = 10.0 / 60
        timing.balloonSeconds = 1
        var savedTiming = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(timing))
        savedTiming.normalize()
        check(abs(savedTiming.balloonMinutes * 60 - 10) < 0.001 && savedTiming.balloonSeconds == 1, "Second-based balloon interval and duration survive saving and normalization")
        timing.systemBalloonIntervalSeconds = 7200
        check(timing.balloonMinutes == 120, "Hour-based intervals retain the existing preference format")
        timing.systemBalloonIntervalSeconds = 0
        check(timing.systemBalloonIntervalSeconds == 1, "Interval is bounded to at least one second")
        timing.systemBalloonIntervalSeconds = 999999
        check(timing.systemBalloonIntervalSeconds == 86400, "Interval is bounded to 24 hours")
        let state = try AppState()
        state.setMode(.walk)
        let poseBeforePause = state.action
        state.setMode(.paused)
        check(state.action == poseBeforePause, "Pause freezes the current action")
        state.setMode(.stay)
        state.setMode(.paused)
        state.resumeAnimation()
        check(state.runtime.mode == .stay, "Resume restores stay mode")
        check(state.sprites.entries.count == 53 && state.sprites.entries.contains(where: { $0.id == "dolphin" }), "Load all 53 bundled characters including Dolphin")
        for entry in state.sprites.entries {
            for action in AnimationName.allCases {
                let frames = state.sprites.frames(entry.id, action: action)
                check(frames.count == entry.pack.columns && frames.allSatisfy { $0.size.width > 0 && $0.size.height > 0 }, "\(entry.id) \(action.rawValue) has all grid frames")
                for image in frames {
                    var rect = CGRect(origin: .zero, size: image.size)
                    let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
                    let bitmap = NSBitmapImageRep(cgImage: cg)
                    let borderClear = (0..<bitmap.pixelsWide).allSatisfy { x in
                        (bitmap.colorAt(x: x, y: 0)?.alphaComponent ?? 1) < 0.05 && (bitmap.colorAt(x: x, y: bitmap.pixelsHigh - 1)?.alphaComponent ?? 1) < 0.05
                    }
                    check(borderClear, "\(entry.id) \(action.rawValue) frame has clear border")
                }
            }
            if entry.id.hasPrefix("cartoon-") {
                check(entry.pack.walkCycleDistance != nil && entry.pack.clip(for: .walk).frames.count >= 4,
                      "\(entry.id) has a distance-based four-or-more-pose walk")
                check(entry.pack.turnFrame(at: 0.5)?.oppositeFacing == false
                      && entry.pack.turnFrame(at: 0.95)?.oppositeFacing == true,
                      "\(entry.id) uses a drawn turn midpoint and exits facing the other way")
                check(entry.pack.transition(from: .walk, to: .idle) != nil
                      && entry.pack.transition(from: .idle, to: .sleep) != nil
                      && entry.pack.transition(from: .sleep, to: .idle) != nil,
                      "\(entry.id) has seated and sleep transitions")
                for action in [AnimationName.walk, .idle, .sleep] {
                    let clip = entry.pack.clip(for: action)
                    for index in clip.frames {
                        let image = state.sprites.frames(entry.id, action: action)[index]
                        let bounds = SpriteGeometry.visibleBounds(of: image)
                        check(bounds.width > 10 && bounds.height > 10 && bounds.minX > 0 && bounds.minY > 0
                            && bounds.maxX < image.size.width && bounds.maxY < image.size.height,
                            "\(entry.id) \(action.rawValue) pose \(index) fits its transparent canvas")
                    }
                }
            }
            for (key, clip) in entry.pack.transitions ?? [:] {
                let frames = state.sprites.frames(entry.id, row: clip.row, transition: entry.pack.transitionImage != nil)
                check(frames.count == entry.pack.columns, "\(entry.id) \(key) transition has every source frame")
                for index in clip.frames {
                    let bounds = SpriteGeometry.visibleBounds(of: frames[index])
                    check(bounds.width > 10 && bounds.height > 10 && bounds.minX > 0 && bounds.minY > 0 && bounds.maxX < frames[index].size.width && bounds.maxY < frames[index].size.height, "\(entry.id) \(key) frame is visible with clear margins")
                }
            }
        }
        if CommandLine.arguments.contains("--motion-runtime") {
            state.preferences.character = "cartoon-siamese"
            state.preferences.reduceMotion = false
            state.setMode(.walk)
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                var walkFrames = Set<Int>()
                var moved = false
                let start = state.walker.progress
                state.onTick = {
                    if state.action == .walk && !state.isTransitioning { walkFrames.insert(state.frameIndex) }
                    if abs(state.walker.progress - start) > 0.005 { moved = true }
                }
                state.start()
                RunLoop.main.run(until: Date().addingTimeInterval(3))
                check(moved && walkFrames.count == 5, "Production display link moves the companion and displays all five walk poses")
                state.setMode(.stay)
                RunLoop.main.run(until: Date().addingTimeInterval(2))
                check(state.action == .idle && !state.isTransitioning, "Production display link completes its settling clip")
                state.requestAction(.sleep)
                RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                check(state.action == .sleep && !state.isTransitioning, "Production display link reaches sleep")
                state.requestAction(.idle)
                RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                check(state.action == .idle && !state.isTransitioning, "Production display link wakes and sits")
                state.stop()
                state.onTick = nil
            } else {
                print("SKIP: macOS Reduce Motion is enabled")
            }
        }
        let dolphinRest = state.sprites.visibleBounds("dolphin", action: .play, index: 0)
        let dolphinAir = state.sprites.visibleBounds("dolphin", action: .play, index: 3)
        check(dolphinAir.minY > dolphinRest.minY + 20, "Dolphin jump preserves airborne height above the waterline")
        state.preferences.character = "mochi"
        state.preferences.opacity = 0.5
        state.setMode(.stay)
        state.hide(minutes: 5)
        check(state.runtime.mode == .hidden && state.preferences.hideUntil != nil, "Hide sets deadline")
        let restored = try AppState()
        check(restored.runtime.mode == .hidden && restored.preferences.character == "mochi", "Hidden timer and character survive restart")
        restored.showNow()
        check(restored.runtime.mode == .stay && restored.preferences.hideUntil == nil, "Show restores stay mode")
        check(restored.preferences.opacity == 0.5, "Opacity survives restart")
        restored.preferences.battery = false
        restored.preferences.cpu = false
        restored.preferences.memory = false
        restored.preferences.disk = false
        restored.showSystemBalloon()
        check(restored.balloon == nil, "Disabled metrics never show a system balloon")
        let monitor = SystemMonitor()
        let snapshot = monitor.read()
        check(snapshot.memory != nil && snapshot.diskGB != nil, "Real memory and disk metrics read")
        var metricJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences())) as! [String: Any]
        metricJSON["extraMetrics"] = ["uptime"]
        let metricPrefs = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: metricJSON))
        check(snapshot.messages(preferences: metricPrefs).contains(where: { $0.hasPrefix("Awake time") }), "Selected awake-time metric is read from macOS and appears in balloons")
        check(snapshot.memoryUsedGiB != nil && snapshot.memoryTotalGiB != nil && snapshot.swapUsedGiB != nil && snapshot.loadAverage?.count == 3 && snapshot.thermalPressure != nil, "Native RAM detail, swap, CPU load and thermal state are available")
        check(SystemReadingMath.memoryUsed(total: 1000, pageSize: 10, free: 20, inactive: 15) == 650,
              "RAM excludes free and inactive pages once")
        check(SystemSnapshot(charging: true, batteryMinutesRemaining: 75).batteryEstimate == "1h 15m until full",
              "Battery time distinguishes charging from discharge")
        check(SystemSnapshot(batteryMinutesRemaining: -1).batteryEstimate == nil,
              "An unknown battery estimate remains unavailable")
        var history = MeasurementHistory()
        for i in 0...60 { history.append(SystemSnapshot(cpu: i)) }
        history.append(SystemSnapshot())
        check(history.cpu.count == 60 && history.cpu.first == 2 && history.cpu[59] == nil,
              "Measurement history is bounded and preserves unavailable samples")
        var dashboard = Preferences()
        check(dashboard.dashboardHoldDuration == 2 && dashboard.dashboardAccent == 0xF48135,
              "Existing settings receive Dashboard defaults")
        dashboard.dashboardHoldSeconds = 0.75
        dashboard.dashboardAccentRGB = 0x3669D8
        let restoredDashboard = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(dashboard))
        check(restoredDashboard.dashboardHoldDuration == 0.75 && restoredDashboard.dashboardAccent == 0x3669D8,
              "Custom Dashboard settings round-trip")
        check(DashboardPalette.rgb(from: DashboardPalette(rgb: restoredDashboard.dashboardAccent).accent) == 0x3669D8,
              "Dashboard palette preserves the selected RGB color")
        check(SystemReadingMath.batteryCelsius(raw: 3152) == 31.52 && SystemReadingMath.batteryCelsius(raw: 0) == nil
              && SystemReadingMath.batteryCelsius(raw: 9900) == nil, "Battery temperature decodes hundredths and rejects invalid sensor values")
        let temperatureSample = monitor.read(includeBatteryTemperature: true)
        if let actual = temperatureSample.batteryTemperatureCelsius {
            print("PASS: Physical battery temperature read from this Mac (\(actual) °C)")
        }
        let fixtureSnapshot = SystemSnapshot(battery: 55, cpu: 20, memory: 50, diskGB: 120,
            memoryUsedGiB: 4, memoryTotalGiB: 8, swapUsedGiB: 0.5,
            network: NetworkRates(received: 2_000_000, sent: 250_000), awakeSeconds: 7380,
            thermalPressure: "Nominal", powerSource: "Power adapter", lowPowerMode: true, loadAverage: [1, 2, 3])
        var onlyExtra = Preferences()
        onlyExtra.battery = false; onlyExtra.cpu = false
        for metric in ExtraMetric.allCases { onlyExtra.setEnabled(metric, true) }
        let extraMessages = fixtureSnapshot.messages(preferences: onlyExtra)
        check(extraMessages.count == 6 && extraMessages.contains("Network ↓ 2.0 MB/s · ↑ 250.0 KB/s") && extraMessages.contains("Awake time 2h 3m"), "All additional selections produce correctly formatted individual balloons")
        check(extraMessages.contains("Thermal pressure · Nominal") && extraMessages.contains("Power adapter · Low Power Mode on"), "Thermal status is distinct from temperature and power mode is explicit")
        onlyExtra.setEnabled(.network, false)
        check(!fixtureSnapshot.messages(preferences: onlyExtra).contains(where: { $0.hasPrefix("Network") }), "Disabled network readings never appear in rotation")
        check(SystemSnapshot().messages(preferences: onlyExtra).isEmpty, "Unavailable optional readings are skipped")
        let reloadedMetrics = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(onlyExtra))
        check(reloadedMetrics.isEnabled(.swap) && !reloadedMetrics.isEnabled(.network) && legacy.extraMetrics == nil, "Additional metric selections persist while old settings keep previous selections")
        let rates = NetworkRateSampler()
        check(rates.sample(["en0": NetworkCounters(received: 1000, sent: 2000)], time: 10) == nil, "Network sampler waits for a real second sample")
        let measuredRates = rates.sample(["en0": NetworkCounters(received: 5_001_000, sent: 1_002_000), "en5": NetworkCounters(received: 99_000_000, sent: 99_000_000)], time: 15)
        check(measuredRates?.received == 1_000_000 && measuredRates?.sent == 200_000, "Network rate uses elapsed seconds and excludes new-interface historical counters")
        check(rates.sample(["en0": NetworkCounters(received: 1, sent: 2)], time: 20) == nil, "Reset counters do not generate negative or enormous network speeds")
        let idleRates = rates.sample(["en0": NetworkCounters(received: 1, sent: 2)], time: 25)
        check(idleRates?.received == 0 && idleRates?.sent == 0, "An idle established interface reports zero throughput")
        let fixture = dataRoot.appendingPathComponent("Import")
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: true)
        let manifest = Data(#"{"id":"test-pet","name":"Test Pet","image":"sprites.png","columns":8,"rows":8,"fps":8,"actions":{"walk":0,"idle":1}}"#.utf8)
        try manifest.write(to: fixture.appendingPathComponent("manifest.json"))
        let bundled = Bundle.main.resourceURL!.appendingPathComponent("Characters/somjeed.png")
        try state.addPhotos(from: [bundled])
        check(state.preferences.photos.count == 1, "Photo import registers local copy")
        let photoURL = AppFiles.photos.appendingPathComponent(state.preferences.photos[0])
        let photo = NSBitmapImageRep(data: try Data(contentsOf: photoURL))!
        check(max(photo.pixelsWide, photo.pixelsHigh) == 600, "Photo import limits stored image dimensions")
        state.showNow()
        state.showPhoto()
        check(state.balloon?.image != nil && state.balloon?.text == "Thinking of you", "Photo preview contains image and message")
        state.removePhoto(state.preferences.photos[0])
        check(state.preferences.photos.isEmpty && !FileManager.default.fileExists(atPath: photoURL.path), "Photo removal deletes only imported copy")
        try FileManager.default.copyItem(at: bundled, to: fixture.appendingPathComponent("sprites.png"))
        let importedID = try state.sprites.importPack(from: fixture)
        check(importedID == "test-pet", "Import real custom pack")
        do { _ = try state.sprites.importPack(from: fixture); print("FAIL: Duplicate accepted"); exit(1) } catch { print("PASS: Reject duplicate ID"); count += 1 }
        try state.sprites.removePack("test-pet")
        check(state.sprites.entries.count == 53 && !FileManager.default.fileExists(atPath: AppFiles.characters.appendingPathComponent("test-pet").path), "Remove imported character and files")
        let oversized = AppFiles.characters.appendingPathComponent("oversized")
        try FileManager.default.createDirectory(at: oversized, withIntermediateDirectories: true)
        try (Data(repeating: 32, count: 70_000) + manifest).write(to: oversized.appendingPathComponent("manifest.json"))
        try FileManager.default.copyItem(at: bundled, to: oversized.appendingPathComponent("sprites.png"))
        let freshStore = try SpriteStore()
        check(!freshStore.entries.contains(where: { $0.id == "test-pet" }), "Startup rejects oversized manifests")
        state.preferences.hideUntil = Date(timeIntervalSince1970: 1)
        let expiredTimer = try AppState()
        check(expiredTimer.preferences.hideUntil == nil && expiredTimer.isVisible, "Expired deadline is cleared at startup")
        print("\(count) app checks passed")
    }
}
