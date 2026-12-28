import AppKit
import IOKit
import IOKit.hid
import IOKit.hidsystem

/// A key as USB keyboards number it (usage page 7), which is what macOS remaps.
struct RemapKey: Hashable, Codable {
    let usage: Int
    init(_ usage:Int) { self.usage = usage }
    init(from decoder:Decoder) throws {
        usage = try decoder.singleValueContainer().decode(Int.self)
        guard Self.names[usage] != nil else {
            throw DecodingError.dataCorrupted(.init(codingPath:decoder.codingPath,debugDescription:"Unknown key"))
        }
    }
    func encode(to encoder:Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(usage)
    }
    var name: String { Self.names[usage] ?? "?" }

    static let capsLock = RemapKey(0x39), escape = RemapKey(0x29)
    static let rightOption = RemapKey(0xE6), rightCommand = RemapKey(0xE7), f18 = RemapKey(0x6D)
    static let groups: [(String,[(Int,String)])] = [
        ("보조 키",[(0x39,"Caps Lock"),(0xE0,"왼쪽 ⌃"),(0xE1,"왼쪽 ⇧"),(0xE2,"왼쪽 ⌥"),(0xE3,"왼쪽 ⌘"),
                  (0xE4,"오른쪽 ⌃"),(0xE5,"오른쪽 ⇧"),(0xE6,"오른쪽 ⌥"),(0xE7,"오른쪽 ⌘")]),
        ("편집",[(0x29,"Esc"),(0x2B,"Tab"),(0x28,"Return ↩"),(0x2C,"Space"),(0x2A,"Delete ⌫"),(0x4C,"앞으로 지우기 ⌦"),
                (0x35,"` (₩)"),(0x31,"\\"),(0x64,"§ (ISO 키보드)")]),
        ("이동",[(0x50,"←"),(0x4F,"→"),(0x52,"↑"),(0x51,"↓"),(0x4A,"Home"),(0x4D,"End"),(0x4B,"Page Up"),(0x4E,"Page Down")]),
        ("기능 키",(1...12).map { (0x39 + $0,"F\($0)") } + (13...20).map { (0x5B + $0,"F\($0)") }),
        ("PC 키보드",[(0x90,"한/영"),(0x91,"한자"),(0x65,"메뉴"),(0x49,"Insert")])
    ]
    private static let names = Dictionary(uniqueKeysWithValues:groups.flatMap(\.1))
}

struct KeyPair: Hashable, Codable {
    var from: RemapKey
    var to: RemapKey
}

enum HangulKey: String, CaseIterable, Codable {
    case off = "사용 안 함", command = "오른쪽 ⌘", option = "오른쪽 ⌥", caps = "Caps Lock"
    var key: RemapKey? {
        switch self {
        case .off: return nil
        case .command: return .rightCommand
        case .option: return .rightOption
        case .caps: return .capsLock
        }
    }
}

struct RemapSettings: Equatable, Codable {
    var enabled = false
    var hangul = HangulKey.off
    var pairs = [KeyPair]()

    /// The key that switches the input source comes first, and each key is changed only once.
    func mappings(inputSource:RemapKey?) -> [KeyPair] {
        guard enabled else { return [] }
        let first = hangul.key.map { [KeyPair(from:$0,to:inputSource ?? .f18)] } ?? []
        var used = Set<RemapKey>()
        return (first + pairs).filter { $0.from != $0.to && used.insert($0.from).inserted }
    }
    /// Choosing a key also turns remapping on. Otherwise the choice looks made but does nothing.
    mutating func choose(_ key:HangulKey) {
        hangul = key
        if key != .off { enabled = true }
    }
    mutating func add(_ pair:KeyPair) {
        pairs.append(pair)
        enabled = true
    }
    /// Keys are chosen but the switch is off.
    var idle: Bool { !enabled && (hangul != .off || !pairs.isEmpty) }
    func free(_ key:RemapKey) -> Bool { hangul.key != key && !pairs.contains { $0.from == key } }
    /// The next pair to offer. Caps Lock to Esc is the most common one.
    var suggestion: KeyPair? {
        RemapKey.groups.flatMap(\.1).lazy.map { RemapKey($0.0) }.first(where:free)
            .map { KeyPair(from:$0,to:$0 == .capsLock ? .escape : $0) }
    }
}
extension RemapSettings {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        enabled = c.value(.enabled,or:enabled)
        hangul = c.value(.hangul,or:hangul)
        pairs = c.value(.pairs,or:[Lenient<KeyPair>]()).compactMap(\.value)
    }
}

