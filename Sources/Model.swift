import SwiftUI
import AppKit

enum Scope: String, CaseIterable {
    case all = "전체", recovery = "다시 찾기", same = "같은 앱"
}

enum Page { case welcome, deck, guide, settings, library, nameSet }
final class DeckModel: ObservableObject {
    let testing = CommandLine.arguments.contains("--check") || CommandLine.arguments.contains("--render-demo")
    @Published var prefs: Preferences
    @Published var login = LoginState.off
    @Published var loginBusy = false
    @Published var loginError = ""
    var settingsReturn: Page = .deck
    init() {
        let values = testing ? Preferences() : Preferences.read(.standard)
        prefs = values
        gap = CGFloat(values.gap)
        if !testing { savedSets = Shelf.load(.standard) }
    }
    @Published var page: Page = .welcome
    @Published var demo = false
    @Published var access = false
    @Published var rows = [WindowItem]()
    @Published var screens = [Display]()
    @Published var selected: UUID?
    @Published var marked = [UUID]()
    @Published var destination: UInt32?
    @Published var mouseScreenID: UInt32?
    @Published var scope = Scope.all
    @Published var query = ""
    @Published var message = ""
    @Published var samePID: pid_t?
    @Published var busy = false
    @Published var loading = false
    @Published var undoStack = [[Placement]]()
    @Published var savedSets = [Workset]()
    @Published var sampleSets = [Workset]()
    @Published var setID: UUID?
    @Published var draftName = ""
    @Published var renaming = false
    @Published var deleting = false
    @Published var groupLayout = GroupLayout.pair
    @Published var hold = false
    @Published var failedKeys = [String]()
    @Published var gap: CGFloat = 0
    var close: () -> Void = {}
    var focus: () -> Void = {}
    var request: () -> Void = {}
    var syncHotkeys: () -> Void = {}
    var toast: (String) -> Void = { _ in }
    private var cache = [WindowItem]()
    private var history = [pid_t]()
    private var sessionUndo = [[Placement]]()
    private let worker = DispatchQueue(label: "DachsDeck.window", qos: .userInitiated)
    private var requestID = 0
    private var feedbackID = 0
    private var pendingDelta = 0
    private var commitAfterScan = false
    private var frontPID: pid_t?
    var current: WindowItem? { rows.first { $0.id == selected } }
    var group: [WindowItem] { marked.compactMap { id in rows.first { $0.id == id } } }
    var multiple: Bool { group.count >= 2 }
    var subjects: [WindowItem] { multiple ? group : [current].compactMap { $0 } }
    var targetDisplay: Display? {
        if let dest = screens.first(where: { $0.id == destination }) { return dest }
        return subjects.first?.screen(screens) ?? screens.first(where: { $0.id == mouseScreenID }) ?? screens.first
    }
    var filtered: [WindowItem] {
        candidates(scope).enumerated().compactMap { i,w -> (Int,Int,WindowItem)? in
            let fields = [w.app, w.title, w.status(screens) ?? "", w.screen(screens)?.name ?? ""]
            guard let score = Search.score(query, fields: fields) else { return nil }
            return (score, i, w)
        }.sorted { a,b in a.0 == b.0 ? a.1 < b.1 : a.0 > b.0 }.map { $0.2 }
    }
    func candidates(_ group: Scope) -> [WindowItem] {
        switch group {
        case .all: return rows
        case .recovery: return rows.filter { $0.recoverable(screens) }
        case .same: return rows.filter { $0.pid == (samePID ?? current?.pid) }
        }
    }
    func filter(_ s: Scope) {
        hold = false
        if s == .same { samePID = current?.pid ?? frontPID ?? rows.first?.pid }
        else { samePID = nil }
        scope = s
        selected = filtered.first?.id
        destination = nil
        focus()
    }
    func search(_ text: String) {
        guard query != text else { return }
        hold = false
        query = text
        selected = filtered.first?.id
        destination = nil
    }
    func step(_ delta: Int) {
        let items = filtered
        if loading && items.isEmpty { pendingDelta += delta; return }
        if let i = Cycle.index(current: items.firstIndex { $0.id == selected }, delta: delta, count: items.count) {
            selected = items[i].id
            if !multiple { destination = nil }
        }
    }
    func release() {
        guard hold else { return }
        hold = false
        if loading && rows.isEmpty { commitAfterScan = true; return }
        if current != nil { activate() }
    }

