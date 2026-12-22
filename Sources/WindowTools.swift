import AppKit
import Carbon.HIToolbox

enum DeckTheme:String, CaseIterable, Codable {
    case system = "시스템", light = "라이트", dark = "다크"
    var appearance:NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named:.aqua)
        case .dark: return NSAppearance(named:.darkAqua)
        }
    }
}
struct DeckOptions:Equatable, Codable {
    var theme = DeckTheme.system
    var style:SwitchStyle?
    var grouping:GroupMode?
    var previews:Bool?
    var displayOnly = false
    var outline = true
    var suggest = false
    var linked = false
    var autoUpdate = false
    /// Move and resize windows by dragging with ⌃⌥ held.
    var grab = true
    /// Keep the default placement keys even while another window manager runs.
    var shareKeys = false
    /// Offer browser tabs in search.
    var tabs = true
}
extension DeckOptions {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        theme = c.value(.theme,or:theme)
        style = c.optional(.style)
        grouping = c.optional(.grouping)
        previews = c.optional(.previews)
        displayOnly = c.value(.displayOnly,or:displayOnly)
        outline = c.value(.outline,or:outline)
        suggest = c.value(.suggest,or:suggest)
        linked = c.value(.linked,or:linked)
        autoUpdate = c.value(.autoUpdate,or:autoUpdate)
        grab = c.value(.grab,or:grab)
        shareKeys = c.value(.shareKeys,or:shareKeys)
        tabs = c.value(.tabs,or:tabs)
    }
}

struct FillRequest {
    let anchor:WindowItem
    let screen:Display
    let other:Tile
    let gap:CGFloat
}

/// The last tile a window received, so the same key can step to the next size or back.
struct Placed {
    let tile:Tile
    let frame:CGRect
    let before:CGRect
}

/// Where the last placement meant a window to be, and where its app let it land.
struct Aim {
    let target:CGRect
    let landed:CGRect
}

struct WindowSession {
    var aliases = [UUID:String]()
    var placed = [UUID:Placed]()
    var aimed = [UUID:Aim]()
    var zoomed = [UUID:CGRect]()
    var minimized = [WindowItem]()
    var pair:LinkedPair?
}

enum WindowAction {
    case minimize, hide, close
}

extension DeckModel {
    var options:DeckOptions { demo ? demoOptions : prefs.options ?? DeckOptions() }
    func configure<T>(_ field:WritableKeyPath<DeckOptions,T>, _ value:T) {
        var next = options
        next[keyPath:field] = value
        if demo { demoOptions = next; appearanceChanged() }
        else { setPreference(\.options,next) }
        if !next.linked { session.pair = nil }
    }
    func name(_ row:WindowItem) -> String { session.aliases[row.id] ?? row.title }
    func inspect(_ row:WindowItem) {
        guard row.launch == nil else { return }
        let window = holder(row)
        // What was typed matched the tab, and may hide the window it belongs to. So does the list of tabs.
        if row.tab != nil { search(""); if scope == .tabs { filter(.all) } }
        choose(window)
        aliasID = window.id
        aliasText = session.aliases[window.id] ?? ""
        widthText = String(Int(window.bounds.width))
        heightText = String(Int(window.bounds.height))
        message = ""
        page = .inspector
    }
    func saveAlias() {
        guard let id = aliasID, rows.contains(where:{ $0.id == id }) else { feedback("창이 닫혔습니다"); return }
        let value = String(aliasText.trimmingCharacters(in:.whitespacesAndNewlines).prefix(32))
        session.aliases[id] = value.isEmpty ? nil : value
        goBack()
        if !query.isEmpty { search("") }
        selected = id
    }
    func resizeWindow() {
        guard let row = rows.first(where:{ $0.id == aliasID }), !row.full,
              let screen = row.screen(screens) ?? targetDisplay,
              let width = Int(widthText), let height = Int(heightText),
              width >= 70, height >= 45, CGFloat(width) <= screen.work.width, CGFloat(height) <= screen.work.height else {
            feedback("선택한 화면 안에 들어가는 크기를 pt 단위로 입력하세요")
            return
        }
        let rect = Display.fit(CGSize(width:width,height:height),around:CGPoint(x:row.bounds.midX,y:row.bounds.midY),in:screen.work)
        page = .deck
        run([Placement(window:row,target:rect)])
    }
    func manage(_ row:WindowItem, _ action:WindowAction) {
        guard !busy, demo || access else { return }
        hold = false
        if demo {
            switch action {
            case .minimize:
                if let index = rows.firstIndex(where:{ $0.id == row.id }) { rows[index].minimized = true }
            case .hide:
                for index in rows.indices where rows[index].pid == row.pid { rows[index].hidden = true }
            case .close:
                rows.removeAll { $0.id == row.id }
                marked.removeAll { $0 == row.id }
            }
            selected = filtered.first(where:{ $0.id != row.id })?.id ?? filtered.first?.id
            return
        }
        close()
        busy = true
        worker.async { [weak self] in
            let ok:Bool
            switch action {
            case .minimize: ok = WindowBridge.minimize(row,to:true)
            case .hide:
                ok = DispatchQueue.main.sync {
                    guard let app = NSRunningApplication(processIdentifier:row.pid),
                          app.bundleIdentifier == row.bundleID else { return false }
                    return app.hide()
                }
            case .close: ok = WindowBridge.requestClose(row)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                if !ok { self.toast("‘\(row.app)’에서 요청을 처리하지 못했습니다") }
                self.refresh(background:!self.panelVisible())
            }
        }
    }

