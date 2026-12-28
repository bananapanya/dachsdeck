import SwiftUI
import AppKit

enum Scope: String, CaseIterable {
    case all = "전체", recovery = "숨은 창", same = "같은 앱", tabs = "탭"
}

enum Page { case welcome, deck, guide, settings, library, nameSet, rules, commands, inspector, timeline, advanced }
final class DeckModel: ObservableObject {
    let testing = CommandLine.arguments.contains("--check") || CommandLine.arguments.contains("--render-demo")
    @Published var prefs: Preferences
    @Published var settingsTab = SettingsTab.general
    @Published var captureAllowed = false
    @Published var expandedApps = Set<pid_t>()
    var syncPanel:() -> Void = {}
    var clearShots:(() -> Void)?
    @Published var demoOptions = DeckOptions()
    @Published var session = WindowSession()
    private var savedSession = WindowSession()
    var liveFocus:[WindowItem] { savedSession.minimized }
    @Published var aliasText = ""
    @Published var aliasID:UUID?
    @Published var widthText = ""
    @Published var heightText = ""
    @Published var filling:FillRequest?
    /// The picture of the screen shows where its windows would go side by side.
    @Published var spreadPreview = false
    @Published var ratio:Int?
    @Published var savingProfile = false
    @Published var launchProfile = false
    @Published var paused = false
    var presentPanel:() -> Void = {}
    var launching = Set<String>()
    /// The row the pointer just chose, which the list must not scroll.
    var clicked:UUID?
    var appearanceChanged:() -> Void = {}
    let updater = DeckUpdater()
    var fileDialog = false
    @Published var login = LoginState.off
    @Published var loginBusy = false
    @Published var loginError = ""
    var settingsReturn: Page = .deck
    @Published var recording: DeckCommand? { didSet { transferKey = nil; basicRecording = nil } }
    @Published var basicRecording: BasicSlot?
    @Published var transferKey: KeyTransfer?
    @Published var demoInputs = InputSettings(commands:CommandMap(enabled:true))
    @Published var demoBackup: InputSettings?
    @Published var inputTab = InputTab.shortcuts
    @Published var scrollActive = false
    @Published var lastScroll: ScrollDevice?
    var syncScroll: () -> Void = {}
    @Published var remapState = RemapState.off
    @Published var inputSourceKey: RemapKey?
    var syncRemap: () -> Void = {}
    @Published var ruleID: String?
    @Published var demoRules = WindowRules()
    @Published var excludedWindows = Set<UUID>()
    @Published var demoExcluded = Set<UUID>()
    var automation = WindowAutomation()
    var panelVisible: () -> Bool = { false }
    var scanningBackground = false
    @Published var demoSlots = [Int:AppSlot]()
    @Published var rival: String?
    @Published var launchers = [WindowItem]()
    var launcherScores = [UUID:Int]()
    @Published var tabHits = [BrowserTab]()
    var tabScores = [UUID:Int]()
    var tabs = [BrowserTab]()
    var tabsRead = false
    @Published var tabsLoading = false
    var tabsID = 0
    /// The self-check replaces this, so it never touches a real browser.
    var readTabs: ([WindowItem],[BrowserTab]) -> (tabs:[BrowserTab],complete:Bool) = { WindowBridge.tabs($0,known:$1) }
    /// Windows that were asked to close. Their apps need a moment, so a scan in between must not list them again.
    var leaving = Set<UUID>()
    /// Windows that should be gone by the next scan. One that is still there gets a note.
    var unconfirmed = Set<UUID>()
    /// While a switch goes on after quitting an app, the list takes the keys back from the app that follows.
    var keyUntil = Date.distantPast
    /// The self-check replaces this: its own windows have to be closed on the main thread.
    var closeWindow: (WindowItem) -> Bool = { WindowBridge.requestClose($0) }
    var catalog = [InstalledApp]() {
        didSet { catalogAliases = Dictionary(catalog.map { ($0.bundle,$0.aliases) },uniquingKeysWith:{ first,_ in first }) }
    }
    private(set) var catalogAliases = [String:[String]]()
    var catalogDate = Date.distantPast
    var catalogBusy = false
    init() {
        let values = testing ? Preferences() : Preferences.read(.standard)
        prefs = values
        gap = CGFloat(values.gap)
        if !testing { savedSets = Shelf.load(.standard) }
    }
    @Published var page: Page = .welcome
    @Published var demo = false
    @Published var access = false
    @Published var permission = ControlPermission.current
    @Published var reach = ControlReach()
    /// Input can only be changed on its way to other apps when every app is allowed.
    var filtersInput: Bool { access && !reach.limited }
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
    @Published var demoOrder = WindowOrder.recent
    @Published var quick: QuickSwitch? {
        didSet {
            if quick == nil { clearShots?(); clearShots = nil }
            if (oldValue == nil) != (quick == nil) { syncPanel() }
        }
    }
    var hold: Bool {
        get { quick != nil }
        set {
            if newValue && quick == nil { quick = QuickSwitch() }
            if !newValue && quick != nil { quick = nil; pendingDelta = 0 }
        }
    }
    @Published var failedKeys = [String]()
    @Published var gap: CGFloat = 0
    var close: () -> Void = {}
    var focus: () -> Void = {}
    var request: () -> Void = {}
    /// Connects every input listener anew. `syncHotkeys` leaves those that already run.
    var reconnect: () -> Void = {}
    var syncHotkeys: () -> Void = {}
    var toast: (String) -> Void = { _ in }
    var cache = [WindowItem]()
    private var history = [pid_t]()
    private var sessionUndo = [[Placement]]()
    let worker = DispatchQueue(label: "DachsDeck.window", qos: .userInitiated)
    var requestID = 0
    private var feedbackID = 0
    private var pendingDelta = 0
    var frontPID: pid_t?
    var current: WindowItem? {
        guard let selected else { return nil }
        if let row = rows.first(where:{ $0.id == selected }) ?? launchers.first(where:{ $0.id == selected }) { return row }
        // Views ask for this many times per redraw, so only the one tab becomes a row.
        guard options.tabs, let tab = tabHits.first(where:{ $0.id == selected }) else { return nil }
        return rows.first { $0.id == tab.window }.map(tab.row)
    }
    /// What an action applies to: the selected window, or the one that holds the selected tab.
    var subject: WindowItem? { current.map(holder) }
    var group: [WindowItem] { marked.compactMap { id in rows.first { $0.id == id } } }
    var multiple: Bool { group.count >= 2 }
    var frontWindow: WindowItem? {
        rows.first { $0.pid == frontPID && !$0.hidden && !$0.minimized && !$0.remembered && !$0.lost(screens) }
    }
    var subjects: [WindowItem] {
        if let filling { return [filling.anchor] + [subject].compactMap { $0 } }
        if hold {
            let moves = switchMoves
            if !moves.isEmpty { return moves.map(\.window) }
        }
        return multiple ? group : [subject].compactMap { $0 }
    }
    var targetDisplay: Display? {
        if let filling { return filling.screen }
        if hold { return switchScreen }
        if let dest = screens.first(where: { $0.id == destination }) { return dest }
        return subjects.first?.screen(screens) ?? screens.first(where: { $0.id == mouseScreenID }) ?? screens.first
    }
    var filtered: [WindowItem] {
        // Every open tab, in the order of its window. A window is not listed here, so nothing else mixes in.
        if scope == .tabs { return tabRows }
        var items = switchCandidates(candidates(scope))
        if let filling {
            items.removeAll { $0.id == filling.anchor.id || $0.full || $0.remembered }
        }
        let sort = order
        if query.isEmpty && sort == .recent { return groupRows(items) }
        let found = items.compactMap { row -> (score: Int, key: String, row: WindowItem)? in
            let fields = [row.app, row.title, session.aliases[row.id] ?? "", row.status(screens) ?? "", row.screen(screens)?.name ?? ""] + aliases(row)
            guard let score = Search.score(query, fields: fields) else { return nil }
            return (score, sort.key(row,screens:screens), row)
        }.sorted { a,b in
            if a.score != b.score { return a.score > b.score }
            return a.key.localizedStandardCompare(b.key) == .orderedAscending
        }
        // Apps to open come before tabs that match equally well, because there are only ever a few.
        let more = (launchers.map { (score:launcherScores[$0.id] ?? 0,row:$0) } + tabRows.map { (score:tabScores[$0.id] ?? 0,row:$0) })
            .enumerated().sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }.map(\.element)
        guard !more.isEmpty, !query.isEmpty, !hold, filling == nil, marked.isEmpty, scope == .all else { return groupRows(found.map(\.row)) }
        // An open window wins over a tab or an app to open, unless it only matched by scattered letters.
        let strong = found.filter { hit in hit.score >= 32 || !more.contains { $0.score > hit.score } }
        let weak = found.filter { hit in !strong.contains { $0.row.id == hit.row.id } }
        return (strong.map(\.row) + more.map(\.row)) + weak.map(\.row)
    }
    func candidates(_ group: Scope) -> [WindowItem] {
        switch group {
        case .all: return rows
        case .recovery: return rows.filter { $0.recoverable(screens) }
        case .same: return rows.filter { $0.pid == (samePID ?? current?.pid) }
        case .tabs: return []
        }
    }
    func filter(_ s: Scope) {
        hold = false
        if s == .tabs {
            guard options.tabs else { feedback("설정 → 일반에서 ‘브라우저 탭도 검색’을 켜면 탭을 볼 수 있습니다"); return }
            // Tabs are not placed together, so a group chosen before would be placed unseen.
            if !marked.isEmpty { clearGroup() }
            filling = nil
        }
        if s == .same { samePID = current?.pid ?? frontPID ?? rows.first?.pid }
        else { samePID = nil }
        scope = s
        findTabs()
        loadTabs()
        selected = filtered.first?.id
        destination = nil
        focus()
    }
    func search(_ text: String) {
        guard query != text else { return }
        hold = false
        query = text
        findLaunchers()
        findTabs()
        loadTabs()
        selected = filtered.first?.id
        destination = nil
    }
    func step(_ delta: Int) {
        let items = filtered
        if loading && rows.isEmpty { pendingDelta += delta; return }
        if items.isEmpty { selected = nil; return }
        if let i = Cycle.index(current: items.firstIndex { $0.id == selected }, delta: delta, count: items.count) {
            selected = items[i].id
            if !multiple { destination = nil }
        }
    }
    func release() {
        guard let state = quick else { return }
        if loading && (rows.isEmpty || state.hasLayout) {
            quick?.waiting = true
            return
        }
        let error = switchError
        let moves = switchMoves
        hold = false
        if let error { feedback(error); return }
        if !state.hasLayout { activate() }
        else if moves.isEmpty { feedback("배치할 창을 다시 확인하세요") }
        else if moves.count == 1, let screen = Display.best(for:moves[0].target,in:screens) {
            placeSingle(moves[0],tile:state.tile,on:screen)
        } else { run(moves,exchange:state.swapping) }
    }

    func choose(_ item: WindowItem) {
        hold = false
        selected = item.id
        if !multiple { destination = nil }
    }
    func mark(_ item: WindowItem) {
        guard item.launch == nil else { feedback("앱을 먼저 열어야 함께 배치할 수 있습니다"); return }
        guard item.tab == nil else { feedback("함께 배치하려면 탭 대신 창을 선택하세요"); return }
        hold = false
        filling = nil
        ratio = nil
        if let i = marked.firstIndex(of: item.id) { marked.remove(at: i) }
        else if marked.count < 4 { marked.append(item.id) }
        else { feedback("한 번에 최대 4개까지 선택할 수 있습니다"); return }
        selected = marked.isEmpty ? item.id : marked.last
        if !multiple { destination = nil }
        if groupLayout.tiles.count != marked.count {
            groupLayout = marked.count == 4 ? .grid : marked.count == 3 ? .focus : .pair
        }
        focus()
    }
    func clearGroup() { ratio = nil; marked = []; destination = nil; if !demo { gap = CGFloat(prefs.gap) }; focus() }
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
            scanningBackground = false
            loading = false
            pendingDelta = 0
            cache = []
            automation = WindowAutomation()
            excludedWindows = []
            reach = ControlReach()
            forgetTabs()
            leaving = []
            unconfirmed = []
            rows = []
            undoStack = []
            sessionUndo = []
            session = WindowSession()
            savedSession = WindowSession()
            filling = nil
            recording = nil
            hold = false
            page = .welcome
        }
        syncHotkeys()
    }
    func setReach(_ next: ControlReach) {
        guard reach != next else { return }
        let changed = reach.limited != next.limited
        reach = next
        // Listeners stay deaf while only some apps are allowed, and may stay so afterwards. Drop or connect them again.
        if changed { reconnect() }
    }
    func show(quick delta: Int = 0, preview: Bool = false, sameApp: Bool = false) {
        requestID += 1
        scanningBackground = false
        hold = false
        pendingDelta = 0
        recording = nil
        scope = .all
        samePID = nil
        marked = []
        destination = nil
        query = ""
        launchers = []
        forgetTabs()
        message = ""
        selected = nil
        loading = false
        filling = nil
        spreadPreview = false
        ratio = nil
        if demo != preview {
            if preview { sessionUndo = undoStack; undoStack = []; savedSession = session }
            else {
                session = savedSession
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
            session = WindowSession()
            demoOptions = prefs.options ?? DeckOptions()
            demoOrder = .recent
            demoInputs = InputSettings(commands:CommandMap(enabled:true))
            demoBackup = nil
            demoRules = WindowRules()
            demoExcluded = []
            demoSlots = Demo.slots
            screens = Demo.screens
            mouseScreenID = screens.first?.id
            rows = Demo.items()
            tabs = Demo.tabs(rows)
            sampleSets = []
            selected = rows.first?.id
            undoStack = []
        } else if access {
            page = .deck
            loadCatalog()
            screens = Display.connected
            let number = Display.mouseScreen()?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            mouseScreenID = number?.uint32Value
            frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            rows = cache.isEmpty ? [] : WindowBridge.ordered(cache, front:frontPID, recency:history)
            if let id = frontWindow?.id, let i = rows.firstIndex(where: { $0.id == id }) {
                rows.insert(rows.remove(at:i),at:0)
            }
            if delta != 0 {
                loading = rows.isEmpty
                beginSwitch(delta,origin:frontWindow,sameApp:sameApp)
            } else { selected = filtered.first?.id }
            // A quick release can use the warm list. Avoid queueing a full AX scan in front of it.
            if hold && !rows.isEmpty {
                let version = requestID
                DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { [weak self] in
                    guard let self, self.requestID == version, self.page == .deck, !self.busy else { return }
                    self.refresh()
                }
            } else { refresh() }
        } else { page = .welcome }
        appearanceChanged()
        focus()
    }
    func refresh(background: Bool = false) {
        guard access, !busy, !demo else { return }
        if background && (loading || scanningBackground) { return }
        scanningBackground = background
        requestID += 1
        let token = requestID
        if !background { loading = true }
        let apps = AppInfo.snapshot(), old = cache, recency = history
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        worker.async { [weak self] in
            let result = WindowBridge.scan(apps, previous: old, front: front, recency: recency)
            let reach = ControlReach.now(apps)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requestID == token, self.access else { return }
                self.scanningBackground = false
                self.setReach(reach)
                self.cache = result
                let connected = Display.connected
                let rules = self.prefs.rules ?? WindowRules()
                let moves = self.automation.plan(rows:result,screens:connected,rules:rules,gap:CGFloat(self.prefs.gap),
                                                 background:background && !self.panelVisible())
                if background {
                    if !moves.isEmpty { self.run(moves,automatic:connected) }
                    return
                }
                self.screens = connected
                self.acceptScan(result)
            }
        }
    }

    func acceptScan(_ found: [WindowItem]) {
        let result = leaving.isEmpty ? found : found.filter { !leaving.contains($0.id) }
        loading = false
        let wasEmpty = rows.isEmpty
        if hold && !wasEmpty {
            let index = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($0.element.id,$0.offset) })
            rows = result.sorted { (index[$0.id] ?? Int.max) < (index[$1.id] ?? Int.max) }
        } else { rows = result }
        // The windows are new, so read their tabs again if a search is open. The ones shown stay until then.
        tabsRead = false
        findTabs()
        loadTabs()
        marked.removeAll { id in !result.contains { $0.id == id } }
        if groupLayout.tiles.count != marked.count {
            groupLayout = marked.count == 3 ? .focus : .pair
        }
        if filling != nil && filtered.isEmpty && query.isEmpty {
            filling = nil
            destination = nil
            if !demo { cancel(); return }
        }
        if hold && wasEmpty {
            quick?.origin = frontWindow?.id
            selected = filtered.first { $0.id == quick?.origin }?.id
        } else if !filtered.contains(where: { $0.id == selected }) {
            // Never redirect a pending layout to another window if the highlighted one vanished.
            if hold && selected != nil {
                hold = false
                feedback("선택한 창이 닫혀 전환을 취소했습니다")
            }
            selected = filtered.first?.id
        }
        if pendingDelta != 0 {
            let delta = pendingDelta
            pendingDelta = 0
            step(delta)
        }
        if let filling, !result.contains(where:{ $0.id == filling.anchor.id }) || !screens.contains(filling.screen) {
            self.filling = nil
            destination = nil
        }
        if hold { syncPanel() }
        if quick?.waiting == true { release() }
        if !unconfirmed.isEmpty {
            let stuck = result.first { unconfirmed.contains($0.id) }
            unconfirmed = []
            if let stuck { feedback("‘\(stuck.app)’ 창이 아직 열려 있습니다 · 저장 여부를 묻고 있을 수 있습니다") }
        }
    }

    func didHide() {
        recording = nil
        filling = nil
        // The list closed before the look that follows a close. Take it now, or the next list starts with that window.
        if !leaving.isEmpty && !demo {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { [weak self] in
                guard let self, !self.panelVisible() else { return }
                self.refresh(background:true)
            }
        }
        leaving = []
        unconfirmed = []
        forgetTabs()
        guard demo else { return }
        demo = false
        session = savedSession
        appearanceChanged()
        undoStack = sessionUndo
        rows = []
        screens = []
        demoRules = WindowRules()
        demoExcluded = []
    }
    func cancel() {
        requestID += 1
        scanningBackground = false
        loading = false
        pendingDelta = 0
        hold = false
        close()
    }
    func goBack() {
        if capturingKey { recording = nil; message = "" }
        else if page.isSettings { page = settingsReturn; message = ""; focus() }
        else if page == .timeline || page == .inspector { page = .deck; message = ""; focus() }
        else if page == .nameSet { page = renaming ? .library : .deck; message = ""; focus() }
        else if page == .library {
            if deleting { deleting = false; return }
            message = ""
            page = .deck
            focus()
        }
        else if page == .guide { page = demo || access ? .deck : .welcome; focus() }
        else if !query.isEmpty { search("") }
        else if filling != nil { filling = nil; destination = nil; if !demo { cancel() } }
        else if !marked.isEmpty { clearGroup() }
        else { cancel() }
    }
    func setGap(_ value: Int) {
        gap = CGFloat(value)
        if !demo { setPreference(\.gap,value) }
    }
    func activate() {
        if multiple { placeGroup(); return }
        guard let row = subject else { return }
        if row.launch != nil { openApp(row); return }
        if let filling { completeFill(filling,with:row); return }
        let needsRescue = row.lost(screens)
        let moving = destination != nil && destination != row.screen(screens)?.id
        if (needsRescue || moving) && !row.full { transfer(); return }
        run([Placement(window: row, target: row.bounds)], focusOnly: true)
    }
    func bringHere(_ row: WindowItem) {
        if row.launch != nil { openApp(row,tile:.center); return }
        guard !row.full else { feedback("전체 화면을 종료한 다음 가져오세요"); return }
        clearGroup()
        choose(row)
        destination = mouseScreenID ?? screens.first?.id
        arrange(.center)
    }
    func transfer() {
        guard let s = targetDisplay, let row = subject, row.launch == nil else { return }
        let move = carried(row,to:s)
        run([Placement(window: row, target: move.frame)],tile:move.tile)
    }
    /// Where a window goes on another display. One that fills a tile, such as a left half, fills the same tile
    /// there. Any other keeps its size and its place relative to the screen.
    func carried(_ row: WindowItem, to target: Display) -> (frame:CGRect,tile:Tile?) {
        guard !row.bounds.isEmpty else { return (target.defaultRect,nil) }
        let source = row.screen(screens)
        if let source, source.id != target.id,
           let tile = placement(row)?.tile ?? Tile.match(row.bounds,in:source.work,gap:gap), tile != .center {
            return (tile.frame(in:target.work,current:row.bounds,gap:gap),tile)
        }
        return (target.transfer(row.bounds,from:source),nil)
    }
    func arrange(_ t: Tile) {
        guard !multiple, let row = subject, let screen = targetDisplay else { return }
        if row.launch != nil { openApp(row,tile:t); return }
        let rect = t.frame(in: screen.work, current: row.bounds.isEmpty ? screen.defaultRect : row.bounds, gap: gap)
        placeSingle(Placement(window:row,target:rect),tile:t,on:screen)
    }
    /// Any rectangle drawn on the screen map, as a fraction of the usable area.
    func arrange(unit: CGRect) {
        guard !multiple, let row = subject, let screen = targetDisplay else { return }
        guard row.launch == nil else { feedback("앱을 먼저 여세요"); return }
        placeSingle(Placement(window:row,target:Tile.frame(unit,in:screen.work,gap:gap)),tile:nil,on:screen)
    }
    func placeGroup() {
        run(groupMoves)
    }
    func swapGroup() {
        let pair = group
        guard pair.count == 2 else { feedback("맞바꿀 창 두 개를 선택하세요"); return }
        let moves = Placement.exchange(pair[0],pair[1],screens:screens)
        guard !moves.isEmpty else { feedback("전체 화면이 아니고 위치나 크기가 다른 두 창을 고르세요"); return }
        run(moves,exchange:true)
    }
    func undo() {
        guard !busy, let actions = undoStack.last else { return }
        run(actions, reverting: true)
    }
    func run(_ actions: [Placement], focusOnly: Bool = false, reverting: Bool = false, exchange: Bool = false,
             automatic: [Display]? = nil, suggestion:FillRequest? = nil, partner:WindowItem? = nil, tile:Tile? = nil,
             still: Bool = false, lead: UUID? = nil) {
        guard !busy, !actions.isEmpty else { return }
        // Only this run shows the tab. Undoing it later must not switch tabs again.
        let tab = actions.lazy.compactMap(\.window.tab).first
        var actions = actions
        for i in actions.indices { actions[i].window.tab = nil }
        if !focusOnly && !reverting && actions.contains(where: { $0.window.full }) {
            feedback("전체 화면을 종료한 다음 배치하세요"); return
        }
        hold = false
        filling = nil
        if !focusOnly { session.pair = nil }
        let linking = partner.map { [Placement(window:$0,target:$0.bounds)] + actions } ?? actions
        let linkable = options.linked && !focusOnly && !exchange && !reverting && automatic == nil &&
            linking.count == 2 && screens.contains { screen in linking.allSatisfy { screen.work.contains($0.target) } }
        let pair = linkable ? LinkedPair(linking) : nil
        if demo {
            var old = [Placement]()
            for action in actions {
                guard let i = rows.firstIndex(where: { $0.id == action.window.id }) else { continue }
                let row = rows[i]
                old.append(Placement(window: row, target: row.bounds))
                for j in rows.indices where rows[j].pid == row.pid { rows[j].hidden = false }
                rows[i].minimized = false
                if !focusOnly { rows[i].bounds = action.target; settle(action,tile,landed:action.target) }
            }
            if let tab { showSample(tab) }
            if reverting { undoStack.removeLast() }
            else if !focusOnly { undoStack.append(old) }
            if undoStack.count > 12 { undoStack.removeFirst() }
            if !focusOnly { session.pair = pair }
            selected = actions.first?.window.id
            if scope == .recovery || !filtered.contains(where: { $0.id == selected }) { scope = .all; query = "" }
            destination = nil
            feedback(reverting ? "배치 되돌리기 완료" : focusOnly ? (tab == nil ? "창 전환 완료" : "탭 전환 완료") : "창 \(actions.count)개 배치 완료")
            if let suggestion { suggest(suggestion) }
            return
        }
        busy = true
        requestID += 1
        scanningBackground = false
        loading = false
        if automatic == nil { close() }
        let displaySnapshot = automatic ?? screens
        worker.async { [weak self] in
            let result = WindowBridge.perform(actions, focusOnly: focusOnly, screens: displaySnapshot, exchange:exchange,
                                              quiet:automatic != nil, tab:tab?.node, still:still, lead:lead)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                guard self.access else { return }
                if !focusOnly {
                    for action in actions { self.settle(action,tile,landed:result.landed[action.window.id]) }
                }
                if reverting {
                    _ = self.undoStack.popLast()
                } else if !result.previous.isEmpty {
                    self.remember(result.previous)
                }
                if let error = result.errors.first { self.toast(error) }
                else if result.adjusted > 0 { self.toast("앱의 크기 제한에 맞춰 배치됨") }
                else if automatic != nil && !result.previous.isEmpty { self.toast("창 \(result.previous.count)개 자동 배치 · 패널에서 ⌘Z로 되돌리기") }
                if result.errors.isEmpty && result.adjusted == 0 {
                    if !focusOnly { self.session.pair = pair }
                    if let suggestion, !self.panelVisible() {
                        self.suggest(suggestion)
                        return
                    }
                }
                self.refresh(background: !self.panelVisible())
            }
        }
    }
    private func settle(_ action:Placement, _ tile:Tile?, landed:CGRect?) {
        let row = action.window
        if let tile, let landed { notePlaced(row,tile:tile,before:row.bounds,landed:landed) }
        else { session.placed[row.id] = nil }
        // An app that rounds sizes to its own grid lands close by. One that refused the size did not take the aim.
        let took = landed.map { abs($0.width-action.target.width) <= 24 && abs($0.height-action.target.height) <= 24 } == true
        session.aimed[row.id] = took ? landed.map { Aim(target:action.target,landed:$0) } : nil
    }
    func remember(_ changes:[Placement]) {
        undoStack.append(changes)
        if undoStack.count > 12 { undoStack.removeFirst() }
    }
    func openMissionControl() {
        if demo { feedback("예시 모드에서는 Mission Control을 열지 않습니다"); return }
        cancel()
        DispatchQueue.main.asyncAfter(deadline: .now()+0.12) {
            let url = URL(fileURLWithPath:"/System/Applications/Mission Control.app")
            NSWorkspace.shared.openApplication(at:url,configuration:.init()) { _,_ in }
        }
    }
}

