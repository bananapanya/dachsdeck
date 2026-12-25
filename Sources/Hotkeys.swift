import AppKit
import Carbon.HIToolbox

final class Hotkeys {
    static let signature: OSType = 0x4444434B
    private var handler: EventHandlerRef?
    private var refs: [EventHotKeyRef] = []
    var callback: (Int) -> Void = { _ in }
    var released: (KeyChord) -> Void = { _ in }
    private(set) var custom = [Int:DeckCommand]()
    private(set) var registered = [Int:KeyChord]()
    private var pressed = Set<Int>()

    init() {
        var kinds = [kEventHotKeyPressed,kEventHotKeyReleased].map {
            EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ptr in
            guard let event, let ptr else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == Hotkeys.signature else { return OSStatus(eventNotHandledErr) }
            let hotkeys = Unmanaged<Hotkeys>.fromOpaque(ptr).takeUnretainedValue()
            hotkeys.receive(Int(id.id),down:GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        }, 2, &kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func receive(_ id:Int, down:Bool) {
        guard custom[id] != nil, let key = registered[id] else {
            if down && (1...6).contains(id) { callback(id) }
            return
        }
        if down {
            if pressed.insert(id).inserted { callback(id) }
        } else if pressed.remove(id) != nil { released(key) }
    }
    func reset() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        custom.removeAll()
        registered.removeAll()
        pressed.removeAll()
    }
    func install(access: Bool, prefs: Preferences, library:[Workset] = [], yielding:Bool = false) -> [String] {
        reset()
        var failed = [String]()
        func register(_ id: Int,_ name: String,_ code: Int,_ flags: Int) {
            let key = KeyChord(code,flags)
            guard !registered.values.contains(key) else { failed.append(name); return }
            let token = EventHotKeyID(signature: Self.signature, id: UInt32(id))
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(code), UInt32(flags), token, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref); registered[id] = key }
            else { failed.append(name) }
        }
        if let key = prefs.search.chord { register(1,key.label,key.code,key.modifiers) }
        if access, prefs.cycle != .command, let key = prefs.cycle.chord {
            register(2,prefs.cycle.label,key.code,key.modifiers)
            register(3,"⇧" + prefs.cycle.label,key.code,key.modifiers | shiftKey)
            // A key someone gave to a command of their own stays with that command.
            let taken = Set(prefs.inputs.basicKeys).union(prefs.map.enabled ? Array(prefs.map.keys.values) : [])
            if prefs.appCycle, let name = prefs.cycle.appKey, let same = prefs.cycle.appChord {
                for (id,flags) in [(5,same.modifiers),(6,same.modifiers | shiftKey)] where !taken.contains(KeyChord(kVK_ANSI_Grave,flags)) {
                    register(id,(id == 6 ? "⇧" : "") + name,kVK_ANSI_Grave,flags)
                }
            }
        }
        if access, let key = prefs.inputs.rescueChord { register(4,key.label,key.code,key.modifiers) }
        let map = prefs.map
        if access && map.enabled {
            for (index,command) in ([DeckCommand.gesture] + DeckCommand.all(library)).enumerated() {
                guard let key = map.keys[command], key.valid else { continue }
                // Leave the key to the front app while a number has no app.
                if case .favorite(let number) = command, prefs.slots?[number] == nil { continue }
                if yielding && map.isDefaultPlacement(command) { continue }
                let id = 100 + index
                register(id,key.label,key.code,key.modifiers)
                if registered[id] != nil { custom[id] = command }
            }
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
        if page == .commands && capturingKey {
            if k == kVK_Escape { goBack() }
            else if !e.isARepeat { capture(KeyChord(e)) }
            return true
        }
        if hold && cmd && switchCycle.releaseFlag == .command {
            if k == kVK_Tab { cycleKey(shift ? -1 : 1); return true }
            if k == kVK_Escape { goBack(); return true }
            if switchKey(k,shift:shift,repeated:e.isARepeat) { return true }
        }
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
            if page.isSettings { goBack() } else { openSettings() }
            return true
        }
        guard page == .deck else { return false }
        if quick?.waiting == true { hold = false }
        if !cmd && modifiers.contains(.option) && !modifiers.contains(.control), let index = KeyChord.numbers.firstIndex(of:k) {
            if !e.isARepeat { executeDirect(.favorite(index+1)) }
            return true
        }
        if cmd && shift {
            let directions:[Int:Compass] = [kVK_LeftArrow:.left,kVK_RightArrow:.right,kVK_UpArrow:.up,kVK_DownArrow:.down]
            if let direction = directions[k] { executeDirect(.neighbor(direction)); return true }
        }
        if k == kVK_Tab || k == kVK_ANSI_Grave {
            let delta = shift ? -1 : 1
            let pressed = KeyChord(kVK_Tab,KeyChord(e).modifiers & ~shiftKey)
            let switching = demo ? modifiers.contains(.option) && !cmd : prefs.cycle != .command && prefs.cycle.chord == pressed
            if k == kVK_ANSI_Grave {
                // During a switch it narrows that switch to one app, whatever the switch key is. Starting one is
                // a choice in the settings, and without that or the switch keys this is a letter for the search field.
                guard hold || (switching && (demo ? options.appCycle : prefs.appCycle)) else { return false }
                cycleKey(delta,sameApp:true)
            } else if switching { cycleKey(delta) }
            else { step(delta) }
            return true
        }
        if hold && !cmd && switchKey(k,shift:shift,repeated:e.isARepeat) { return true }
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
            case kVK_ANSI_3: filter(.tabs)
            case kVK_ANSI_X where shift: swapGroup()
            case kVK_ANSI_Z: undo()
            case kVK_ANSI_F: executeDirect(.concentrate)
            case kVK_ANSI_T: executeDirect(.spread)
            case kVK_ANSI_Slash: page = .guide
            case kVK_ANSI_E: executeDirect(.zoom)
            case kVK_ANSI_I: if let row = current { inspect(row) }
            case kVK_ANSI_Y: page = .timeline
            case kVK_ANSI_R: refresh()
            case kVK_ANSI_O: nextOrder()
            case kVK_ANSI_S: beginSave()
            case kVK_ANSI_B: openLibrary()
            case kVK_Return, kVK_ANSI_KeypadEnter: if let row = current, !multiple { bringHere(row) }
            // Held a moment too long, this would close one window after another.
            case kVK_ANSI_W: if !shift { cancel() } else if !e.isARepeat { closeSelection() }
            case kVK_ANSI_M:
                guard screens.count > 1, let i = screens.firstIndex(where: { $0.id == targetDisplay?.id }) else {
                    feedback("연결된 다른 모니터 없음"); return true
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
