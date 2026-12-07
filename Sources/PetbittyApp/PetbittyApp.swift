import AppKit
import SwiftUI
import PetbittyCore

@main struct PetbittyMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var state: AppState?
    private var desktop: DesktopController?
    private var captureController:CaptureController?
    private var captureShortcut:CaptureShortcut?
    private var captureRecordingStatus:CaptureRecordingStatus?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Petbitty")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Petbitty", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApplication.shared.mainMenu = mainMenu
        do {
            let state = try AppState()
            self.state = state
            state.showSettings = { [weak self] in self?.openSettings() }
            desktop = DesktopController(state: state)
            let capture=CaptureController(store:state.captures)
            captureController=capture
            captureRecordingStatus=CaptureRecordingStatus { [weak capture] in capture?.stopRecording() }
            capture.onRecordingStatus = { [weak self] active in self?.captureRecordingStatus?.setRecording(active) }
            capture.onSessionActive = { [weak self] active in self?.statusItem?.isVisible = !active }
            state.showCapture = { [weak capture] in capture?.showCapture() }
            captureShortcut=CaptureShortcut { [weak capture] in capture?.showCapture() }
            if captureShortcut?.available != true { state.captures.status="Command + Shift + 2 is in use. Open Capture from the menu or Display settings." }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Petbitty")
            item.button?.toolTip = "Petbitty — Tiny characters for your desktop"
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            statusItem = item
            state.start()
            if !UserDefaults.standard.bool(forKey: "hasLaunchedPetbitty") {
                openSettings()
                UserDefaults.standard.set(true, forKey: "hasLaunchedPetbitty")
            }
            if CommandLine.arguments.contains("--settings") { openSettings() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Petbitty couldn't start"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApplication.shared.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { captureShortcut?.stop(); captureController?.close(); captureRecordingStatus?.close(); state?.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let state else { return }
        menu.removeAllItems()
        if state.captures.recording {
            add("Stop Screen Recording",menu:menu,action:#selector(stopScreenRecording))
            menu.addItem(.separator())
        }
        add("Petbitty", menu: menu, action: #selector(openSettings))
        let modeName = state.preferences.character == "going-merry" && state.runtime.mode == .walk ? "Sailing" : state.runtime.mode.rawValue.capitalized
        let mode = NSMenuItem(title: "\(state.sprites.entries.first(where: { $0.id == state.preferences.character })?.pack.name ?? "Character") · \(modeName)", action: nil, keyEquivalent: "")
        mode.isEnabled = false; menu.addItem(mode)
        if let until = state.preferences.hideUntil { menu.addItem(NSMenuItem(title: "Returns at \(until.formatted(date: .omitted, time: .shortened))", action: nil, keyEquivalent: "")) }
        menu.addItem(.separator())
        add(state.preferences.character == "dolphin" ? "Swim" : state.preferences.character == "beetle" ? "Drive" : state.preferences.character == "going-merry" ? "Sail" : "Walk", menu: menu, action: #selector(walk), checked: state.runtime.mode == .walk)
        add("Stay in Place", menu: menu, action: #selector(stay), checked: state.runtime.mode == .stay)
        add(state.runtime.mode == .paused ? "Resume" : "Pause Animation", menu: menu, action: #selector(pause))
        add("Show Now", menu: menu, action: #selector(showNow))
        let hide = NSMenuItem(title: "Hide for…", action: nil, keyEquivalent: "")
        let durations = NSMenu()
        for minutes in [5, 15, 30, 60, 120] {
            let item = NSMenuItem(title: minutes < 60 ? "\(minutes) minutes" : "\(minutes / 60) hour\(minutes == 60 ? "" : "s")", action: #selector(hideFor(_:)), keyEquivalent: "")
            item.target = self; item.tag = minutes; durations.addItem(item)
        }
        hide.submenu = durations; menu.addItem(hide)
        let characters = NSMenuItem(title: "Choose Character", action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for entry in state.sprites.entries {
            let item = NSMenuItem(title: entry.pack.name, action: #selector(chooseCharacter(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = entry.id
            item.state = entry.id == state.preferences.character ? .on : .off
            choices.addItem(item)
        }
        characters.submenu = choices; menu.addItem(characters)
        menu.addItem(.separator())
        add("Capture… · Command + Shift + 2",menu:menu,action:#selector(openCapture))
        add("Open File Shelf…", menu: menu, action: #selector(openShelf))
        add("Start Focus (25 min)", menu: menu, action: #selector(startFocus))
        add("Normal Mode / Show Companion", menu: menu, action: #selector(normalMode))
        add("Meeting Mode (30 min)", menu: menu, action: #selector(meetingMode))
        add("Presentation Mode (30 min)", menu: menu, action: #selector(presentationMode))
        if !state.tools.data.quickActions.isEmpty {
            let actions = NSMenuItem(title:"Quick Actions",action:nil,keyEquivalent:""); let submenu = NSMenu()
            for action in state.tools.data.quickActions {
                let item = NSMenuItem(title:action.title,action:#selector(runQuickAction(_:)),keyEquivalent:"")
                item.target = self; item.representedObject = action.id.uuidString; submenu.addItem(item)
            }
            actions.submenu = submenu; menu.addItem(actions)
        }
        add("Reset Position", menu: menu, action: #selector(resetPosition))
        add("Open Dashboard · Hold \((state.preferences.dashboardChord ?? .optionCommand).title) \(state.preferences.dashboardHoldDuration.formatted()) s", menu: menu, action: #selector(openDashboard))
        add("Settings…", menu: menu, action: #selector(openSettings), key: ",")
        add("Check for Updates…", menu: menu, action: #selector(checkUpdates))
        menu.addItem(.separator())
        add("Quit Petbitty", menu: menu, action: #selector(quit), key: "q")
    }

    private func add(_ title: String, menu: NSMenu, action: Selector, checked: Bool = false, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self; item.state = checked ? .on : .off
        menu.addItem(item)
    }
    @objc func stopScreenRecording() { captureController?.stopRecording() }
    @objc func openCapture() { captureController?.showCapture() }
    @objc func walk() { state?.setMode(.walk) }
    @objc func stay() { state?.setMode(.stay) }
    @objc func pause() {
        guard let state else { return }
        if state.runtime.mode == .paused { state.resumeAnimation() } else { state.setMode(.paused) }
    }
    @objc func showNow() { state?.showNow() }
    @objc func hideFor(_ sender: NSMenuItem) { state?.hide(minutes: Double(sender.tag)) }
    @objc func chooseCharacter(_ sender: NSMenuItem) { if let id = sender.representedObject as? String { state?.preferences.character = id } }
    @objc func openShelf() { state?.showShelf?() }
    @objc func startFocus() { state?.tools.startFocus(work:25,rest:5) }
    @objc func normalMode() { state?.tools.setProfile(.normal); state?.showNow() }
    @objc func meetingMode() { state?.tools.setProfile(.meeting,minutes:30) }
    @objc func presentationMode() { state?.tools.setProfile(.presentation,minutes:30) }
    @objc func runQuickAction(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let action = state?.tools.data.quickActions.first(where:{$0.id.uuidString == key}) else { return }
        state?.tools.execute(action)
    }
    @objc func resetPosition() { state?.resetPosition() }
    @objc func quit() { NSApplication.shared.terminate(nil) }
    @objc func openDashboard() { state?.openDashboard() }
    @objc func checkUpdates() { openSettings(); Task { await state?.checkForUpdates() } }

    @objc func openSettings() {
        guard let state else { return }
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 690), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.title = "Petbitty"
            window.minSize = NSSize(width: 950, height: 620)
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
            window.contentView = NSHostingView(rootView: SettingsView(state: state))
            window.center()
            settingsWindow = window
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
