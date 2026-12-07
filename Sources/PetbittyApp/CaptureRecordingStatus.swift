import AppKit

/// A native menu-bar stop button; no floating surface enters screen recordings.
@MainActor final class CaptureRecordingStatus:NSObject {
    private(set) var item:NSStatusItem?
    private var timer:Timer?
    private var started=0.0
    private let onStop:()->Void
    init(onStop:@escaping ()->Void) {self.onStop=onStop;super.init()}
    func setRecording(_ active:Bool) {
        guard active else {close();return}
        guard item == nil else {return}
        started=ProcessInfo.processInfo.systemUptime
        let status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item=status
        status.button?.image=NSImage(systemSymbolName:"stop.circle.fill",accessibilityDescription:"Stop screen recording")
        status.button?.contentTintColor = .systemRed
        status.button?.imagePosition = .imageLeading
        status.button?.target=self;status.button?.action=#selector(stop)
        status.button?.setAccessibilityLabel("Stop screen recording")
        refresh()
        let timer=Timer(timeInterval:1,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated {self?.refresh()}
        }
        self.timer=timer;RunLoop.main.add(timer,forMode:.common)
    }
    private func refresh() {
        let elapsed=max(0,Int(ProcessInfo.processInfo.systemUptime-started))
        let text=String(format:" %02d:%02d",elapsed/60,elapsed%60)
        item?.button?.title=text
        item?.button?.toolTip="Petbitty recording\(text) · Click to stop · No audio"
    }
    @objc private func stop() {onStop()}
    func close() {timer?.invalidate();timer=nil;if let item {NSStatusBar.system.removeStatusItem(item)};item=nil}
}
