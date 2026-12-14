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
    func install(access: Bool, useTab: Bool) -> [String] {
        reset()
        var failed = [String]()
        func register(_ id: Int,_ name: String,_ code: Int,_ flags: Int) {
            let token = EventHotKeyID(signature: Self.signature, id: UInt32(id))
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(code), UInt32(flags), token, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) }
            else { failed.append(name) }
        }
        register(1,"⌃⌥Space",kVK_Space,controlKey | optionKey)
        if access && useTab {
            register(2,"⌥Tab",kVK_Tab,optionKey)
            register(3,"⇧⌥Tab",kVK_Tab,optionKey | shiftKey)
        }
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
            case kVK_ANSI_S: save()
            case kVK_ANSI_B: recall()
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
