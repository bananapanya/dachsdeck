import AppKit
import Carbon.HIToolbox

enum WindowOrder: String, CaseIterable, Codable {
    case recent = "최근순", app = "앱 이름순", title = "제목순", screen = "모니터순"

    func key(_ row: WindowItem, screens: [Display]) -> String {
        switch self {
        case .recent: return ""
        case .app: return row.app
        case .title: return row.title
        case .screen:
            guard let id = row.screen(screens)?.id, let index = screens.firstIndex(where: { $0.id == id }) else { return String(screens.count) }
            return String(index)
        }
    }
}

extension DeckModel {
    var order: WindowOrder { demo ? demoOrder : prefs.order ?? .recent }
    func sortWindows(_ value: WindowOrder) {
        if demo { demoOrder = value }
        else { setPreference(\.order, value) }
        if !hold { focus() }
    }
    func nextOrder() {
        let values = WindowOrder.allCases
        if let i = values.firstIndex(of:order) { sortWindows(values[(i+1) % values.count]) }
    }

    var originWindow: WindowItem? {
        guard let id = quick?.origin else { return nil }
        return rows.first { $0.id == id }
    }
    func switchCandidates(_ all: [WindowItem]) -> [WindowItem] {
        guard let quick else { return all }
        let items = all.filter { !excludedFromSwitch($0) }
        switch quick.scope {
        case .all: return items
        case .visible: return items.filter { !$0.recoverable(screens) }
        case .same:
            // An app whose windows are all minimized has none in front, yet these are the ones to bring back.
            guard let pid = originWindow?.pid ?? (quick.origin == nil ? frontPID : nil) else { return [] }
            return items.filter { $0.pid == pid }
        case .display: return items.filter { $0.screen(screens)?.id == mouseScreenID }
        }
    }
    func cycleScope() {
        guard let state = quick, let i = SwitchScope.allCases.firstIndex(of:state.scope) else { return }
        let values = SwitchScope.allCases
        quick?.scope = values[(i+1) % values.count]
        let items = filtered
        if !items.contains(where: { $0.id == selected }) {
            selected = items.first(where: { $0.id != state.origin })?.id ?? items.first?.id
        }
        syncPanel()
    }

    // The window in front at the start stays the partner even after multiple Tab presses.
    func beginSwitch(_ delta: Int, origin: WindowItem?, sameApp: Bool = false) {
        message = ""
        destination = nil
        filling = nil
        expandedApps = []
        quick = QuickSwitch(origin:origin?.id,scope:sameApp ? .same : options.displayOnly ? .display : .all)
        selected = origin?.id
        step(delta)
    }
    /// `sameApp` is the key above Tab: only the windows of the app the switch started from.
    func cycleKey(_ delta: Int, sameApp: Bool = false) {
        if quick?.waiting == true { hold = false }
        if hold, sameApp, quick?.scope != .same {
            // Pressed during a switch among all windows, it narrows that switch instead of starting another.
            quick?.scope = .same
            if !filtered.contains(where:{ $0.id == selected }) { selected = filtered.first { $0.id == quick?.origin }?.id }
            syncPanel()
        }
        if hold || !marked.isEmpty || !query.isEmpty || scope != .all {
            step(delta)
        } else {
            let origin = demo ? current : frontWindow
            beginSwitch(delta, origin:origin, sameApp:sameApp)
        }
    }
    var switchScreen: Display? {
        if let id = quick?.monitor { return screens.first { $0.id == id } }
        let base = (quick?.paired == true || quick?.swapping == true) ? originWindow : current
        return base?.screen(screens) ?? screens.first { $0.id == mouseScreenID } ?? screens.first
    }
    var switchError: String? {
        guard let state = quick else { return nil }
        guard let row = current else { return loading ? nil : "선택할 창 없음" }
        guard state.hasLayout else { return nil }
        guard switchScreen != nil else { return "선택한 모니터 연결 끊김" }
        if row.full { return "전체 화면을 먼저 종료하세요" }
        if state.paired || state.swapping {
            guard let origin = originWindow else { return "함께 배치할 창 없음" }
            if row.id == origin.id { return "Tab으로 다른 창을 고르세요" }
            if origin.full { return "시작 창의 전체 화면을 먼저 종료하세요" }
            if state.swapping {
                if row.bounds == origin.bounds { return "두 창의 위치와 크기가 같습니다" }
                if row.screen(screens) == nil || origin.screen(screens) == nil { return "화면에 있는 두 창을 고르세요" }
            }
        }
        return nil
    }
    var switchMoves: [Placement] {
        guard let state = quick, let row = current, let screen = switchScreen, switchError == nil else { return [] }
        return state.placements(row,partner:originWindow,screen:screen,screens:screens,gap:gap)
    }

    /// Every key that switchKey and the key above Tab answer to.
    static let switchKeys: Set<Int> = [kVK_Space,kVK_Return,kVK_LeftArrow,kVK_RightArrow,kVK_UpArrow,kVK_DownArrow,kVK_ANSI_Grave,
        kVK_ANSI_V,kVK_ANSI_G,kVK_ANSI_E,kVK_ANSI_I,kVK_ANSI_W,kVK_ANSI_H,kVK_ANSI_N,kVK_ANSI_Q,kVK_ANSI_X,kVK_ANSI_M,kVK_ANSI_S,kVK_ANSI_F]
    func switchKey(_ k: Int, shift: Bool, repeated: Bool) -> Bool {
        switch k {
        case kVK_Space: hold = false; focus()
        case kVK_ANSI_V: if !repeated { changeStyle() }
        case kVK_ANSI_G: if !repeated { setGrouping(groupMode == .windows ? .apps : .windows) }
        case kVK_ANSI_E: if !repeated, let current { toggleGroup(current) }
        case kVK_ANSI_I: if !repeated { focusSwitchWindow() }
        case kVK_ANSI_W, kVK_ANSI_H, kVK_ANSI_N:
            if !repeated, let row = current {
                manage(row,k == kVK_ANSI_W ? .close : k == kVK_ANSI_H ? .hide : .minimize)
            }
        // Quits the selected app and goes on switching, as the ⌘Tab of macOS does. The list stays, so a key
        // that is held a little too long never reaches the next app.
        case kVK_ANSI_Q: if !repeated, let row = current { dismiss([row],quit:true,switching:true) }
        case kVK_Return, kVK_ANSI_KeypadEnter: release()
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            if !repeated { quick?.arrow(k,paired:shift) }
        case kVK_ANSI_X: if !repeated { quick?.toggleSwap() }
        case kVK_ANSI_M:
            guard screens.count > 1 else { feedback("연결된 다른 모니터 없음"); return true }
            if !repeated { quick?.swapping = false }
            if !repeated, let i = screens.firstIndex(where: { $0.id == switchScreen?.id }) {
                quick?.monitor = screens[(i + (shift ? screens.count-1 : 1)) % screens.count].id
            }
        case kVK_ANSI_S: if !repeated { nextOrder() }
        case kVK_ANSI_F: if !repeated { cycleScope() }
        case kVK_Delete: quick?.resetLayout()
        default: return false
        }
        return true
    }
}
