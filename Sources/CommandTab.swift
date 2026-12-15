import AppKit
import Carbon.HIToolbox

// Optional replacement of the app switcher. No characters, key history or other shortcuts.
final class CommandTab {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var claimed = false
    var onTab: (Int) -> Void = { _ in }
    var allowed: () -> Bool = { true }
    var unavailable: () -> Void = {}

    func consume(_ type:CGEventType, event:CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp, event.getIntegerValueField(.keyboardEventKeycode) == kVK_Tab,
              event.getIntegerValueField(.eventSourceUserData) != MacKey.guideEvent else { return false }
        if type == .keyUp { defer { claimed = false }; return claimed }
        let flags = event.flags
        let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if repeated && !claimed { return false }
        // Keep swallowing a held Tab after ⌘ is released, until its key up. Otherwise the
        // repeats type tabs into the window that was just activated.
        if repeated && !flags.contains(.maskCommand) { return true }
        guard flags.contains(.maskCommand), flags.intersection([.maskControl,.maskAlternate,.maskSecondaryFn]).isEmpty,
              allowed() else { return false }
        claimed = true
        onTab(flags.contains(.maskShift) ? 3 : 2)
        return true
    }
    func start() -> Bool {
        stop()
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,
                                          eventsOfInterest:mask,callback:{ _,type,event,context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let handler = Unmanaged<CommandTab>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                handler.claimed = false
                if type == .tapDisabledByTimeout, let tap = handler.tap {
                    CGEvent.tapEnable(tap:tap,enable:true)
                    if CGEvent.tapIsEnabled(tap:tap) { return Unmanaged.passUnretained(event) }
                }
                handler.unavailable()
            } else if handler.consume(type,event:event) { return nil }
            return Unmanaged.passUnretained(event)
        },userInfo:Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let loop = CFMachPortCreateRunLoopSource(nil,port,0) else { CFMachPortInvalidate(port); return false }
        tap = port
        source = loop
        CFRunLoopAddSource(CFRunLoopGetMain(),loop,.commonModes)
        CGEvent.tapEnable(tap:port,enable:true)
        guard CGEvent.tapIsEnabled(tap:port) else { stop(); return false }
        return true
    }
    func stop() {
        claimed = false
        if let tap { CGEvent.tapEnable(tap:tap,enable:false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes) }
        tap = nil
        source = nil
    }
    deinit { stop() }
}