enum Demo {
    static let slots = [1:AppSlot(bundle:"demo.Safari",name:"Safari"),2:AppSlot(bundle:"demo.Visual Studio Code",name:"Visual Studio Code"),
                        3:AppSlot(bundle:"demo.터미널",name:"터미널")]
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
    static func tabs(_ rows: [WindowItem]) -> [BrowserTab] {
        [(0,["여행 일정 · 교토의 작은 책방","교토 3월 날씨","교토역 근처 지도"]),
         (4,["Apple Developer Documentation","Swift Evolution","교토 숙소 비교"])].flatMap { index,titles in
            titles.enumerated().map { BrowserTab(window:rows[index].id,node:nil,title:$1,current:$0 == 0) }
        }
    }
}

extension DeckModel {
    /// Practice windows change tabs the way a browser does, title included.
    private func showSample(_ tab: BrowserTab) {
        guard let i = rows.firstIndex(where:{ $0.id == tab.window }) else { return }
        rows[i].title = tab.title
        tabs = tabs.map { $0.window == tab.window ? BrowserTab(id:$0.id,window:$0.window,node:nil,title:$0.title,current:$0.id == tab.id) : $0 }
        findTabs()
    }
    func commandNotice(_ text:String) {
        if demo || panelVisible() { feedback(text) } else { toast(text) }
    }

