import AppKit

enum Compass:String, CaseIterable, Codable {
    case left = "왼쪽", right = "오른쪽", up = "위쪽", down = "아래쪽"

    func nearest(to row:WindowItem, in rows:[WindowItem]) -> WindowItem? {
        let horizontal = self == .left || self == .right
        let sign:CGFloat = self == .left || self == .up ? -1 : 1
        let a = row.bounds
        var result:WindowItem?
        var best = CGFloat.infinity
        for candidate in rows where candidate.id != row.id && candidate.canAutoPlace {
            let b = candidate.bounds
            let delta = sign * (horizontal ? b.midX-a.midX : b.midY-a.midY)
            guard delta > 1 else { continue }
            let cross = abs(horizontal ? b.midY-a.midY : b.midX-a.midX)
            let outside = max(0,cross - (horizontal ? a.height+b.height : a.width+b.width)/2)
            let score = hypot(delta,cross) + outside * 3
            if score < best { best = score; result = candidate }
        }
        return result
    }
}

extension GroupLayout {
    func placements(_ windows:[WindowItem], on screen:Display, gap:CGFloat, percent:Int?) -> [Placement] {
        guard windows.count == tiles.count else { return [] }
        return zip(windows,tiles).enumerated().map { i, pair in
            var unit = pair.1.unit
            if let percent, self == .pair || self == .split {
                let ratio = CGFloat(min(90,max(10,percent))) / 100
                if self == .pair {
                    unit.origin.x = i == 0 ? 0 : ratio
                    unit.size.width = i == 0 ? ratio : 1-ratio
                } else {
                    unit.origin.y = i == 0 ? 0 : ratio
                    unit.size.height = i == 0 ? ratio : 1-ratio
                }
            }
            return Placement(window:pair.0,target:Tile.frame(unit,in:screen.work,gap:gap))
        }
    }
}

// Store the usable part of each display as a unit rectangle, independent of Dock and scale.
struct ProfileFrame: Codable {
    let key:String
    let name:String
    let unit:CGRect

    init?(_ row:WindowItem, screens:[Display]) {
        guard !row.full, let screen = row.screen(screens) else { return nil }
        let work = screen.work
        let rect = Display.fit(row.bounds.size,around:CGPoint(x:row.bounds.midX,y:row.bounds.midY),in:work)
        key = screen.key
        name = screen.name
        unit = CGRect(x:(rect.minX-work.minX)/work.width,y:(rect.minY-work.minY)/work.height,
                      width:rect.width/work.width,height:rect.height/work.height)
    }
    var valid:Bool {
        !key.isEmpty && name.count <= 256 && unit.size.width > 0 && unit.size.height > 0 &&
            CGRect(x:0,y:0,width:1.000001,height:1.000001).contains(unit)
    }
    func display(_ screens:[Display]) -> Display? {
        let exact = screens.filter { $0.key == key }
        if exact.count == 1 { return exact[0] }
        let same = screens.filter { $0.name == name }
        return same.count == 1 ? same[0] : nil
    }
}

extension Workset {
    var layoutName:String {
        if frames != nil { return "작업 공간" }
        guard let percent else { return layout.rawValue }
        return "\(layout.rawValue)  \(percent)∶\(100-percent)"
    }
    func plan(_ rows:[WindowItem], screens:[Display]) -> [Placement]? {
        let matched = resolve(rows).compactMap { $0 }
        guard valid, matched.count == slots.count, !matched.contains(where:{ $0.full }) else { return nil }
        if let frames {
            var moves = [Placement]()
            var mapping = [UInt32:String]()
            for (row,frame) in zip(matched,frames) {
                guard let display = frame.display(screens),
                      mapping[display.id] == nil || mapping[display.id] == frame.key else { return nil }
                mapping[display.id] = frame.key
                moves.append(Placement(window:row,target:Tile.frame(frame.unit,in:display.work,gap:0)))
            }
            return moves
        }
        guard let display = target(screens) else { return nil }
        return layout.placements(matched,on:display,gap:CGFloat(gap),percent:percent)
    }
    // Only a single, newly launched app window can fill an unresolved slot automatically.
    mutating func bindLaunched(_ rows:[WindowItem], launched:Set<String>) {
        let matches = resolve(rows)
        for (index,slot) in slots.enumerated() where matches[index] == nil {
            guard let bundle = slot.bundle, launched.contains(bundle),
                  slots.filter({ $0.bundle == bundle }).count == 1 else { continue }
            let choices = rows.filter { $0.bundleID == bundle && $0.canAutoPlace }
            if choices.count == 1 { live[index] = choices[0].id }
        }
    }
}

