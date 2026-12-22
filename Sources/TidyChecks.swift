import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    /// All tabs in one list, closing from the list, quitting while switching, and the size steps.
    func checkTidy(_ check:(Bool,String)->Void) {
        func key(_ m:DeckModel,_ code:Int,_ flags:NSEvent.ModifierFlags = [],held:Bool = false) -> Bool {
            let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,
                                     context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:held,keyCode:UInt16(code))!
            return m.processKey(e,composing:false)
        }
        func wait(_ m:DeckModel) { for _ in 0..<400 where m.busy { RunLoop.main.run(until:Date()+0.005) } }

        // Every tab in one list
        let m = DeckModel()
        m.show(preview:true)
        let trip = m.rows[0], code = m.rows[1], docs = m.rows[4]
        func titles() -> [String] { m.filtered.map { ($0.tab?.current == true ? "*" : "") + $0.title } }
        check(key(m,kVK_ANSI_3,.command) && m.scope == .tabs,"⌘3 lists the tabs")
        check(titles() == ["*여행 일정 · 교토의 작은 책방","교토 3월 날씨","교토역 근처 지도","*Apple Developer Documentation","Swift Evolution","교토 숙소 비교"],
              "all tabs in the order of their windows, the shown ones too")
        check(m.filtered.allSatisfy { $0.tab != nil } && m.current?.tab?.current == true && m.subject?.id == trip.id,"each one stands for its window")
        m.search("safari"); check(titles().count == 6,"here a browser's name lists its tabs")
        m.search("숙소"); check(titles() == ["교토 숙소 비교"] && m.subject?.id == docs.id,"narrow them by title")
        m.search("ㄱㅌ"); check(titles().count == 4,"or by initials")
        m.search("닥스덱"); check(titles().isEmpty && m.current == nil,"no match among tabs")
        m.search("vscode"); check(titles().isEmpty,"windows and apps stay out of the tab list")
        m.search("")
        if let row = m.filtered.first(where:{ $0.title == "Swift Evolution" }) { m.mark(row) }
        check(m.marked.isEmpty,"tabs are still not grouped")
        m.choose(m.filtered[2]); m.arrange(.right)
        check(m.rows[0].title == "교토역 근처 지도" && m.rows[0].bounds == Tile.right.frame(in:m.screens[0].work,current:trip.bounds),"place the window of a listed tab")
        m.show(preview:true); m.filter(.tabs); m.step(1); m.activate()
        check(m.rows[0].title == "교토 3월 날씨" && !m.rows[0].minimized && m.message == "탭 전환 완료","switch from the list of tabs")
        m.show(preview:true)
        check(m.scope == .all && m.tabHits.isEmpty,"opening the list starts with windows again")
        m.mark(m.rows[1]); m.mark(m.rows[3]); m.filter(.tabs)
        check(m.marked.isEmpty && m.scope == .tabs,"a group chosen before does not follow into the tabs")
        m.filter(.all)
        check(m.tabHits.isEmpty && m.filtered.count == 6,"back among the windows no tab is listed without a search")
        m.configure(\.tabs,false); m.filter(.tabs)
        check(m.scope == .all && m.message.contains("브라우저 탭도 검색"),"say where to turn tabs on")
        m.configure(\.tabs,true)

        // Read once asked for, without typing
        let live = DeckModel()
        var reads = 0, open = true
        let sample = Demo.tabs(Demo.items())
        live.rows = Demo.items(); live.screens = Demo.screens; live.page = .deck; live.access = true
        live.panelVisible = { open }
        let own = Demo.tabs(live.rows)
        live.readTabs = { _,_ in reads += 1; return (own,true) }
        live.filter(.tabs)
        check(live.tabsLoading && live.filtered.isEmpty && reads <= 1,"asking for the tabs reads them")
        for _ in 0..<200 where live.tabsLoading { RunLoop.main.run(until:Date()+0.005) }
        check(reads == 1 && live.filtered.count == 6 && live.selected == live.filtered.first?.id,"and lists them when they arrive")
        live.step(3)
        let chosen = live.selected
        live.acceptScan(live.rows)
        for _ in 0..<200 where live.tabsLoading { RunLoop.main.run(until:Date()+0.005) }
        check(reads == 2 && live.selected == chosen && live.filtered.count == 6,"a new look at the windows keeps the chosen tab")
        live.filter(.all); live.didHide(); open = false
        check(live.tabs.isEmpty && sample.count == 6,"and they are forgotten with the list")

        // Close and go on
        let t = DeckModel()
        var closed = 0
        t.show(preview:true)
        t.close = { closed += 1 }
        t.choose(t.rows[1])
        check(key(t,kVK_ANSI_W,[.command,.shift]) && t.rows.count == 5 && !t.rows.contains { $0.id == code.id } && closed == 0,"⌘⇧W closes the window and keeps the list")
        check(t.current?.app == "메모" && t.message == "창 1개 닫음","the next row is selected")
        check(key(t,kVK_ANSI_W,[.command,.shift],held:true) && t.rows.count == 5 && closed == 0,"a key held too long closes nothing more")
        t.choose(t.rows[4]); t.closeSelection()
        check(t.rows.count == 4 && t.current?.id == t.rows[3].id,"at the end the row above is selected")
        t.mark(t.rows[1]); t.mark(t.rows[2])
        let both = Set(t.marked)
        t.closeSelection()
        check(t.rows.count == 2 && !t.rows.contains { both.contains($0.id) } && t.marked.isEmpty && t.message == "창 2개 닫음","windows chosen together close together")
        check(key(t,kVK_ANSI_W,.command) && closed == 1 && t.rows.count == 2,"⌘W alone still only closes the list")
        t.show(preview:true); t.close = { closed += 1 }
        t.mark(t.rows[1]); t.choose(t.rows[3])
        let lone = t.marked[0], shown = t.rows[3].id
        t.closeSelection()
        check(t.rows.contains { $0.id == lone } && !t.rows.contains { $0.id == shown } && t.marked == [lone],
              "with one window chosen for a group, the highlighted row is closed, as ↩ would act on it")
        t.filter(.tabs); t.step(1)
        if let row = t.current { t.inspect(row) }
        check(t.page == .inspector && t.scope == .all && t.selected == t.rows[0].id,"details of a listed tab lead back to the windows")
        t.goBack()
        check(t.filtered.contains { $0.id == t.selected },"so the selection is a row in view")
        t.filter(.tabs); t.selected = t.rows[0].id
        let count = t.rows.count
        t.closeSelection()
        check(t.rows.count == count,"a selection that is not in view is never closed")
        t.show(preview:true); t.close = { closed += 1 }
        t.search("교토")
        check(t.filtered.count == 4,"a window and three tabs")
        t.closeSelection()
        check(t.rows.count == 5 && t.query == "교토" && t.filtered.map(\.title) == ["교토 숙소 비교"] && t.current?.tab != nil,"its tabs leave with the window, and the search stays")
        t.closeSelection()
        check(t.rows.count == 5 && t.message.contains("탭은"),"a tab is not closed, and neither is its window")
        t.catalog = [InstalledApp(name:"지도",aliases:[],bundle:"test.maps",url:URL(fileURLWithPath:"/System/Applications/Maps.app"))]
        t.search("지도"); t.closeSelection()
        check(t.current?.launch != nil && t.rows.count == 5 && t.message.contains("열린 창이 없는"),"an app that is not open has nothing to close")
        t.search("")
        // Quit
        let safari = t.rows.first { $0.app == "Safari" }!
        t.dismiss([safari],quit:true)
        check(!t.rows.contains { $0.pid == safari.pid } && t.tabs.isEmpty && t.message == "‘Safari’ 종료","quitting takes every window of the app")
        var finder = t.rows.first { $0.app == "Finder" }!
        finder.bundleID = "com.apple.finder"
        let before = t.rows.count
        t.dismiss([finder],quit:true)
        check(t.rows.count == before && t.message.contains("Finder"),"Finder stays")
        check(closed == 1,"none of this closed the list")

        // While switching, Q quits the selected app
        let s = DeckModel()
        s.show(preview:true)
        s.beginSwitch(1,origin:s.rows[1])
        let target = s.current!
        check(s.switchKey(kVK_ANSI_Q,shift:false,repeated:true) && s.rows.count == 6,"a held Q does nothing")
        check(s.switchKey(kVK_ANSI_Q,shift:false,repeated:false) && !s.rows.contains { $0.pid == target.pid },"Q quits the app of the selected window")
        check(s.hold && s.current != nil && s.current?.pid != target.pid && s.message == "‘\(target.app)’ 종료","and the switch goes on with the next window")
        s.selected = nil
        check(s.switchKey(kVK_ANSI_Q,shift:false,repeated:false) && s.rows.count == 5 && s.hold,"without a selection Q does nothing")

        // Windows that cannot answer, on a model that is not practising
        let real = DeckModel()
        var notes = [String]()
        real.rows = Demo.items(); real.screens = Demo.screens; real.page = .deck; real.access = true
        real.panelVisible = { true }
        real.toast = { notes.append($0) }
        real.prefs.cycle = .command
        real.selected = real.rows[1].id
        real.closeSelection(); wait(real)
        check(real.rows.count == 6 && real.message.contains("처리하지 못했습니다") && real.selected == real.rows[1].id,"a window that does not close stays listed and selected")
        real.message = ""
        real.dismiss([real.rows[1]],quit:true)
        check(real.rows.count == 6 && real.message.contains("처리하지 못했습니다") && !real.busy,"an app that cannot be asked to quit stays too")
        real.quick = QuickSwitch(origin:real.rows[0].id)
        real.selected = real.rows[1].id
        real.message = ""
        check(key(real,kVK_ANSI_Q,.command) && real.hold && real.rows.count == 6,"with ⌘Tab, Q goes to the selected app and never quits DachsDeck")
        check(real.message.contains("처리하지 못했습니다") && notes.isEmpty,"and says when the app did not take it")
        real.selected = nil
        check(key(real,kVK_ANSI_Q,.command) && real.hold,"nor without a selection")
        real.hold = false
        // Between the request and the app's answer
        let gone = real.rows[2].id
        real.leaving = [gone]
        real.acceptScan(Demo.items().enumerated().map { i,row in var row = row; row.id = real.cache.isEmpty ? real.rows[i].id : row.id; return row })
        check(!real.rows.contains { $0.id == gone } && real.rows.count == 5,"a window asked to close stays out of the list meanwhile")
        var again = real.rows
        again.insert({ var row = Demo.items()[2]; row.id = gone; return row }(),at:2)
        real.leaving = []; real.unconfirmed = [gone]; real.message = ""
        real.acceptScan(again)
        check(real.rows.count == 6 && real.unconfirmed.isEmpty && real.message.contains("아직 열려"),"and comes back with a note if its app kept it open")
        real.message = ""; real.acceptScan(again)
        check(real.message.isEmpty,"said once")
        real.leaving = [gone]; real.unconfirmed = [gone]; real.didHide()
        check(real.leaving.isEmpty && real.unconfirmed.isEmpty,"nothing is expected once the list closes")

        // Real windows of this test, where they can be read: one closes, one is kept open by its app
        if WindowBridge.permitted {
            final class Keeper: NSObject, NSWindowDelegate { func windowShouldClose(_ sender:NSWindow) -> Bool { false } }
            let keeper = Keeper()
            func window(_ name:String) -> NSWindow {
                let w = NSWindow(contentRect:NSRect(x:140,y:140,width:420,height:260),styleMask:[.titled,.closable],backing:.buffered,defer:false)
                w.title = "DachsDeck 닫기 테스트 " + name
                w.ignoresMouseEvents = true
                w.alphaValue = 0
                w.animationBehavior = .none
                w.isReleasedWhenClosed = false
                w.orderBack(nil)
                return w
            }
            let first = window("하나"), second = window("둘"), third = window("셋")
            third.delegate = keeper
            RunLoop.main.run(until:Date()+0.25)
            let info = AppInfo(pid:getpid(),name:"DachsDeck",icon:nil,hidden:false,bundleID:"test.tidy")
            func read(_ known:[WindowItem]) -> [WindowItem] { WindowBridge.windows(info,old:known).filter { $0.title.hasPrefix("DachsDeck 닫기 테스트") } }
            let own = read([])
            check(own.count == 3,"read the three test windows")
            if own.count == 3 {
                func row(_ name:String) -> WindowItem { own.first { $0.title.hasSuffix(name) }! }
                let w = DeckModel()
                w.rows = own; w.screens = Display.connected; w.page = .deck; w.access = true
                w.panelVisible = { true }
                // AppKit closes its own windows on the main thread only. Another app's window has no such limit.
                w.closeWindow = { row in DispatchQueue.main.sync { WindowBridge.requestClose(row) } }
                w.selected = row("하나").id
                w.closeSelection(); wait(w)
                for _ in 0..<100 where first.isVisible { RunLoop.main.run(until:Date()+0.01) }
                check(!first.isVisible && second.isVisible && third.isVisible,"only the selected window closes")
                check(w.rows.count == 2 && w.leaving == [row("하나").id] && w.message == "창 1개 닫음" && w.selected != nil && w.selected != row("하나").id,
                      "the list goes on without it")
                let after = read(own)
                check(Set(after.map(\.id)) == [row("둘").id,row("셋").id],"the windows that stay keep their identity")
                w.selected = row("셋").id
                w.closeSelection(); wait(w)
                RunLoop.main.run(until:Date()+0.1)
                check(third.isVisible && w.rows.map(\.id) == [row("둘").id],"a window its app keeps open leaves the list for the moment")
                w.acceptScan(read(own))
                check(w.rows.map(\.id) == [row("둘").id],"and is not listed again by a scan in between")
                w.leaving = []; w.unconfirmed = [row("하나").id,row("셋").id]; w.message = ""
                w.acceptScan(read(own))
                check(w.rows.count == 2 && w.message.contains("아직 열려") && w.message.contains("DachsDeck"),"then it returns with a note")
                w.didHide()
            }
            third.delegate = nil
            for w in [first,second,third] { w.close() }
        }

        // Size steps
        let area = Demo.screens[0].work, other = Demo.screens[1].work
        func tile(_ t:Tile,_ gap:CGFloat = 0,in a:CGRect? = nil) -> CGRect { t.frame(in:a ?? area,current:.zero,gap:gap) }
        func step(_ r:CGRect,_ grow:Bool,_ gap:CGFloat = 0,in a:CGRect? = nil) -> CGRect { Display.step(r,in:a ?? area,gap:gap,grow:grow) ?? r }
        for gap:CGFloat in [0,8] {
            for a in [area,other] {
                check(step(step(tile(.left,gap,in:a),true,gap,in:a),true,gap,in:a) == tile(.wide,gap,in:a),"two steps from the left half to two thirds")
                check(step(step(tile(.left,gap,in:a),false,gap,in:a),false,gap,in:a) == tile(.one,gap,in:a),"and two steps down to a third")
                check(step(step(tile(.right,gap,in:a),true,gap,in:a),true,gap,in:a) == tile(.wideRight,gap,in:a),"the right half grows to the left")
                check(step(step(tile(.three,gap,in:a),true,gap,in:a),true,gap,in:a) == tile(.right,gap,in:a),"a third on the right too")
                let top = step(tile(.top,gap,in:a),true,gap,in:a)
                check(top.minX == tile(.top,gap,in:a).minX && top.width == tile(.top,gap,in:a).width && top.minY == tile(.top,gap,in:a).minY && top.height > tile(.top,gap,in:a).height,
                      "the top half grows downward only")
                let corner = step(tile(.bottomRight,gap,in:a),true,gap,in:a), quarter = tile(.bottomRight,gap,in:a)
                check(corner.maxX == quarter.maxX && corner.maxY == quarter.maxY && corner.width > quarter.width && corner.height > quarter.height,"a corner keeps its corner")
                check(Display.step(tile(.fill,gap,in:a),in:a,gap:gap,grow:true) == nil,"a window that fills the screen cannot grow")
                let less = step(tile(.fill,gap,in:a),false,gap,in:a), fill = tile(.fill,gap,in:a)
                check(less.width < fill.width && less.height < fill.height && abs(less.midX-fill.midX) <= 1 && abs(less.midY-fill.midY) <= 1,"but shrinks toward the middle")
                check(step(less,true,gap,in:a) == fill,"and back")
            }
        }
        var small = tile(.left)
        for _ in 0..<12 { small = step(small,false) }
        check(small.width == 400 && small.height == area.height && Display.step(small,in:area,grow:false) == nil,"stop at a quarter of the screen")
        let free = CGRect(x:500,y:300,width:500,height:333)
        let larger = step(free,true), smaller = step(free,false)
        check(abs(larger.width-533) <= 1 && abs(smaller.width-400) <= 1 && abs(larger.midX-free.midX) <= 1 && abs(smaller.midX-free.midX) <= 1 &&
              larger.height > free.height && smaller.height < free.height && abs(larger.midY-free.midY) <= 1,"a window in the open keeps its centre and lands on the next line")
        check(abs(step(larger,true).width-667) <= 1,"then goes a line at a time")
        let edge = step(CGRect(x:1300,y:600,width:290,height:360),true)
        check(area.contains(edge) && abs(edge.width-400) <= 1 && edge.maxX <= area.maxX,"growing never leaves the screen")
        var tiny = CGRect(x:700,y:400,width:200,height:150)
        check(Display.step(tiny,in:area,grow:false) == nil,"a window smaller than the smallest step is left alone")
        tiny = step(tiny,true)
        check(abs(tiny.width-400) <= 1 && abs(tiny.height-235) <= 1,"and grows onto the lines")

        // An app that answers with a size of its own
        let basis = CGRect(x:500,y:300,width:400,height:300), asked = CGRect(x:433,y:261,width:534,height:378)
        check(Display.anchored(basis.size,target:asked,basis:basis) == basis,"a window that keeps its size stays where it was")
        check(Display.anchored(CGSize(width:520,height:300),target:asked,basis:basis) == CGRect(x:440,y:300,width:520,height:300),"one that takes part of it keeps its centre")
        let half = tile(.right), more = step(half,true)
        check(Display.anchored(CGSize(width:more.width-9,height:more.height-14),target:more,basis:half) ==
              CGRect(x:more.minX+9,y:more.minY,width:more.width-9,height:more.height-14),"on the right edge it stays on the right edge, and on top")
        let low = tile(.bottomLeft), lower = step(low,false)
        check(Display.anchored(low.size,target:lower,basis:low) == low,"a corner window at its smallest stays in the corner")

        let g = DeckModel()
        g.show(preview:true)
        let start = g.rows[1].bounds
        g.choose(g.rows[1])
        g.executeDirect(.tile(.left)); g.executeDirect(.grow); g.executeDirect(.grow)
        check(g.rows[1].bounds == tile(.wide),"the key grows the selected window")
        g.executeDirect(.tile(.left))
        check(g.rows[1].bounds == tile(.left),"after a step the placement key starts over")
        g.executeDirect(.shrink); g.undo()
        check(g.rows[1].bounds == tile(.left),"a step can be undone")
        g.executeDirect(.tile(.fill)); g.executeDirect(.grow)
        check(g.rows[1].bounds == tile(.fill) && g.message == "더 키울 수 없습니다","say when there is no room left")
        // A terminal lands on its own grid of letters, a little short of the half it was sent to
        g.executeDirect(.tile(.right))
        var short = tile(.right)
        short.size.width -= 5; short.size.height -= 11
        g.session.aimed[g.rows[1].id] = Aim(target:tile(.right),landed:short)
        g.rows[1].bounds = short
        g.executeDirect(.grow)
        check(g.rows[1].bounds == step(tile(.right),true) && g.rows[1].bounds.height == area.height,"count on from the line it was sent to, sides on the edge included")
        g.rows[1].bounds.origin.x -= 300
        g.executeDirect(.grow)
        check(g.rows[1].bounds.maxX < area.maxX,"but from where it is once it was moved by hand")
        g.rows[1].bounds = tile(.left)
        g.session.aimed[g.rows[1].id] = nil
        g.rows[1].bounds = start

        // Keys
        let map = CommandMap()
        check(map.keys[.grow] == KeyChord(kVK_ANSI_Equal) && map.keys[.shrink] == KeyChord(kVK_ANSI_Minus) &&
              map.isDefaultPlacement(.grow) && DeckCommand.movement.contains(.shrink),"⌃⌥= and ⌃⌥− out of the box")
        var two = Preferences()
        two.commands = CommandMap()
        two.commands?.revision = 2
        two.commands?.keys[.grow] = nil
        two.commands?.keys[.shrink] = nil
        two.commands?.keys[.tile(.center)] = nil
        two.commands?.keys[.here] = KeyChord(kVK_ANSI_Minus)
        let now = try! JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(two)).commands
        check(now?.keys[.grow] == KeyChord(kVK_ANSI_Equal) && now?.revision == CommandMap.current,"settings from the last version gain the new key")
        check(now?.keys[.shrink] == nil && now?.keys[.here] == KeyChord(kVK_ANSI_Minus),"unless it is taken")
        check(now?.keys[.tile(.center)] == nil,"and a key removed back then stays removed")
        var three = now!
        three.keys[.grow] = nil
        check(try! JSONDecoder().decode(CommandMap.self,from:JSONEncoder().encode(three)).keys[.grow] == nil,"as does one removed now")
        let old = try! JSONDecoder().decode(CommandMap.self,from:Data(#"{"enabled":true,"revision":1,"keys":[]}"#.utf8))
        var adopted = old
        adopted.adoptPlacementKeys([])
        check(adopted.keys[.tile(.left)] != nil && adopted.keys[.grow] != nil && adopted.keys.count == CommandMap.placementKeys.count,"much older settings gain all of them")
        let keys = Hotkeys()
        var prefs = Preferences()
        prefs.commands = CommandMap()
        _ = keys.install(access:true,prefs:prefs,yielding:true)
        check(!keys.custom.values.contains(.grow) && !keys.custom.values.contains(.tile(.left)) && keys.custom.values.contains(.undo),"left to another window manager along with the placement keys")
        keys.reset()
    }
}