    // Panel commands target the selection. A global command checks the live focused AX window
    // instead of guessing from the last panel selection or a stale front-to-back order.
    func executeDirect(_ command:DeckCommand) {
        guard !busy else { return }
        hold = false
        if case .favorite(let number) = command { openSlot(number); return }
        if command == .undo {
            if !demo { screens = Display.connected }
            if undoStack.isEmpty { commandNotice("되돌릴 배치 없음") } else { undo() }
            return
        }
        if demo || panelVisible() {
            applyCommand(command,focused:subject,windows:rows)
            return
        }
        guard access, WindowBridge.permitted else { setPermission(false); return }
        let apps = AppInfo.snapshot(), old = cache, recency = history
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let displays = Display.connected
        let pointer = Display.mouseScreen()?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        requestID += 1
        let token = requestID
        scanningBackground = false
        loading = false
        busy = true
        worker.async { [weak self] in
            let focused: WindowItem?
            let windows: [WindowItem]
            if command.needsList {
                let initial = pid.flatMap(WindowBridge.focusedWindow)
                windows = WindowBridge.scan(apps,previous:old,front:pid,recency:recency)
                if let initial, let current = pid.flatMap(WindowBridge.focusedWindow), CFEqual(initial,current) {
                    focused = windows.first { row in row.pid == pid && row.ax.map { CFEqual($0,current) } == true }
                } else { focused = nil }
            } else {
                // One-window commands should not wait for every document in the front app.
                focused = apps.first(where:{ $0.pid == pid }).flatMap { WindowBridge.focusedItem($0,previous:old) }
                windows = []
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                guard self.requestID == token, self.access, !self.demo, !self.panelVisible(), displays == Display.connected,
                      pid == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
                if command.needsList { self.cache = windows }
                self.screens = displays
                self.mouseScreenID = pointer?.uint32Value
                self.gap = CGFloat(self.prefs.gap)
                self.applyCommand(command,focused:focused,windows:windows)
            }
        }
    }

