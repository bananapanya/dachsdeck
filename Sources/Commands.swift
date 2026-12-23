import AppKit
import Carbon.HIToolbox

enum DeckCommand: Hashable, Codable {
    case gesture, panel, recovery, library, rules, settings
    case tile(Tile), nextDisplay, previousDisplay, here, undo
    case previousWindow, swap, pair, stack
    case workset(UUID)
    case neighbor(Compass), zoom, gather, concentrate, favorite(Int), timeline
    case grow, shrink
    case spread
    static let favorites: [Self] = (1...9).map { .favorite($0) }

    static let general: [Self] = [.panel,.recovery,.library,.rules,.settings,.timeline]
    static let movement: [Self] = [.nextDisplay,.previousDisplay,.here,.undo,.previousWindow,.swap,.pair,.stack,.zoom,.grow,.shrink,.spread,.gather,.concentrate] + Compass.allCases.map { .neighbor($0) }
    static let tiling: [Self] = Tile.allCases.map { .tile($0) }
    static func all(_ library:[Workset]) -> [Self] {
        movement + tiling + general + favorites + library.map { .workset($0.id) }
    }
    func title(_ library:[Workset]) -> String {
        switch self {
        case .neighbor(let side): return side.rawValue + " 창으로 전환"
        case .zoom: return "확대 / 원래 크기"
        case .grow: return "창 키우기"
        case .shrink: return "창 줄이기"
        case .spread: return "화면의 창 나란히 정리"
        case .gather: return "이 화면에 모두 모으기"
        case .concentrate: return "다른 창 최소화 / 복원"
        case .favorite(let n): return "앱 \(n)번 열기"
        case .timeline: return "배치 기록"
        case .gesture: return "방향 제스처"
        case .panel: return "창 검색"
        case .recovery: return "숨은 창 찾기"
        case .library: return "저장한 배치"
        case .rules: return "앱별 규칙"
        case .settings: return "설정"
        case .tile(let tile): return tile.rawValue
        case .nextDisplay: return "다음 모니터"
        case .previousDisplay: return "이전 모니터"
        case .here: return "포인터 화면 가운데"
        case .undo: return "배치 되돌리기"
        case .previousWindow: return "직전 창으로 전환"
        case .swap: return "직전 창과 맞바꾸기"
        case .pair: return "직전 창과 좌우 배치"
        case .stack: return "직전 창과 상하 배치"
        case .workset(let id): return library.first { $0.id == id }?.name ?? "삭제된 배치"
        }
    }
    var needsList: Bool {
        switch self {
        case .previousWindow,.swap,.pair,.stack,.workset,.neighbor,.gather,.concentrate,.favorite,.zoom,.spread: return true
        default: return false
        }
    }
}

