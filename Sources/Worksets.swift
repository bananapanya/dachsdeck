import Foundation
import CryptoKit

struct Slot: Codable, Equatable {
    var app: String
    var bundle: String?
    var titleDigest: Data
    init(_ window: WindowItem, salt: UUID) {
        app = window.app
        bundle = window.bundleID
        titleDigest = Self.digest(window,salt)
    }
    // A generated title names a z-order position, not a window. All untitled windows of an app
    // share one digest, so two of them are never matched automatically.
    static func digest(_ window: WindowItem,_ salt: UUID) -> Data {
        digest(window.untitled ? "" : window.title,salt)
    }
    static func digest(_ title: String,_ salt: UUID) -> Data {
        Data(SHA256.hash(data: Data((salt.uuidString + title.precomposedStringWithCanonicalMapping).utf8)))
    }
    func accepts(_ window: WindowItem) -> Bool {
        if let bundle { return bundle == window.bundleID }
        return app == window.app
    }
}

struct Workset: Identifiable, Codable {
    let id: UUID
    var name: String
    let slots: [Slot]
    let screenID: UInt32
    let screenName: String
    let layout: GroupLayout
    let gap: Int
    var percent:Int?
    var frames:[ProfileFrame]?
    var launch:Bool?
    // Live handles are valid only for this launch. Never store AX handles, window titles or PIDs.
    var live = [Int: UUID]()
    enum CodingKeys: String, CodingKey { case id, name, slots, screenID, screenName, layout, gap, percent, frames, launch }

    init(name:String, rows:[WindowItem], screen:Display, layout:GroupLayout, gap:Int) {
        let key = UUID()
        id = key
        self.name = name
        slots = rows.map { Slot($0,salt:key) }
        screenID = screen.id
        screenName = screen.name
        self.layout = layout
        self.gap = gap
        for (i,row) in rows.enumerated() { live[i] = row.id }
    }
    var valid: Bool {
        guard !name.isEmpty, name.count <= 28, slots.count == layout.tiles.count, [0,4,8,12,16].contains(gap),
              slots.allSatisfy({ !$0.app.isEmpty && $0.titleDigest.count == 32 }),
              (10...90).contains(percent ?? 50) else { return false }
        if let frames { return frames.count == slots.count && frames.allSatisfy(\.valid) }
        return launch != true
    }
    func target(_ screens:[Display]) -> Display? {
        if let exact = screens.first(where:{ $0.id == screenID && $0.name == screenName }) { return exact }
        let sameName = screens.filter { $0.name == screenName }
        return sameName.count == 1 ? sameName.first : nil
    }
    func resolve(_ rows:[WindowItem]) -> [WindowItem?] {
        var result = [WindowItem?](repeating:nil,count:slots.count)
        var taken = Set<UUID>()
        for (i,slot) in slots.enumerated() {
            if let id = live[i], let row = rows.first(where:{ $0.id == id && slot.accepts($0) }), taken.insert(id).inserted {
                result[i] = row
            }
        }
        // When two windows have the same title, make the user choose. Do not guess by z-order.
        for (i,slot) in slots.enumerated() where result[i] == nil {
            let candidates = rows.filter {
                !taken.contains($0.id) && slot.accepts($0) && Slot.digest($0,id) == slot.titleDigest
            }
            let peers = slots.indices.filter { result[$0] == nil && slots[$0] == slot }
            if candidates.count == 1 && peers.count == 1, let row = candidates.first {
                result[i] = row
                taken.insert(row.id)
            }
        }
        return result
    }
}

enum Shelf {
    static let key = "worksets.1"
    static let capacity = 9
    static func load(_ db: UserDefaults) -> [Workset] {
        guard let data = db.data(forKey:key) else { return [] }
        // One unreadable layout must not discard the others. Keep the original data for recovery.
        guard let entries = try? JSONDecoder().decode([Lenient<Workset>].self,from:data) else {
            db.set(data,forKey:key + ".unreadable")
            return []
        }
        let items = entries.compactMap(\.value)
        if items.count != entries.count { db.set(data,forKey:key + ".unreadable") }
        var keys = Set<UUID>()
        return Array(items.filter { $0.valid && keys.insert($0.id).inserted }.prefix(capacity))
    }
    static func store(_ sets: [Workset], _ db: UserDefaults) {
        if sets.isEmpty { db.removeObject(forKey: key) }
        else if let data = try? JSONEncoder().encode(sets) { db.set(data,forKey:key) }
    }
}