    /// Names the app when the only problem is that it was not allowed.
    func refusal(_ app: NSRunningApplication?) -> String? {
        guard !demo, let app, let id = app.bundleIdentifier else { return nil }
        let info = AppInfo(pid:app.processIdentifier,name:app.localizedName ?? id,icon:nil,hidden:false,bundleID:id)
        return ControlReach.now([info]).blocked[id].map { "‘\($0)’ 앱이 허용되지 않아 창을 움직일 수 없습니다" }
    }
    private func applyCommand(_ command:DeckCommand, focused:WindowItem?, windows:[WindowItem]) {
        switch command {
        case .workset(let id):
            guard let item = library.first(where:{ $0.id == id }) else { commandNotice("저장한 배치를 확인하세요"); return }
            applySet(item,windows:windows)
            return
        case .gather: gather(windows); return
        // In the list the screen is the one its picture shows, which may have been chosen there.
        case .spread: spread(focused,windows:windows,on:demo || panelVisible() ? targetDisplay : nil); return
        case .concentrate:
            toggleFocus((demo || panelVisible()) && !marked.isEmpty ? group : [focused].compactMap { $0 },windows:windows)
            return
        default: break
        }
        guard let row = focused else { commandNotice(refusal(NSWorkspace.shared.frontmostApplication) ?? "현재 창을 확인할 수 없습니다"); return }
        guard !row.full else { commandNotice("전체 화면을 먼저 종료하세요"); return }
        if row.launch != nil {
            if case .tile(let tile) = command { openApp(row,tile:tile) } else { commandNotice("앱을 먼저 여세요") }
            return
        }
        guard demo || panelVisible() || row.canAutoPlace else { commandNotice("선택할 수 있는 일반 창 없음"); return }
        let previous = windows.first {
            $0.id != row.id && $0.canAutoPlace && !$0.lost(screens) && (demo || $0.rank < 100000) && !excludedFromSwitch($0)
        }
        let source = row.screen(screens)
        let pointer = screens.first { $0.id == mouseScreenID }
        guard let display = source ?? pointer ?? screens.first else { return }
        let bounds = row.bounds.isEmpty ? display.defaultRect : row.bounds
        switch command {
        case .neighbor(let direction):
            let candidates = windows.filter { !$0.lost(screens) && !excludedFromSwitch($0) && (demo || $0.rank < 100000) }
            guard let next = direction.nearest(to:row,in:candidates) else { commandNotice("이 방향에 창 없음"); return }
            run([Placement(window:next,target:next.bounds)],focusOnly:true)
        case .zoom: zoom(row,on:display)
        case .grow,.shrink:
            // A terminal lands beside the line it was sent to, on its own grid of letters. Count on from the line,
            // or the next step would ask for the same size again and the sides would no longer count as on the edge.
            let from = session.aimed[row.id].flatMap { WindowBridge.close($0.landed,bounds) ? $0.target : nil } ?? bounds
            guard let target = Display.step(from,in:display.work,gap:gap,grow:command == .grow) else {
                commandNotice(command == .grow ? "더 키울 수 없습니다" : "더 줄일 수 없습니다"); return
            }
            run([Placement(window:row,target:target,basis:from)])
        case .tile(let tile):
            let (next,target) = repeated(tile,row,on:display)
            placeSingle(Placement(window:row,target:target,centered:tile == .center),tile:next,on:display)
        case .here:
            guard let pointer else { commandNotice("포인터가 있는 화면을 찾을 수 없습니다"); return }
            run([Placement(window:row,target:Tile.center.frame(in:pointer.work,current:bounds))])
        case .nextDisplay,.previousDisplay:
            guard screens.count > 1, let index = screens.firstIndex(of:display) else {
                commandNotice("연결된 다른 모니터 없음"); return
            }
            let offset = command == .nextDisplay ? 1 : screens.count - 1
            let move = carried(row,to:screens[(index + offset) % screens.count])
            run([Placement(window:row,target:move.frame)],tile:move.tile)
        case .previousWindow,.swap,.pair,.stack:
            guard let previous else { commandNotice("이전 창 없음"); return }
            if command == .previousWindow {
                run([Placement(window:previous,target:previous.bounds)],focusOnly:true)
            } else if command == .swap {
                let actions = Placement.exchange(row,previous,screens:screens)
                guard !actions.isEmpty else { commandNotice("두 창의 위치와 크기를 확인하세요"); return }
                run(actions,exchange:true)
            } else {
                let layout:GroupLayout = command == .pair ? .pair : .split
                run(zip([row,previous],layout.tiles).map { item,tile in
                    Placement(window:item,target:tile.frame(in:display.work,current:item.bounds,gap:gap))
                })
            }
        default: break
        }
    }
}