struct KeyChord: Codable, Hashable {
    let code: Int
    let modifiers: Int
    init(_ key: Int, _ flags: Int = controlKey | optionKey) {
        code = key
        modifiers = flags
    }
    init(_ event: NSEvent) {
        let f = event.modifierFlags
        var flags = 0
        if f.contains(.control) { flags |= controlKey }
        if f.contains(.option) { flags |= optionKey }
        if f.contains(.shift) { flags |= shiftKey }
        if f.contains(.command) { flags |= cmdKey }
        self.init(Int(event.keyCode),flags)
    }
    // Use physical keys so switching between Hangul and Latin input never changes a binding.
    static let numbers = [kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9]
    static let labels: [Int:String] = [
        kVK_ANSI_A:"A", kVK_ANSI_B:"B", kVK_ANSI_C:"C", kVK_ANSI_D:"D", kVK_ANSI_E:"E",
        kVK_ANSI_F:"F", kVK_ANSI_G:"G", kVK_ANSI_H:"H", kVK_ANSI_I:"I", kVK_ANSI_J:"J",
        kVK_ANSI_K:"K", kVK_ANSI_L:"L", kVK_ANSI_M:"M", kVK_ANSI_N:"N", kVK_ANSI_O:"O",
        kVK_ANSI_P:"P", kVK_ANSI_Q:"Q", kVK_ANSI_R:"R", kVK_ANSI_S:"S", kVK_ANSI_T:"T",
        kVK_ANSI_U:"U", kVK_ANSI_V:"V", kVK_ANSI_W:"W", kVK_ANSI_X:"X", kVK_ANSI_Y:"Y", kVK_ANSI_Z:"Z",
        kVK_ANSI_0:"0", kVK_ANSI_1:"1", kVK_ANSI_2:"2", kVK_ANSI_3:"3", kVK_ANSI_4:"4",
        kVK_ANSI_5:"5", kVK_ANSI_6:"6", kVK_ANSI_7:"7", kVK_ANSI_8:"8", kVK_ANSI_9:"9",
        kVK_LeftArrow:"←", kVK_RightArrow:"→", kVK_UpArrow:"↑", kVK_DownArrow:"↓",
        kVK_Space:"Space", kVK_Return:"↩", kVK_ANSI_Comma:",", kVK_ANSI_Period:".",
        kVK_ANSI_LeftBracket:"[", kVK_ANSI_RightBracket:"]", kVK_ANSI_Slash:"/",
        kVK_ANSI_Minus:"−", kVK_ANSI_Equal:"=", kVK_ANSI_Grave:"`"
    ]
    var valid: Bool {
        let mask = controlKey | optionKey | cmdKey | shiftKey
        return modifiers & mask == modifiers && modifiers.nonzeroBitCount >= 2 && Self.labels[code] != nil
    }
    var label: String {
        var s = ""
        for (flag,text) in [(controlKey,"⌃"),(optionKey,"⌥"),(shiftKey,"⇧"),(cmdKey,"⌘")] where modifiers & flag != 0 { s += text }
        return s + (Self.labels[code] ?? "?")
    }
}

enum PointerDirection: Int, Codable, CaseIterable {
    case right, upperRight, up, upperLeft, left, lowerLeft, down, lowerRight
    var arrow: String { ["→","↗","↑","↖","←","↙","↓","↘"][rawValue] }
    static let clockwise: [Self] = [.up,.upperRight,.right,.lowerRight,.down,.lowerLeft,.left,.upperLeft]
    static func from(drag:CGSize) -> Self? {
        // SwiftUI drag translations grow downward, while the screen coordinates grow upward.
        from(.zero,to:CGPoint(x:drag.width,y:-drag.height))
    }
    static func from(_ origin: CGPoint, to point: CGPoint, threshold:CGFloat = 44) -> Self? {
        let dx = point.x - origin.x, dy = point.y - origin.y
        guard hypot(dx,dy) >= threshold else { return nil }
        let sector = Int((atan2(dy,dx) / (.pi / 4)).rounded())
        return Self(rawValue:(sector + 8) % 8)
    }
}