    func toggleFocus(_ selected:[WindowItem], windows:[WindowItem]) {
        guard !busy else { return }
        let restoring = !session.minimized.isEmpty
        let ids = Set(selected.map(\.id))
        let targets = restoring ? session.minimized : windows.filter {
            !ids.contains($0.id) && $0.canAutoPlace && !$0.lost(screens) && (demo || $0.rank < 100000)
        }
        guard restoring || (!selected.isEmpty && !targets.isEmpty && selected.allSatisfy({ $0.canAutoPlace && !$0.lost(screens) })) else {
            commandNotice("화면에 일반 창이 두 개 이상 필요합니다")
            return
        }
        if demo {
            for row in targets {
                if let i = rows.firstIndex(where:{ $0.id == row.id }) { rows[i].minimized = !restoring }
            }
            session.minimized = restoring ? [] : targets
            return
        }
        guard access else { return }
        busy = true
        if panelVisible() { close() }
        worker.async { [weak self] in
            let changed = targets.filter { WindowBridge.minimize($0,to:!restoring) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.session.minimized = restoring ? [] : changed
                let title = restoring ? "다른 창 복원" : "다른 창 최소화"
                self.toast("\(title) · \(changed.count)/\(targets.count)개 창 변경")
                self.refresh(background:!self.panelVisible())
            }
        }
    }
    func zoom(_ row:WindowItem, on display:Display) {
        let target:CGRect
        let full = Tile.fill.frame(in:display.work,current:row.bounds,gap:gap)
        if let prior = session.zoomed.removeValue(forKey:row.id), WindowBridge.close(row.bounds,full),
           Display.best(for:prior,in:screens) != nil {
            target = prior
        } else {
            target = full
            if !row.bounds.isEmpty && !WindowBridge.close(row.bounds,target) { session.zoomed[row.id] = row.bounds }
        }
        run([Placement(window:row,target:target)])
    }
    func gather(_ windows:[WindowItem]) {
        guard let target = screens.first(where:{ $0.id == mouseScreenID }) ?? screens.first else { return }
        let moves = windows.compactMap { row -> Placement? in
            let old = row.screen(screens)
            guard !row.full, !row.remembered, old?.id != target.id else { return nil }
            let rect = row.bounds.isEmpty ? target.defaultRect : target.transfer(row.bounds,from:old)
            return Placement(window:row,target:rect)
        }
        if moves.isEmpty { commandNotice("다른 모니터에 옮길 창 없음") }
        else { run(moves) }
    }

    func placement(_ row:WindowItem) -> Placed? {
        guard let last = session.placed[row.id], WindowBridge.close(last.frame,row.bounds) else { return nil }
        return last
    }
    func notePlaced(_ row:WindowItem, tile:Tile, before:CGRect, landed:CGRect) {
        // Stepping through sizes keeps the frame from before the first one.
        let origin = session.placed[row.id].flatMap { WindowBridge.close($0.frame,before) ? $0.before : nil } ?? before
        session.placed[row.id] = Placed(tile:tile,frame:landed,before:origin)
    }
    /// Pressing the same placement key again: ½ → ⅔ → ⅓, and fill → the size before it.
    func repeated(_ tile:Tile, _ row:WindowItem, on display:Display) -> (Tile?,CGRect) {
        if let last = placement(row) {
            if tile == .fill && last.tile == .fill && Display.best(for:last.before,in:screens) != nil { return (nil,last.before) }
            for ring in [[Tile.left,.wide,.one],[.right,.wideRight,.three]] where ring[0] == tile {
                if let i = ring.firstIndex(of:last.tile) {
                    let next = ring[(i+1) % ring.count]
                    return (next,next.frame(in:display.work,current:row.bounds,gap:gap))
                }
            }
        }
        let bounds = row.bounds.isEmpty ? display.defaultRect : row.bounds
        return (tile,tile.frame(in:display.work,current:bounds,gap:gap))
    }

    func placeSingle(_ move:Placement, tile:Tile?, on screen:Display) {
        var fill:FillRequest?
        if options.suggest, let other = tile?.opposite {
            var anchor = move.window
            anchor.bounds = move.target
            anchor.minimized = false
            anchor.hidden = false
            anchor.tab = nil
            fill = FillRequest(anchor:anchor,screen:screen,other:other,gap:gap)
        }
        run([move],suggestion:fill,tile:tile)
    }
    func suggest(_ request:FillRequest) {
        if !demo {
            if let i = cache.firstIndex(where:{ $0.id == request.anchor.id }) { cache[i] = request.anchor }
            else { cache.append(request.anchor) }
            presentPanel()
        }
        guard page == .deck, screens.contains(request.screen) else { return }
        hold = false
        query = ""
        marked = []
        scope = .all
        filling = request
        destination = request.screen.id
        selected = filtered.first(where:{ $0.canAutoPlace && !$0.lost(screens) })?.id ?? filtered.first?.id
        if !loading && selected == nil { filling = nil; destination = nil; if !demo { cancel() } }
    }
    func completeFill(_ request:FillRequest, with row:WindowItem) {
        guard screens.contains(request.screen), row.id != request.anchor.id, !row.full,
              let anchor = rows.first(where:{ $0.id == request.anchor.id }),
              anchor.canAutoPlace, WindowBridge.close(anchor.bounds,request.anchor.bounds) else {
            filling = nil
            destination = nil
            feedback("창 위치 변경으로 배치 취소")
            return
        }
        filling = nil
        let rect = request.other.frame(in:request.screen.work,current:row.bounds,gap:request.gap)
        run([Placement(window:row,target:rect)],partner:request.anchor)
    }
}