extension DeckModel {
    var library: [Workset] {
        get { demo ? sampleSets : savedSets }
        set {
            if demo { sampleSets = newValue }
            else {
                savedSets = newValue
                if !testing { Shelf.store(newValue,.standard) }
            }
        }
    }
    var chosenSet: Workset? { library.first { $0.id == setID } }
    var setIndex: Int? { library.firstIndex { $0.id == setID } }
    func openLibrary(_ index:Int = 0) {
        hold = false
        if library.isEmpty {
            feedback("먼저 ⊕로 창을 2개 이상 골라 ⌘S로 저장하세요")
            return
        }
        guard library.indices.contains(index) else { return }
        setID = library[index].id
        deleting = false
        message = ""
        page = .library
    }
    func beginSave(rename:Bool = false, profile:Bool = false) {
        savingProfile = profile
        launchProfile = false
        hold = false
        if rename {
            guard let selected = chosenSet else { return }
            draftName = selected.name
        } else {
            guard multiple else { feedback("⊕로 창을 2개 이상 고르세요"); return }
            guard library.count < Shelf.capacity else { feedback("배치는 최대 9개까지 저장할 수 있습니다. ⌘B에서 기존 배치를 삭제하세요"); return }
            draftName = ""
        }
        deleting = false
        renaming = rename
        message = ""
        page = .nameSet
    }
    func save() {
        let name = String(draftName.trimmingCharacters(in:.whitespacesAndNewlines).prefix(28))
        guard !name.isEmpty else { feedback("배치 이름을 입력하세요"); return }
        guard !library.contains(where:{ (!renaming || $0.id != setID) && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            feedback("이미 사용 중인 이름입니다"); return
        }
        if renaming {
            guard let i = setIndex else { return }
            library[i].name = name
            page = .library
        } else {
            guard multiple, let screen = targetDisplay, group.count == groupLayout.tiles.count, library.count < Shelf.capacity else {
                page = .deck
                feedback("선택한 창이 바뀌었습니다. 다시 확인하세요")
                return
            }
            var item = Workset(name:name,rows:group,screen:screen,layout:groupLayout,gap:Int(gap))
            if savingProfile {
                let frames = group.compactMap { ProfileFrame($0,screens:screens) }
                guard frames.count == group.count else { feedback("전체 화면과 화면 밖 창을 먼저 복원하세요"); return }
                item.frames = frames
                item.launch = launchProfile
            } else if groupLayout == .pair || groupLayout == .split { item.percent = ratio }
            library.insert(item,at:0)
            setID = item.id
            page = .deck
            focus()
        }
        feedback(demo ? "예시 배치 저장됨" : "‘\(name)’ 배치 저장됨")
    }
    func deleteSet() {
        guard let index = setIndex else { return }
        guard deleting else { deleting = true; return }
        deleting = false
        let removed = DeckCommand.workset(library[index].id)
        library.remove(at:index)
        if commands.keys[removed] != nil || commands.directions.values.contains(removed) {
            changeCommands { $0.remove(removed) }
        }
        if library.isEmpty { page = .deck; focus() }
        else { openLibrary(min(index,library.count-1)) }
        feedback("배치 삭제됨")
    }
    func assign(_ row: WindowItem, to slot:Int) {
        guard let i = setIndex, var item = chosenSet, item.slots.indices.contains(slot),
              item.slots[slot].accepts(row) else { return }
        item.live = item.live.filter { $0.value != row.id }
        item.live[slot] = row.id
        library[i] = item
        deleting = false
    }
    func recall() {
        guard let item = chosenSet else { return }
        if item.frames != nil { applySet(item,windows:rows); return }
        let resolved = item.resolve(rows).compactMap { $0 }
        guard resolved.count == item.slots.count else { feedback("연결할 창을 골라 주세요"); return }
        guard !resolved.contains(where: { $0.full }) else { feedback("전체 화면을 먼저 종료하세요"); return }
        hold = false
        query = ""
        scope = .all
        samePID = nil
        marked = resolved.map { $0.id }
        groupLayout = item.layout
        ratio = item.percent
        gap = CGFloat(item.gap)
        selected = marked.first
        let target = item.target(screens)
        destination = target?.id ?? mouseScreenID
        page = .deck
        focus()
        feedback(target == nil ? "저장한 모니터 연결 끊김 · 현재 모니터에 배치" : "‘\(item.name)’ 미리보기 · ↩ 키로 배치하세요")
    }
}
