import AppKit
import Carbon.HIToolbox

final class Hotkeys {
    static let signature: OSType = 0x4444434B
    private var handler: EventHandlerRef?
    private var refs: [EventHotKeyRef] = []
    var callback: (Int) -> Void = { _ in }

    init() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ptr in
            guard let event, let ptr else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == Hotkeys.signature else { return OSStatus(eventNotHandledErr) }
            let hotkeys = Unmanaged<Hotkeys>.fromOpaque(ptr).takeUnretainedValue()
            hotkeys.callback(Int(id.id))
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func reset() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
    }
    func install(access: Bool, prefs: Preferences) -> [String] {
        reset()
        var failed = [String]()
        func register(_ id: Int,_ name: String,_ code: Int,_ flags: Int) {
            let token = EventHotKeyID(signature: Self.signature, id: UInt32(id))
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(code), UInt32(flags), token, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) }
            else { failed.append(name) }
        }
        if prefs.search != .off { register(1,prefs.search.rawValue,prefs.search.code,prefs.search.flags) }
        if access && prefs.cycle != .off {
            register(2,prefs.cycle.rawValue,kVK_Tab,prefs.cycle.flags)
            register(3,"⇧" + prefs.cycle.rawValue,kVK_Tab,prefs.cycle.flags | shiftKey)
        }
        if access && prefs.rescue { register(4,"⌃⌥R",kVK_ANSI_R,controlKey | optionKey) }
        return failed
    }
    deinit {
        reset()
        if let handler { RemoveEventHandler(handler) }
    }
}

extension DeckModel {
    func processKey(_ e: NSEvent, composing: Bool) -> Bool {
        guard e.type == .keyDown else { return false }
        let k = Int(e.keyCode)
        let modifiers = e.modifierFlags
        let cmd = modifiers.contains(.command), shift = modifiers.contains(.shift)
        if cmd && k == kVK_ANSI_Q { NSApp.terminate(nil); return true }
        if composing && !cmd { return false }
        if k == kVK_Escape { goBack(); return true }
        if page == .nameSet {
            if k == kVK_Return || k == kVK_ANSI_KeypadEnter { save(); return true }
            return false
        }
        if page == .library {
            if k == kVK_Return || k == kVK_ANSI_KeypadEnter { if !deleting { recall() }; return true }
            if k == kVK_UpArrow || k == kVK_DownArrow {
                if let i = Cycle.index(current:setIndex,delta:k == kVK_UpArrow ? -1 : 1,count:library.count) { openLibrary(i) }
                return true
            }
            let digits = [kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9]
            if let i = digits.firstIndex(of:k) { openLibrary(i); return true }
            if cmd && k == kVK_ANSI_R { refresh(); return true }
            if cmd && k == kVK_ANSI_B { goBack(); return true }
        }
        if cmd && k == kVK_ANSI_Comma {
            if page == .settings { goBack() } else { openSettings() }
            return true
        }
        guard page == .deck else { return false }
        if k == kVK_Tab { step(shift ? -1 : 1); return true }
        if hold && k == kVK_Space { hold = false; focus(); return true }
        if cmd {
            hold = false
            switch k {
            case kVK_LeftArrow: arrange(.left)
            case kVK_RightArrow: arrange(.right)
            case kVK_UpArrow: arrange(.fill)
            case kVK_DownArrow: arrange(.center)
            case kVK_ANSI_0: filter(.all)
            case kVK_ANSI_1: filter(.recovery)
            case kVK_ANSI_2: filter(.same)
            case kVK_ANSI_Z: undo()
            case kVK_ANSI_R: refresh()
            case kVK_ANSI_S: beginSave()
            case kVK_ANSI_B: openLibrary()
            case kVK_Return, kVK_ANSI_KeypadEnter: if let row = current, !multiple { bringHere(row) }
            case kVK_ANSI_W: cancel()
            case kVK_ANSI_M:
                guard screens.count > 1, let i = screens.firstIndex(where: { $0.id == targetDisplay?.id }) else {
                    feedback("연결된 다른 디스플레이가 없어요"); return true
                }
                destination = screens[(i+1) % screens.count].id
                if multiple { placeGroup() } else { transfer() }
            default: return false
            }
            return true
        }
        switch k {
        case kVK_UpArrow: step(-1)
        case kVK_DownArrow: step(1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if shift, let row = current { mark(row) } else { activate() }
        default: return false
        }
        return true
    }
}