    func choose(_ item: WindowItem) {
        hold = false
        selected = item.id
        if !multiple { destination = nil }
    }
    func mark(_ item: WindowItem) {
        hold = false
        if let i = marked.firstIndex(of: item.id) { marked.remove(at: i) }
        else if marked.count < 4 { marked.append(item.id) }
        else { feedback("창은 한 번에 4개까지 선택할 수 있어요"); return }
        selected = marked.isEmpty ? item.id : marked.last
        if !multiple { destination = nil }
        if groupLayout.tiles.count != marked.count {
            groupLayout = marked.count == 4 ? .grid : marked.count == 3 ? .focus : .pair
        }
        focus()
    }
    func clearGroup() { marked = []; destination = nil; if !demo { gap = CGFloat(prefs.gap) }; focus() }
    func feedback(_ text: String) {
        feedbackID += 1
        let token = feedbackID
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now()+3.6) { [weak self] in
            if self?.feedbackID == token { self?.message = "" }
        }
    }
    func remember(_ pid: pid_t) {
        guard pid != getpid() else { return }
        history.removeAll { $0 == pid }
        history.insert(pid, at: 0)
        if history.count > 80 { history.removeLast() }
    }
    func setPermission(_ allowed: Bool) {
        guard access != allowed else { return }
        access = allowed
        if !allowed {
            requestID += 1
            loading = false
            commitAfterScan = false
            pendingDelta = 0
            cache = []
            rows = []
            undoStack = []
            sessionUndo = []
            hold = false
            page = .welcome
        }
        syncHotkeys()
    }
    func show(quick delta: Int = 0, preview: Bool = false) {
        requestID += 1
        hold = false
        commitAfterScan = false
        pendingDelta = 0
        scope = .all
        samePID = nil
        marked = []
        destination = nil
        query = ""
        message = ""
        selected = nil
        loading = false
        if demo != preview {
            if preview { sessionUndo = undoStack; undoStack = [] }
            else {
                undoStack = sessionUndo
                gap = CGFloat(prefs.gap)
            }
        }
        demo = preview
        gap = preview ? 0 : CGFloat(prefs.gap)
        deleting = false
        renaming = false
        setID = nil
        if preview {
            page = .deck
            screens = Demo.screens
            mouseScreenID = screens.first?.id
            rows = Demo.items()
            sampleSets = []
            selected = rows.first?.id
            undoStack = []
        } else if access {
            page = .deck
            screens = Display.connected
            let number = Display.mouseScreen()?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            mouseScreenID = number?.uint32Value
            frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            rows = cache.isEmpty ? [] : WindowBridge.ordered(cache, front:frontPID, recency:history)
            hold = delta != 0
            if !rows.isEmpty {
                let i = rows.firstIndex(where: { $0.pid == frontPID && !$0.hidden && !$0.minimized && !$0.remembered })
                if let i { rows.insert(rows.remove(at: i), at: 0) }
                selected = rows.first?.id
                if delta != 0 && (delta < 0 || i != nil) { step(delta) }
            } else { pendingDelta = delta }
            // A quick release can use the warm list. Avoid queueing a full AX scan in front of it.
            if hold && !rows.isEmpty {
                let version = requestID
                DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { [weak self] in
                    guard let self, self.requestID == version, self.page == .deck, !self.busy else { return }
                    self.refresh()
                }
            } else { refresh() }
        } else { page = .welcome }
        focus()
    }
    func refresh(background: Bool = false) {
        guard access, !busy, !demo else { return }
        if background && loading { return }
        requestID += 1
        let token = requestID
        if !background { loading = true }
        let apps = AppInfo.snapshot(), old = cache, recency = history
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        worker.async { [weak self] in
            let result = WindowBridge.scan(apps, previous: old, front: front, recency: recency)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestID == token, self.access else { return }
                self.cache = result
                if background { return }
                self.screens = Display.connected
                self.loading = false
                let wasEmpty = self.rows.isEmpty
                let priorOrder = self.rows.map { $0.id }
                if self.hold && !wasEmpty {
                    self.rows = result.sorted {
                        (priorOrder.firstIndex(of: $0.id) ?? Int.max) < (priorOrder.firstIndex(of: $1.id) ?? Int.max)
                    }
                } else { self.rows = result }
                self.marked.removeAll { id in !result.contains { $0.id == id } }
                if self.groupLayout.tiles.count != self.marked.count {
                    self.groupLayout = self.marked.count == 3 ? .focus : .pair
                }
                if !self.filtered.contains(where: { $0.id == self.selected }) { self.selected = self.filtered.first?.id }
                if self.pendingDelta != 0 {
                    let delta = self.pendingDelta
                    self.pendingDelta = 0
                    let hasFront = self.rows.contains { $0.pid == self.frontPID && !$0.hidden && !$0.minimized && !$0.remembered }
                    self.step(delta > 0 && !hasFront ? delta - 1 : delta)
                }
                if self.commitAfterScan {
                    self.commitAfterScan = false
                    if self.current != nil { self.activate() }
                }
            }
        }
    }

    func cancel() {
        requestID += 1
        loading = false
        commitAfterScan = false
        pendingDelta = 0
        hold = false
        close()
    }
    func goBack() {
        if page == .nameSet { page = renaming ? .library : .deck; message = ""; focus() }
        else if page == .library {
            if deleting { deleting = false; return }
            message = ""
            page = .deck
            focus()
        }
        else if page == .settings { page = settingsReturn; focus() }
        else if page == .guide { page = demo || access ? .deck : .welcome; focus() }
        else if !query.isEmpty { search("") }
        else if !marked.isEmpty { clearGroup() }
        else { cancel() }
    }
    func toggleGap() {
        let steps: [CGFloat] = [0,4,8,12,16]
        gap = steps[((steps.firstIndex(of:gap) ?? 0)+1) % steps.count]
        if demo { return }
        setPreference(\.gap,Int(gap))
    }
    func activate() {
        if multiple { placeGroup(); return }
        guard let row = current else { return }
        let needsRescue = row.lost(screens)
        let moving = destination != nil && destination != row.screen(screens)?.id
        if (needsRescue || moving) && !row.full { transfer(); return }
        run([Placement(window: row, target: row.bounds)], focusOnly: true)
    }
    func bringHere(_ row: WindowItem) {
        guard !row.full else { feedback("전체 화면을 종료한 다음 가져오세요"); return }
        clearGroup()
        choose(row)
        destination = mouseScreenID ?? screens.first?.id
        arrange(.center)
    }
    func transfer() {
        guard let s = targetDisplay, let row = current else { return }
        let rect = row.bounds.isEmpty ? defaultRect(s) : s.transfer(row.bounds, from: row.screen(screens))
        run([Placement(window: row, target: rect)])
    }
    func defaultRect(_ screen: Display) -> CGRect {
        screen.work.insetBy(dx: (screen.work.width * 0.14).rounded(), dy: (screen.work.height * 0.12).rounded())
    }
    func arrange(_ t: Tile) {
        guard !multiple, let row = current, let screen = targetDisplay else { return }
        let rect = t.frame(in: screen.work, current: row.bounds.isEmpty ? defaultRect(screen) : row.bounds, gap: gap)
        run([Placement(window: row, target: rect)])
    }
    func placeGroup() {
        guard let screen = targetDisplay, group.count == groupLayout.tiles.count else { return }
        let moves = zip(group,groupLayout.tiles).map { row,tile in
            Placement(window: row, target: tile.frame(in: screen.work, current: row.bounds, gap: gap))
        }
        run(moves)
    }
    func undo() {
        guard !busy, let actions = undoStack.last else { return }
        run(actions, reverting: true)
    }
    private func run(_ actions: [Placement], focusOnly: Bool = false, reverting: Bool = false) {
        guard !busy, !actions.isEmpty else { return }
        if !focusOnly && !reverting && actions.contains(where: { $0.window.full }) {
            feedback("전체 화면을 종료한 다음 배치하세요"); return
        }
        hold = false
        if demo {
            var old = [Placement]()
            for action in actions {
                guard let i = rows.firstIndex(where: { $0.id == action.window.id }) else { continue }
                let row = rows[i]
                old.append(Placement(window: row, target: row.bounds))
                for j in rows.indices where rows[j].pid == row.pid { rows[j].hidden = false }
                rows[i].minimized = false
                if !focusOnly { rows[i].bounds = action.target }
            }
            if reverting { undoStack.removeLast() }
            else if !focusOnly { undoStack.append(old) }
            if undoStack.count > 12 { undoStack.removeFirst() }
            selected = actions.first?.window.id
            if scope == .recovery || !filtered.contains(where: { $0.id == selected }) { scope = .all; query = "" }
            destination = nil
            feedback(reverting ? "배치를 되돌렸어요" : focusOnly ? "예시 창을 앞으로 가져왔어요" : "예시 창 \(actions.count)개를 배치했어요")
            return
        }
        busy = true
        requestID += 1
        loading = false
        close()
        let displaySnapshot = screens
        worker.async { [weak self] in
            let result = WindowBridge.perform(actions, focusOnly: focusOnly, screens: displaySnapshot)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                if reverting {
                    _ = self.undoStack.popLast()
                } else if !result.previous.isEmpty {
                    self.undoStack.append(result.previous)
                    if self.undoStack.count > 12 { self.undoStack.removeFirst() }
                }
                if let error = result.errors.first { self.toast(error) }
                else if result.adjusted > 0 { self.toast("앱의 크기 제한에 맞춰 배치했어요") }
                self.refresh(background: true)
            }
        }
    }
    func changeSpace(_ direction: Int) {
        if demo { feedback("체험 모드에서는 실제 데스크탑을 전환하지 않아요"); return }
        cancel()
        DispatchQueue.main.asyncAfter(deadline: .now()+0.12) { WindowBridge.space(direction) }
    }
}

