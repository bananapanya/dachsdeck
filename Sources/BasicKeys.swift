import AppKit
import Carbon.HIToolbox

// The three keys that work before anything else is set up. Each takes any recorded key.
// Keys offered in earlier versions keep their stored text, so older settings files stay readable both ways.
struct SearchKey: Hashable, Codable {
    let chord: KeyChord?
    static let space = Self(chord:KeyChord(kVK_Space)), d = Self(chord:KeyChord(kVK_ANSI_D)), k = Self(chord:KeyChord(kVK_ANSI_K))
    static let shiftSpace = Self(chord:KeyChord(kVK_Space,controlKey | shiftKey)), off = Self(chord:nil)
    private static let named = [space,d,k,shiftSpace,off]
    var label: String { chord?.label ?? "사용 안 함" }
    init(chord:KeyChord?) { self.chord = chord }
    init(from decoder:Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let text = try? c.decode(String.self), let key = Self.named.first(where:{ $0.label == text }) { self = key; return }
        chord = try BasicSlot.search.checked(c.decode(KeyChord.self))
    }
    func encode(to encoder:Encoder) throws {
        var c = encoder.singleValueContainer()
        if Self.named.contains(self) { try c.encode(label) } else { try c.encode(chord) }
    }
}

struct CycleKey: Hashable, Codable {
    /// Without ⇧, which walks backwards.
    let chord: KeyChord?
    static let option = Self(chord:KeyChord(kVK_Tab,optionKey)), command = Self(chord:KeyChord(kVK_Tab,cmdKey))
    static let extra = Self(chord:KeyChord(kVK_Tab)), off = Self(chord:nil)
    static let named = [command,option,extra,off]
    var label: String {
        guard let chord else { return "사용 안 함" }
        return chord.code == kVK_Tab ? chord.symbols + " Tab" : chord.label
    }
    var back: KeyChord? { chord.map { KeyChord($0.code,$0.modifiers | shiftKey) } }
    /// Letting go of this key ends the switch.
    var releaseFlag: NSEvent.ModifierFlags {
        let flags = chord?.modifiers ?? optionKey
        return flags & cmdKey != 0 ? .command : flags & optionKey != 0 ? .option : .control
    }
    /// The same modifiers with the key above Tab walk through the windows of the app in front.
    /// macOS already does that with ⌘`, so there is none while ⌘ is part of the switch key.
    var appChord: KeyChord? {
        guard let chord, chord.code == kVK_Tab, chord.modifiers & cmdKey == 0 else { return nil }
        return KeyChord(kVK_ANSI_Grave,chord.modifiers)
    }
    var appKey: String? { appChord.map { $0.symbols + " `" } }
    init(chord:KeyChord?) { self.chord = chord }
    init(from decoder:Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let text = try? c.decode(String.self), let key = Self.named.first(where:{ $0.label == text }) { self = key; return }
        chord = try BasicSlot.cycle.checked(c.decode(KeyChord.self))
    }
    func encode(to encoder:Encoder) throws {
        var c = encoder.singleValueContainer()
        if Self.named.contains(self) { try c.encode(label) } else { try c.encode(chord) }
    }
}

enum BasicSlot: CaseIterable {
    case search, cycle, rescue
    static let rescueDefault = KeyChord(kVK_ANSI_R)
    var title: String { self == .search ? "창 검색" : self == .cycle ? "창 전환" : "숨은 창" }
    /// Shown while waiting for a key, and again when the pressed one does not fit.
    var rule: String {
        self == .cycle ? "⌥Tab, 또는 ⌃ ⌥ ⌘ 중 두 개 이상과 다른 키 · ⌘Tab은 ‘창 전환’ 설정에서 선택" :
            "⌥Space, 또는 ⌃ ⌥ ⇧ ⌘ 중 두 개 이상과 다른 키"
    }
    func accepts(_ key:KeyChord) -> Bool {
        guard self == .cycle else { return key.valid || key == KeyChord(kVK_Space,optionKey) }
        guard key.modifiers & shiftKey == 0 else { return false }
        if key.code == kVK_Tab {
            // ⌃Tab alone belongs to the tabs of browsers and editors.
            let mask = controlKey | optionKey | cmdKey
            return key.modifiers & mask == key.modifiers && key.modifiers != 0 && key.modifiers != controlKey
        }
        // A key that does something during a switch cannot also be the one that moves it along.
        return key.valid && !DeckModel.switchKeys.contains(key.code)
    }
    func checked(_ key:KeyChord) throws -> KeyChord {
        guard accepts(key) else { throw CocoaError(.coderInvalidValue) }
        return key
    }
}

