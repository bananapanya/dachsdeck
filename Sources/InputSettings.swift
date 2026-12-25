import AppKit
import Carbon.HIToolbox

enum InputTab: String, CaseIterable {
    case shortcuts = "단축키", gestures = "제스처", scroll = "스크롤", remap = "키 바꾸기", mac = "Mac 단축키"
}
enum InputReset: String {
    case tab = "이 탭 기본값 복원", all = "입력 설정 전체 복원", system = "단축키·제스처·스크롤·키 바꾸기 모두 끄기"
}

extension InputSettings {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        search = c.value(.search,or:search)
        cycle = c.value(.cycle,or:cycle)
        rescue = c.value(.rescue,or:rescue)
        rescueKey = c.optional(.rescueKey).flatMap { BasicSlot.rescue.accepts($0) ? $0 : nil }
        shortcutGuide = c.optional(.shortcutGuide)
        commands = c.value(.commands,or:commands)
        scroll = c.value(.scroll,or:scroll)
        remap = c.value(.remap,or:remap)
        commands.adoptPlacementKeys(basicKeys)
    }
}

struct InputSettings: Equatable, Codable {
    var search: SearchKey = .space
    var cycle: CycleKey = .option
    var rescue = true
    var rescueKey: KeyChord?
    var shortcutGuide: Bool?
    var guideEnabled: Bool {
        get { shortcutGuide ?? true }
        set { shortcutGuide = newValue ? nil : false }
    }
    var commands = CommandMap()
    var scroll = ScrollSettings()
    var remap = RemapSettings()
    var basicKeys: [KeyChord] {
        [search.chord,rescueChord,cycle.chord,cycle.back].compactMap { $0 }
    }
    var basicCollision: (KeyChord,DeckCommand)? {
        for key in basicKeys {
            if let other = commands.keys.first(where:{ $0.value == key }) { return (key,other.key) }
        }
        return nil
    }

    mutating func reset(_ scope:InputReset, tab:InputTab) {
        var defaults = InputSettings()
        // Numbers belong to the pinned apps, not to the default bindings.
        for case let (.favorite(n),key) in commands.keys where !defaults.commands.keys.values.contains(key) {
            defaults.commands.keys[.favorite(n)] = key
        }
        switch scope {
        case .system:
            search = .off
            cycle = .off
            rescue = false
            guideEnabled = false
            commands.enabled = false
            scroll.enabled = false
            remap.enabled = false
        case .all: self = defaults
        case .tab:
            switch tab {
            case .scroll: scroll = defaults.scroll
            case .remap: remap = defaults.remap
            case .gestures:
                commands.directions = defaults.commands.directions
                commands.menuDrag = defaults.commands.menuDrag
                restoreKey(.gesture)
            case .shortcuts:
                commands.keys = defaults.commands.keys
                search = defaults.search
                cycle = defaults.cycle
                rescue = defaults.rescue
                rescueKey = defaults.rescueKey
                guideEnabled = defaults.guideEnabled
            case .mac: break
            }
        }
    }
    mutating func restoreKey(_ command: DeckCommand) {
        let key = CommandMap().keys[command]
        if let key { commands.keys = commands.keys.filter { $0.value != key } }
        commands.keys[command] = key
    }
    mutating func discardMissingSets(_ library:[Workset]) {
        let ids = Set(library.map(\.id))
        let bound = Set(commands.keys.keys).union(commands.directions.values)
        for case let .workset(id) in bound where !ids.contains(id) { commands.remove(.workset(id)) }
    }
}

extension Preferences {
    var inputs: InputSettings {
        get {
            InputSettings(search:search,cycle:cycle,rescue:rescue,rescueKey:rescueKey,shortcutGuide:shortcutGuide,
                          commands:map,scroll:scroll ?? ScrollSettings(),remap:remap ?? RemapSettings())
        }
        set {
            search = newValue.search
            cycle = newValue.cycle
            rescue = newValue.rescue
            rescueKey = newValue.rescueKey
            shortcutGuide = newValue.shortcutGuide
            commands = newValue.commands
            scroll = newValue.scroll
            remap = newValue.remap
        }
    }
}