extension DeckModel {
    func applySet(_ item:Workset, windows:[WindowItem]) {
        if let plan = item.plan(windows,screens:screens) {
            run(plan)
            return
        }
        guard !demo, !testing, item.launch == true, item.frames != nil,
              item.frames?.allSatisfy({ $0.display(screens) != nil }) == true else {
            commandNotice("조합의 창과 모니터를 확인하세요 · ⌘B")
            return
        }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let missing = Set(item.slots.compactMap(\.bundle)).subtracting(running)
        guard !missing.isEmpty else { commandNotice("⌘B에서 연결할 창을 선택하세요"); return }
        let urls = missing.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier:$0) }
        guard urls.count == missing.count else { commandNotice("설치되지 않은 앱이 있어요"); return }
        let displays = screens
        busy = true
        if panelVisible() { close() }
        launching = missing
        commandNotice("‘\(item.name)’ 앱을 열고 있어요")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        for url in urls { NSWorkspace.shared.openApplication(at:url,configuration:config) { _,_ in } }
        let deadline = Date().addingTimeInterval(15)
        var previousMatch = [UUID]()
        func retry() {
            guard access, !demo, !panelVisible(), displays == Display.connected,
                  Date() < deadline, let index = library.firstIndex(where:{ $0.id == item.id }) else {
                busy = false
                launching = []
                commandNotice("작업 공간 배치 중단 · ⌘B에서 창과 모니터를 확인하세요")
                return
            }
            let apps = AppInfo.snapshot(), old = cache
            worker.async { [weak self] in
                let results = WindowBridge.scan(apps,previous:old,front:nil,recency:[])
                DispatchQueue.main.async {
                    guard let self else { return }
                    guard self.access, !self.demo, !self.panelVisible(), displays == Display.connected,
                          self.library.indices.contains(index), self.library[index].id == item.id else {
                        self.launching = []; self.busy = false
                        return
                    }
                    self.cache = results
                    var updated = item
                    updated.bindLaunched(results,launched:self.launching)
                    let plan = updated.plan(results,screens:displays)
                    let matches = plan?.map(\.window.id) ?? []
                    // Wait for a stable match. Launching apps can briefly expose a splash window.
                    if let plan, previousMatch == matches {
                        self.busy = false
                        self.launching = []
                        self.library[index] = updated
                        self.run(plan)
                    } else {
                        previousMatch = matches
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.5,execute:retry)
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.75,execute:retry)
    }

    var groupMoves:[Placement] {
        guard let screen = targetDisplay else { return [] }
        return groupLayout.placements(group,on:screen,gap:gap,percent:ratio)
    }

    // Walk deltas backwards so a window moved more than once gets its oldest frame.
    func timeline(at index:Int) -> [Placement] {
        guard undoStack.indices.contains(index) else { return [] }
        var prior = [UUID:CGRect]()
        for changes in undoStack[index...].reversed() {
            for move in changes { prior[move.window.id] = move.target }
        }
        return rows.compactMap { row in
            guard let target = prior[row.id], !row.full, !row.remembered,
                  Display.best(for:target,in:screens) != nil else { return nil }
            return Placement(window:row,target:target)
        }
    }
    func restore(at index:Int) {
        let moves = timeline(at:index)
        guard !moves.isEmpty else { feedback("지금 복원할 수 있는 창이 없어요"); return }
        page = .deck
        run(moves)
    }
}