enum Demo {
    static let screens = [
        Display(id: 1, name: "MacBook Pro", frame: CGRect(x: 0, y: 0, width: 1600, height: 1000), work: CGRect(x: 0, y: 30, width: 1600, height: 940)),
        Display(id: 2, name: "Studio Display", frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), work: CGRect(x: -1920, y: 25, width: 1920, height: 1030))
    ]
    static func items() -> [WindowItem] {
        func make(_ pid: pid_t, _ name: String, _ title: String, _ path: String, _ rect: CGRect,
                  mini: Bool = false, hidden: Bool = false) -> WindowItem {
            let url = URL(fileURLWithPath:path).resolvingSymlinksInPath()
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            return WindowItem(pid: pid, app: name, title: title, bounds: rect, icon: icon, ax: nil, minimized: mini, hidden: hidden)
        }
        return [
            make(1,"Safari","여행 일정 · 교토의 작은 책방","/Applications/Safari.app",CGRect(x: 170,y: 110,width: 1010,height: 730),mini: true),
            make(2,"Visual Studio Code","DachsDeck — WindowBridge.swift","/Applications/Visual Studio Code.app",CGRect(x: 10,y: 32,width: 1150,height: 935)),
            make(3,"메모","신제품 기획안","/System/Applications/Notes.app",CGRect(x: -1660,y: 205,width: 790,height: 620),hidden: true),
            make(4,"Finder","디자인 리소스","/System/Library/CoreServices/Finder.app",CGRect(x: 1660,y: 65,width: 900,height: 620)),
            make(1,"Safari","Apple Developer Documentation","/Applications/Safari.app",CGRect(x: -1920,y: 48,width: 960,height: 865)),
            make(5,"터미널","DachsDeck — zsh","/System/Applications/Utilities/Terminal.app",CGRect(x: 680,y: 270,width: 800,height: 516))
        ]
    }
}