struct KeyTransfer {
    let source: DeckCommand
    let target: DeckCommand
    let key: KeyChord
}

extension DeckModel {
    var switchCycle: CycleKey { demo ? .option : prefs.cycle }
    var inputs: InputSettings { demo ? demoInputs : prefs.inputs }
    var previousInput: InputSettings? { demo ? demoBackup : prefs.inputBackup }
    var scroll: ScrollSettings { inputs.scroll }

    // Only the input subset is snapshotted. Restoring never changes login, worksets or rules.
    func commitInputs(_ next: InputSettings, backup:InputSettings?) {
        recording = nil
        transferKey = nil
        message = ""
        lastScroll = nil
        if demo { demoBackup = backup; demoInputs = next; return }
        var value = prefs
        value.inputs = next
        value.inputBackup = backup
        let prior = prefs.inputs
        prefs = value
        if !testing { value.write(.standard) }
        if prior.search != next.search || prior.cycle != next.cycle || prior.rescue != next.rescue || prior.rescueKey != next.rescueKey ||
            prior.guideEnabled != next.guideEnabled || prior.commands != next.commands { syncHotkeys() }
        else {
            if prior.scroll != next.scroll { syncScroll() }
            if prior.remap != next.remap { syncRemap() }
        }
    }
    func changeInputs(_ edit:(inout InputSettings) -> Void) {
        var next = inputs
        edit(&next)
        next.commands.yield(to:next.basicKeys)
        guard next != inputs else { recording = nil; transferKey = nil; return }
        if let (key,owner) = next.basicCollision, inputs.basicCollision?.0 != key {
            feedback("\(key.label) · ‘\(owner.title(library))’의 연결을 먼저 해제하세요.")
            return
        }
        commitInputs(next,backup:inputs)
    }
    func resetInputs(_ scope:InputReset) {
        changeInputs { $0.reset(scope,tab:inputTab) }
    }
    func undoInputChange() {
        guard var previous = previousInput else { return }
        previous.discardMissingSets(library)
        commitInputs(previous,backup:nil)
    }
    func bindKey(_ key:KeyChord, to command:DeckCommand, replacing other:DeckCommand? = nil) {
        let before = inputs, backup = previousInput
        changeCommands { map in
            if let other, map.keys[other] == key { map.keys[other] = nil }
            map.keys[command] = key
        }
        if !demo && access && commands.enabled && failedKeys.contains(key.label) {
            commitInputs(before,backup:backup)
            feedback("\(key.label) 등록 실패 · 기존 단축키 유지")
        }
    }
    func confirmTransfer() {
        guard let move = transferKey, recording == move.target, commands.keys[move.source] == move.key else { return }
        bindKey(move.key,to:move.target,replacing:move.source)
    }
    func restoreKey(_ command: DeckCommand) {
        if let key = CommandMap().keys[command] {
            recording = command
            record(key)
        } else { changeCommands { $0.keys[command] = nil } }
    }
    func bindingMatches(_ query:String, title:String, key:String?) -> Bool {
        let lowered = query.lowercased().filter { !$0.isWhitespace && $0 != "+" }
        if lowered.isEmpty || title.lowercased().filter({ !$0.isWhitespace }).contains(lowered) { return true }
        guard let key else { return false }
        var lookup = lowered
        for (name,symbol) in [("command","⌘"),("cmd","⌘"),("control","⌃"),("ctrl","⌃"),("option","⌥"),("alt","⌥"),("shift","⇧")] {
            lookup = lookup.replacingOccurrences(of:name,with:symbol)
        }
        let compact = key.lowercased().filter { !$0.isWhitespace }
        let modifiers = "⌘⌃⌥⇧"
        let required = lookup.filter { modifiers.contains($0) }
        let name = lookup.filter { !modifiers.contains($0) }
        return required.allSatisfy { compact.contains($0) } && (name.isEmpty || compact.contains(name))
    }
}