struct CommandMap: Equatable, Codable {
    static let current = 4
    var enabled = true
    var menuDrag = true
    var keys: [DeckCommand:KeyChord] = [
        .gesture:KeyChord(kVK_ANSI_G), .nextDisplay:KeyChord(kVK_ANSI_M),
        .undo:KeyChord(kVK_ANSI_Z), .swap:KeyChord(kVK_ANSI_X), .library:KeyChord(kVK_ANSI_B)
    ].merging(placementKeys) { a,_ in a }
    var directions: [PointerDirection:DeckCommand] = [
        .left:.tile(.left), .right:.tile(.right), .up:.tile(.fill), .down:.tile(.center),
        .upperLeft:.previousDisplay, .upperRight:.nextDisplay, .lowerLeft:.undo, .lowerRight:.pair
    ]
    var revision = CommandMap.current
    // The keys Rectangle and Magnet users already know. macOS tiles with fn⌃ instead, so these are free.
    static let placementKeys: [DeckCommand:KeyChord] = [
        .tile(.left):KeyChord(kVK_LeftArrow), .tile(.right):KeyChord(kVK_RightArrow),
        .tile(.top):KeyChord(kVK_UpArrow), .tile(.bottom):KeyChord(kVK_DownArrow),
        .tile(.fill):KeyChord(kVK_Return), .tile(.center):KeyChord(kVK_ANSI_C),
        .tile(.topLeft):KeyChord(kVK_ANSI_U), .tile(.topRight):KeyChord(kVK_ANSI_I),
        .tile(.bottomLeft):KeyChord(kVK_ANSI_J), .tile(.bottomRight):KeyChord(kVK_ANSI_K),
        .grow:KeyChord(kVK_ANSI_Equal), .shrink:KeyChord(kVK_ANSI_Minus), .spread:KeyChord(kVK_ANSI_T)
    ]
    /// The revision a default key came with, where that was after the first ones.
    static let arrival: [DeckCommand:Int] = [.grow:3, .shrink:3, .spread:4]
    func isDefaultPlacement(_ command:DeckCommand) -> Bool {
        keys[command] != nil && keys[command] == Self.placementKeys[command]
    }
    /// Settings saved before a placement key existed gain it, except where the key is already taken.
    /// A key that was there before and has been removed since stays removed.
    mutating func adoptPlacementKeys(_ reserved:[KeyChord]) {
        guard revision < Self.current else { return }
        let known = revision
        revision = Self.current
        for (command,key) in Self.placementKeys where (Self.arrival[command] ?? 2) > known && keys[command] == nil
            && !keys.values.contains(key) && !reserved.contains(key) {
            keys[command] = key
        }
    }
    /// A basic key such as search takes precedence over a placement key the user never chose.
    mutating func yield(to reserved:[KeyChord]) {
        for command in Self.placementKeys.keys where isDefaultPlacement(command) {
            if let key = keys[command], reserved.contains(key) { keys[command] = nil }
        }
    }
    mutating func remove(_ command:DeckCommand) {
        keys[command] = nil
        directions = directions.filter { $0.value != command }
    }
}
extension CommandMap {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        enabled = c.value(.enabled,or:enabled)
        menuDrag = c.value(.menuDrag,or:menuDrag)
        keys = c.value(.keys,or:keys)
        directions = c.value(.directions,or:directions)
        revision = c.value(.revision,or:1)
    }
}

extension Preferences {
    var reservedKeys: [KeyChord:String] {
        var result = [KeyChord:String]()
        result[KeyChord(kVK_ANSI_X,cmdKey | shiftKey)] = "선택한 두 창 맞바꾸기"
        for key in [kVK_LeftArrow,kVK_RightArrow,kVK_UpArrow,kVK_DownArrow] {
            result[KeyChord(key,cmdKey | shiftKey)] = "이웃 창 전환"
        }
        if search != .off { result[KeyChord(search.code,search.flags)] = "창 검색" }
        if rescue { result[KeyChord(kVK_ANSI_R)] = "숨은 창 찾기" }
        if cycle != .off {
            result[KeyChord(kVK_Tab,cycle.flags)] = "창 전환"
            result[KeyChord(kVK_Tab,cycle.flags | shiftKey)] = "역순 전환"
        }
        return result
    }
}

extension DeckModel {
    var commands: CommandMap { inputs.commands }
    func changeCommands(_ update: (inout CommandMap) -> Void) {
        changeInputs { update(&$0.commands) }
    }
    func openCommands() {
        selectSettings(.input(.shortcuts))
    }
    func record(_ key:KeyChord) {
        guard let command = recording else { return }
        transferKey = nil
        guard key.valid else { feedback("보조 키 두 개 이상과 문자·숫자·방향키 등을 함께 누르세요"); return }
        var bindings = prefs
        if demo { bindings.inputs = demoInputs }
        if let reserved = bindings.reservedKeys[key] {
            feedback("‘\(reserved)’에서 이미 사용 중인 단축키입니다")
            return
        }
        if let other = commands.keys.first(where:{ $0.value == key && $0.key != command }) {
            transferKey = KeyTransfer(source:other.key,target:command,key:key)
            feedback("‘\(other.key.title(library))’에서 이미 사용 중인 단축키입니다")
            return
        }
        bindKey(key,to:command)
    }
}
