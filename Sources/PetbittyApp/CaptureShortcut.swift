import AppKit
import Carbon

/// A system hot key avoids listening to or retaining users' typed keys.
@MainActor final class CaptureShortcut {
    private var hotKey:EventHotKeyRef?
    private var handler:EventHandlerRef?
    private let action:()->Void
    private(set) var available=false
    init(action:@escaping ()->Void) {
        self.action=action
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let context=Unmanaged.passUnretained(self).toOpaque()
        let install=InstallEventHandler(GetApplicationEventTarget(),{ _,event,context in
            guard let context,let event else{return OSStatus(eventNotHandledErr)}
            var key=EventHotKeyID()
            let result=GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key)
            guard result == noErr,key.signature == 0x50544259,key.id == 2 else{return OSStatus(eventNotHandledErr)}
            MainActor.assumeIsolated { Unmanaged<CaptureShortcut>.fromOpaque(context).takeUnretainedValue().action() }
            return noErr
        },1,&type,context,&handler)
        if install == noErr {
            available=RegisterEventHotKey(UInt32(kVK_ANSI_2),UInt32(cmdKey | shiftKey),EventHotKeyID(signature:0x50544259,id:2),GetApplicationEventTarget(),0,&hotKey) == noErr
        }
    }
    func stop() { if let hotKey { UnregisterEventHotKey(hotKey) };hotKey=nil;if let handler { RemoveEventHandler(handler) };handler=nil;available=false }
    deinit { if let hotKey { UnregisterEventHotKey(hotKey) };if let handler { RemoveEventHandler(handler) } }
}
