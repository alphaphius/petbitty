import AppKit
import SwiftUI
import PetbittyCore

// Runs against the real SettingsView in an isolated process. No input events or
// accessibility commands are sent to the user's running Petbitty instance.
@main struct SettingsTimingChecks {
    @MainActor static func main() {
        guard ProcessInfo.processInfo.environment["PETBITTY_DATA_DIR"] != nil else { print("FAIL: isolated data required"); exit(1) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let delegate = SettingsTimingDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class SettingsTimingDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var state: AppState?
    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    private func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw Failure(message: message) }
        print("PASS: \(message)")
    }
    private func descendants<T: NSView>(_ root: NSView, of type: T.Type) -> [T] {
        var result = (root as? T).map { [$0] } ?? []
        for child in root.subviews { result += descendants(child, of: type) }
        return result
    }
    private func edit(_ field: NSTextField, text: String, in window: NSWindow) throws {
        guard window.makeFirstResponder(field), let editor = field.currentEditor() as? NSTextView else {
            throw Failure(message: "Native text field starts editing")
        }
        editor.string = text
        editor.didChangeText()
        window.makeFirstResponder(nil)
    }
    private func select(_ index: Int, in picker: NSPopUpButton) throws {
        picker.selectItem(at: index)
        guard let item = picker.selectedItem, let action = item.action else {
            throw Failure(message: "Native picker has a selection action")
        }
        try check(NSApplication.shared.sendAction(action, to: item.target, from: item), "Native picker dispatches selection")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do {
                let state = try AppState()
                self.state = state
                let gallery = CommandLine.arguments.contains("--gallery")
                if gallery { state.preferences.character = "going-merry" }
                if CommandLine.arguments.contains("--shelf") {
                    let file = AppFiles.root.appendingPathComponent("example-file.txt")
                    try Data("Original shelf fixture".utf8).write(to:file)
                    try state.shelf.add([file])
                }
                if CommandLine.arguments.contains("--daily") {
                    state.tools.addTask("One small step for today")
                    state.tools.addReminder(text:"Take a little break",due:Date().addingTimeInterval(1800),repeatMinutes:nil)
                    state.tools.startFocus(work:25,rest:5)
                }
                if CommandLine.arguments.contains("--lists") {
                    state.tools.data.tasks = (0..<21).map { CompanionTask(text:"Task \($0)") }
                    state.tools.data.reminders = (0..<21).map { CompanionReminder(text:"Reminder \($0)",due:Date().addingTimeInterval(3600)) }
                    state.tools.data.notes = (0..<9).map { CompanionNote(text:"Note \($0)") }
                }
                state.start()
                let host = NSHostingView(rootView: SettingsView(state: state).background(Color(nsColor: .windowBackgroundColor)))
                let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1060, height: gallery ? 1080 : 690), styleMask: [.titled], backing: .buffered, defer: false)
                self.window = window
                window.contentView = host
                window.orderFront(nil)
                try await Task.sleep(nanoseconds: 300_000_000)
                host.layoutSubtreeIfNeeded()
                if CommandLine.arguments.contains("--lists") {
                    let switches = descendants(host,of:NSSwitch.self)
                    try check(switches.count == 3,"Long task, reminder and note lists expose native Show all controls")
                    let scroll = descendants(host,of:NSScrollView.self).max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
                    let before = scroll?.documentView?.frame.height ?? 0
                    for control in switches {
                        control.state = .on
                        guard let action = control.action else { throw Failure(message:"Show all has a native action") }
                        NSApplication.shared.sendAction(action,to:control.target,from:control)
                        try await Task.sleep(nanoseconds:100_000_000)
                    }
                    host.layoutSubtreeIfNeeded()
                    let after = scroll?.documentView?.frame.height ?? 0
                    try check(after > before + 50,"Enabling Show all renders the formerly hidden records for management")
                } else if CommandLine.arguments.contains("--daily") {
                    try check(state.tools.data.focus.isWorking && state.tools.data.tasks.count == 1,"Daily Tools renders a running persisted Focus session and task")
                } else if CommandLine.arguments.contains("--shelf") {
                    try check(state.shelf.entries.count == 1,"Native shelf renders a stored file reference")
                } else if CommandLine.arguments.contains("--automation") {
                    guard let picker = descendants(host,of:NSPopUpButton.self).first(where:{$0.itemTitles.contains("Message") && $0.itemTitles.contains("Photo")}) else { throw Failure(message:"Rule action picker exists") }
                    try select(1,in:picker)
                    try await Task.sleep(nanoseconds:100_000_000)
                    let profile = descendants(host,of:NSPopUpButton.self).last(where:{$0.itemTitles.contains("Focus") && $0.itemTitles.contains("Relax")})
                    try check(profile?.title == "Focus","Switching to a profile rule displays a valid typed Focus selection")
                    try select(3,in:picker)
                    try await Task.sleep(nanoseconds:100_000_000)
                    let photo = descendants(host,of:NSPopUpButton.self).first(where:{$0.itemTitles.contains("Choose a photo")})
                    try check(photo?.title == "Choose a photo","Switching to a photo rule shows an explicit unselected placeholder")
                } else if CommandLine.arguments.contains("--weather") || CommandLine.arguments.contains("--connections") {
                    try check(!state.tools.data.weather.enabled && !state.tools.data.calendarEnabled && !state.tools.data.musicEnabled,"Optional services remain off and no permission is requested by opening Settings")
                } else if CommandLine.arguments.contains("--metrics") {
                    let switches = descendants(host, of: NSSwitch.self)
                    try check(switches.count == 4 + ExtraMetric.allCases.count, "System Info renders every selectable information category")
                    for (index, metric) in ExtraMetric.allCases.enumerated() {
                        let control = switches[index + 4]
                        control.state = .on
                        guard let action = control.action else { throw Failure(message: "Native information toggle has an action") }
                        try check(NSApplication.shared.sendAction(action, to: control.target, from: control), "Native metric toggle dispatches")
                        try await Task.sleep(nanoseconds: 80_000_000)
                        try check(state.preferences.isEnabled(metric), "Native toggle enables \(metric.title)")
                    }
                    let restored = try AppState()
                    try check(ExtraMetric.allCases.allSatisfy { restored.preferences.isEnabled($0) }, "All extra metric selections survive restart")
                    if let scroll = descendants(host, of: NSScrollView.self).max(by: { (($0.documentView?.frame.height ?? 0) - $0.contentView.frame.height) < (($1.documentView?.frame.height ?? 0) - $1.contentView.frame.height) }),
                       let document = scroll.documentView {
                        document.scroll(NSPoint(x: 0, y: 380))
                    }
                    try await Task.sleep(nanoseconds: 100_000_000)
                } else if CommandLine.arguments.contains("--position") {
                    let fields = descendants(host, of: NSTextField.self).filter { $0.isEditable }
                    let pickers = descendants(host, of: NSPopUpButton.self)
                    guard let chord = pickers.first(where: { $0.itemTitles.contains(DashboardChord.optionCommand.title) }) else { throw Failure(message:"Dashboard shortcut picker exists") }
                    try check(state.preferences.dashboardChord == nil,"Older settings retain the default Option Command hold")
                    try select(1,in:chord)
                    try await Task.sleep(nanoseconds:100_000_000)
                    let shortcutRestored = try AppState()
                    try check(state.preferences.dashboardChord == .controlOption && shortcutRestored.preferences.dashboardChord == .controlOption,"Native shortcut picker saves and restores the alternate chord")
                    try check(fields.count == 1, "Display renders a precise vertical offset field")
                    guard let reference = pickers.first(where: { $0.itemTitles.contains("Screen bottom") }) else { throw Failure(message: "Bottom reference picker exists") }
                    try select(0, in: reference)
                    try await Task.sleep(nanoseconds: 100_000_000)
                    try edit(fields[0], text: "-12", in: window)
                    try await Task.sleep(nanoseconds: 100_000_000)
                    try check(state.bottomReference == .screen && state.verticalOffset == -12, "Native position controls allow moving below the screen-bottom anchor")
                    try edit(fields[0], text: "240", in: window)
                    try await Task.sleep(nanoseconds: 100_000_000)
                    try check(state.verticalOffset == 240, "Native offset field allows placement higher on the screen")
                    let restored = try AppState()
                    try check(restored.bottomReference == .screen && restored.verticalOffset == 240, "Native position edits survive restart")
                    state.preferences.character = "pebble"
                    try await Task.sleep(nanoseconds: 100_000_000)
                    try check(state.bottomReference == .dock && state.verticalOffset == 8, "Changing models displays the new character's own position")
                    state.alignToScreenBottom()
                    try await Task.sleep(nanoseconds: 100_000_000)
                    try check(state.verticalOffset == 0 && state.bottomReference == .screen, "Align to Screen Bottom resets only the selected character")
                    state.preferences.character = "somjeed"
                    try await Task.sleep(nanoseconds: 100_000_000)
                    try check(state.verticalOffset == 240 && fields[0].stringValue == "240", "Returning to the first character restores its offset in the native field")
                    try edit(fields[0], text: "-12", in: window)
                    try await Task.sleep(nanoseconds: 100_000_000)
                } else if !gallery {
                let fields = descendants(host, of: NSTextField.self).filter { $0.isEditable }
                let pickers = descendants(host, of: NSPopUpButton.self)
                try check(fields.count == 2 && pickers.count == 1, "System Info renders interval, unit and duration controls")
                let interval = fields[0], duration = fields[1], picker = pickers[0]
                try check(interval.stringValue == "4" && duration.stringValue == "6" && picker.title == "minutes", "Existing minute settings display correctly")
                try select(0, in: picker)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 240 && interval.stringValue == "240", "Changing to seconds converts the displayed value without changing timing")
                var animationPublications = 0
                let animationObservation = state.objectWillChange.sink { animationPublications += 1 }
                defer { animationObservation.cancel() }
                // Real incremental edits remain in the native field editor while the
                // animation timer publishes AppState updates between keystrokes.
                guard window.makeFirstResponder(interval), let editor = interval.currentEditor() as? NSTextView else {
                    throw Failure(message: "Interval starts native incremental editing")
                }
                editor.selectAll(nil)
                editor.deleteBackward(nil)
                try await Task.sleep(nanoseconds: 250_000_000)
                try check(editor.string == "", "Empty timing draft survives animation publications")
                try check(state.preferences.systemBalloonIntervalSeconds == 240, "Deleting a draft does not change saved timing")
                for (key, expected) in [("0", "0"), (".", "0."), ("5", "0.5")] {
                    editor.insertText(key, replacementRange: editor.selectedRange())
                    try await Task.sleep(nanoseconds: 250_000_000)
                    try check(editor.string == expected, "Incremental interval draft \(expected) survives animation publications")
                    try check(state.preferences.systemBalloonIntervalSeconds == 240, "Interval is saved only when editing commits")
                }
                try check(animationPublications > 0, "Draft editing is exercised during live AppState animation publications (\(animationPublications))")
                window.makeFirstResponder(nil)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 1 && interval.stringValue == "1", "Fractional interval clamps only on commit")
                guard window.makeFirstResponder(duration), let durationEditor = duration.currentEditor() as? NSTextView else {
                    throw Failure(message: "Duration starts native incremental editing")
                }
                durationEditor.selectAll(nil)
                durationEditor.insertText("-", replacementRange: durationEditor.selectedRange())
                try await Task.sleep(nanoseconds: 250_000_000)
                try check(durationEditor.string == "-" && state.preferences.balloonSeconds == 6, "Signed intermediate duration draft survives animation publications")
                durationEditor.selectAll(nil)
                durationEditor.insertText("12", replacementRange: durationEditor.selectedRange())
                durationEditor.setSelectedRange(NSRange(location: 1, length: 0))
                durationEditor.insertText(".", replacementRange: durationEditor.selectedRange())
                try await Task.sleep(nanoseconds: 250_000_000)
                try check(durationEditor.string == "1.2" && durationEditor.selectedRange().location == 2, "Editing a decimal in the middle preserves draft and caret")
                window.makeFirstResponder(nil)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.balloonSeconds == 1.2, "Decimal duration saves on focus loss")
                try edit(interval, text: "30", in: window)
                try edit(duration, text: "5", in: window)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 30 && state.preferences.balloonSeconds == 5, "Native text editing saves a 30-second interval and five-second duration")
                let restored = try AppState()
                try check(restored.preferences.systemBalloonIntervalSeconds == 30 && restored.preferences.balloonSeconds == 5, "Edited timing is restored when the app restarts")
                try select(1, in: picker)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(interval.stringValue == "0.5" && state.preferences.systemBalloonIntervalSeconds == 30, "Seconds convert to fractional minutes without losing the stored interval")
                try edit(interval, text: "2", in: window)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 120, "Entering minutes schedules the matching number of seconds")
                try select(2, in: picker)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 120, "Switching to hours preserves the exact interval")
                try edit(interval, text: "2", in: window)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 7200, "Entering hours schedules the matching number of seconds")
                try select(0, in: picker)
                try await Task.sleep(nanoseconds: 100_000_000)
                try edit(interval, text: "0", in: window)
                try edit(duration, text: "0", in: window)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 1 && state.preferences.balloonSeconds == 1, "Native inputs enforce the one-second minimum")
                try edit(interval, text: "999999", in: window)
                try edit(duration, text: "999", in: window)
                try await Task.sleep(nanoseconds: 100_000_000)
                try check(state.preferences.systemBalloonIntervalSeconds == 86400 && state.preferences.balloonSeconds == 60, "Native inputs enforce maximum interval and duration")
                try edit(interval, text: "30", in: window)
                try edit(duration, text: "5", in: window)
                try await Task.sleep(nanoseconds: 100_000_000)
                } else {
                    try check(state.sprites.entries.count == 53 && state.preferences.character == "going-merry", "Gallery includes all 53 characters and selects Going Merry")
                }
                guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("FAIL: Settings render failed"); exit(1) }
                host.cacheDisplay(in: host.bounds, to: bitmap)
                guard CommandLine.arguments.count > 1, let png = bitmap.representation(using: .png, properties: [:]) else { throw Failure(message: "Settings PNG output is available") }
                try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
                print("Settings view rendered")
                state.stop()
                window.orderOut(nil)
                exit(0)
            } catch { state?.stop(); print("FAIL: \(error.localizedDescription)"); exit(1) }
        }
    }
}