extension KeyChord {
    /// How a menu shows this key.
    var menuKey: String {
        switch code {
        case kVK_Space: return " "
        case kVK_Return: return "\r"
        case kVK_ANSI_Minus: return "-"
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            let arrows = [kVK_LeftArrow:NSLeftArrowFunctionKey,kVK_RightArrow:NSRightArrowFunctionKey,
                          kVK_UpArrow:NSUpArrowFunctionKey,kVK_DownArrow:NSDownArrowFunctionKey]
            return arrows[code].flatMap(UnicodeScalar.init).map { String(Character($0)) } ?? ""
        default: return Self.labels[code]?.lowercased() ?? ""
        }
    }
    var menuModifiers: NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags()
        if modifiers & controlKey != 0 { flags.insert(.control) }
        if modifiers & optionKey != 0 { flags.insert(.option) }
        if modifiers & shiftKey != 0 { flags.insert(.shift) }
        if modifiers & cmdKey != 0 { flags.insert(.command) }
        return flags
    }
}

extension InputSettings {
    var rescueChord: KeyChord? { rescue ? rescueKey ?? BasicSlot.rescueDefault : nil }
    func chord(_ slot:BasicSlot) -> KeyChord? {
        switch slot {
        case .search: return search.chord
        case .cycle: return cycle.chord
        case .rescue: return rescueChord
        }
    }
    func label(_ slot:BasicSlot) -> String {
        slot == .cycle ? cycle.label : chord(slot)?.label ?? "사용 안 함"
    }
    mutating func set(_ slot:BasicSlot,_ key:KeyChord?) {
        switch slot {
        case .search: search = SearchKey(chord:key)
        case .cycle: cycle = CycleKey(chord:key)
        case .rescue:
            rescue = key != nil
            rescueKey = key == BasicSlot.rescueDefault ? nil : key
        }
    }
    mutating func restore(_ slot:BasicSlot) { set(slot,InputSettings().chord(slot)) }
}

extension DeckModel {
    var capturingKey: Bool { recording != nil || basicRecording != nil }
    func beginRecording(_ slot:BasicSlot) {
        openCommands()
        basicRecording = slot
    }
    func capture(_ key:KeyChord) {
        if basicRecording != nil { recordBasic(key) } else { record(key) }
    }
    func recordBasic(_ key:KeyChord) {
        guard let slot = basicRecording else { return }
        guard slot.accepts(key) else { feedback(slot.rule); return }
        guard inputs.chord(slot) != key else { basicRecording = nil; message = ""; return }
        let wanted = slot == .cycle ? [key,KeyChord(key.code,key.modifiers | shiftKey)] : [key]
        var others = prefs
        others.inputs = inputs
        others.inputs.set(slot,nil)
        let reserved = others.reservedKeys
        if let owner = wanted.compactMap({ reserved[$0] }).first {
            feedback("‘\(owner)’에서 이미 사용 중인 단축키입니다")
            return
        }
        if let owner = commands.keys.first(where:{ wanted.contains($0.value) }) {
            feedback("\(owner.value.label) · ‘\(owner.key.title(library))’의 연결을 먼저 해제하세요.")
            return
        }
        let before = inputs, backup = previousInput
        changeInputs { $0.set(slot,key) }
        let names = slot == .cycle ? [inputs.cycle.label,"⇧" + inputs.cycle.label] : [key.label]
        if !demo && names.contains(where:failedKeys.contains) {
            let name = names[0]
            commitInputs(before,backup:backup)
            feedback("\(name) 등록 실패 · 기존 단축키 유지")
        }
    }
}