/// The key that macOS itself uses to switch the input source. DachsDeck only reads it.
enum InputSourceKey {
    static func current() -> RemapKey? {
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        return find(CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,domain) as? [String:Any] ?? [:])
    }
    /// Only F13 to F20 pressed alone can stand in for one key. 60 is the previous source and 61 the next one.
    static func find(_ hotkeys:[String:Any]) -> RemapKey? {
        let functionKeys = [105:0x68,107:0x69,113:0x6A,106:0x6B,64:0x6C,79:0x6D,80:0x6E,90:0x6F]
        for id in ["60","61"] {
            guard let entry = hotkeys[id] as? [String:Any], (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let value = entry["value"] as? [String:Any],
                  let numbers = (value["parameters"] as? [NSNumber])?.map(\.intValue), numbers.count == 3,
                  numbers[2] & 0x1E0000 == 0, let usage = functionKeys[numbers[1]] else { continue }
            return RemapKey(usage)
        }
        return nil
    }
    static func openSettings() {
        if let url = URL(string:"x-apple.systempreferences:com.apple.Keyboard-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}

enum RemapState: Equatable { case off, active, karabiner, failed }

/// Hands the pairs to macOS. They stay in effect until the Mac restarts, even without this app, so what was
/// set is written down first and taken back when quitting or, after a crash, by the next launch.
final class KeyRemapper {
    typealias Entry = [String:Int]
    private static let property = "UserKeyMapping" as CFString
    private static let source = "HIDKeyboardModifierMappingSrc", target = "HIDKeyboardModifierMappingDst"
    private static let record = "remap.applied"
    private lazy var client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private var port: IONotificationPortRef?
    private var arrivals: io_iterator_t = 0
    private var wanted = [KeyPair]()

    static func entry(_ pair:KeyPair) -> Entry {
        [source:0x700000000 | pair.from.usage,target:0x700000000 | pair.to.usage]
    }
    /// Keeps what other tools set, takes back what this app set before, and never overrides another tool's key.
    static func merge(current:[Entry], ours:[Entry], wanted:[Entry]) -> [Entry] {
        let others = current.filter { !ours.contains($0) }
        let taken = Set(others.compactMap { $0[source] })
        return others + wanted.filter { $0[source].map { !taken.contains($0) } ?? false }
    }
    static var karabinerRunning: Bool {
        // Its settings window alone changes no key.
        let workers: Set = ["org.pqrs.Karabiner-Core-Service","org.pqrs.Karabiner-Console-User-Server",
                            "org.pqrs.Karabiner-Menu","org.pqrs.Karabiner-NotificationWindow"]
        return NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier.map(workers.contains) ?? false }
    }

    private func read() -> [Entry] {
        let raw = IOHIDEventSystemClientCopyProperty(client,Self.property) as? [[String:Any]] ?? []
        return raw.map { $0.compactMapValues { ($0 as? NSNumber)?.intValue } }
    }
    /// Returns false when macOS did not take every pair.
    @discardableResult
    func apply(_ pairs:[KeyPair], force:Bool = false) -> Bool {
        let db = UserDefaults.standard
        let ours = db.array(forKey:Self.record) as? [Entry] ?? []
        wanted = pairs
        guard !pairs.isEmpty || !ours.isEmpty else { return true }
        let entries = pairs.map(Self.entry), current = read()
        let next = Self.merge(current:current,ours:ours,wanted:entries)
        if force || next != current {
            db.set(ours + entries.filter { !ours.contains($0) },forKey:Self.record)
            _ = IOHIDEventSystemClientSetProperty(client,Self.property,next as CFArray)
        }
        let result = read()
        // Keep the old record if macOS refused, so that a later attempt can still clean up.
        if Set(result) == Set(next) {
            let kept = entries.filter(next.contains)
            if kept.isEmpty { db.removeObject(forKey:Self.record) } else { db.set(kept,forKey:Self.record) }
        }
        if pairs.isEmpty { unwatch() } else { watch() }
        return entries.allSatisfy(result.contains)
    }
    func stop() { apply([]) }

    /// A keyboard that connects later starts out without the pairs.
    private func watch() {
        guard port == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port,.main)
        let match = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary
        match[kIOHIDDeviceUsagePageKey] = kHIDPage_GenericDesktop
        match[kIOHIDDeviceUsageKey] = kHIDUsage_GD_Keyboard
        let status = IOServiceAddMatchingNotification(port,kIOFirstMatchNotification,match,{ context,iterator in
            KeyRemapper.drain(iterator)
            guard let context else { return }
            Unmanaged<KeyRemapper>.fromOpaque(context).takeUnretainedValue().keyboardArrived()
        },Unmanaged.passUnretained(self).toOpaque(),&arrivals)
        if status == KERN_SUCCESS { Self.drain(arrivals) } else { unwatch() }
    }
    private func unwatch() {
        if arrivals != 0 { IOObjectRelease(arrivals); arrivals = 0 }
        if let port { IONotificationPortDestroy(port) }
        port = nil
    }
    private static func drain(_ iterator:io_iterator_t) {
        while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
    }
    private func keyboardArrived() {
        // The event system picks up a new device a moment after the driver does.
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in
            guard let self, !self.wanted.isEmpty else { return }
            self.apply(self.wanted,force:true)
        }
    }
    deinit { unwatch() }
}
