import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    /// Windows of one app, a screen shared among its windows, tiles that follow to another display,
    /// the roomy centre and the letters a search found.
    func checkFlow(_ check:(Bool,String)->Void) {
        func key(_ m:DeckModel,_ code:Int,_ flags:NSEvent.ModifierFlags = []) -> Bool {
            let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,
                                     context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:UInt16(code))!
            return m.processKey(e,composing:false)
        }

        // What a search found
        check(Search.marks("교토",in:"여행 일정 · 교토의 작은 책방") == [8..<10],"mark the word that was typed")
        check(Search.marks("ㄱㅎㅇ",in:"신제품 기획안") == [4..<7],"mark the syllables behind initials")
        check(Search.marks("신제품기획",in:"신제품 기획안") == [0..<6],"a word may run across a space")
        check(Search.marks("SAFARI doc",in:"Safari — Apple Developer Documentation") == [0..<6,25..<28],"each word marks its own part, whatever the case")
        check(Search.marks("abc bcd",in:"xabcdx") == [1..<5],"parts that overlap are marked once")
        check(Search.marks("sf",in:"Safari").isEmpty && Search.score("sf",fields:["Safari"]) != nil,"scattered letters find a row and mark nothing")
        check(Search.marks("",in:"Safari").isEmpty && Search.marks("  ",in:"Safari").isEmpty && Search.marks("x",in:"").isEmpty,"nothing to mark")

        // A screen shared among windows
        for count in 1...12 {
            for portrait in [false,true] {
                let units = Tile.spread(count,portrait:portrait)
                let inside = units.allSatisfy { $0.minX > -0.0001 && $0.minY > -0.0001 && $0.maxX < 1.0001 && $0.maxY < 1.0001 }
                let area = units.map { $0.width*$0.height }
                var apart = true
                for i in units.indices { for j in units.indices where j > i {
                    let both = units[i].intersection(units[j])
                    if !both.isNull && both.width*both.height > 0.0001 { apart = false }
                } }
                check(units.count == count && inside && apart && abs(area.reduce(0,+) - 1) < 0.0001 && area[0] == area.max(),
                      "share the screen among \(count), the first among the largest")
            }
        }
        check(Tile.spread(2) == [Tile.left.unit,Tile.right.unit] && Tile.spread(4).count == 4 &&
              Tile.spread(3) == [Tile.left.unit,Tile.topRight.unit,Tile.bottomRight.unit],"two side by side, three as one large and two")
        check(Tile.spread(3,portrait:true).first == Tile.top.unit && Tile.spread(0).isEmpty,"rows on a tall screen")

        let m = DeckModel()
        m.show(preview:true)
        let a = m.screens[0], b = m.screens[1]
        var rows = m.rows
        var trip = rows[0], code = rows[1], finder = rows[3], docs = rows[4], shell = rows[5]
        /// Practice windows are made anew each time, so the names have to follow.
        func restart() {
            m.show(preview:true)
            rows = m.rows
            (trip,code,finder,docs,shell) = (rows[0],rows[1],rows[3],rows[4],rows[5])
        }
        func bounds(_ row:WindowItem) -> CGRect { m.rows.first { $0.id == row.id }?.bounds ?? .zero }
        func on(_ tile:Tile,_ screen:Display,gap:CGFloat = 0) -> CGRect { tile.frame(in:screen.work,current:.zero,gap:gap) }
        m.choose(shell)
        check(m.listSpread?.map(\.window.id) == [shell.id,code.id] && !m.spreadPreview,"the list knows what its button would do")
        check(key(m,kVK_ANSI_T,.command) && bounds(shell) == on(.left,a) && bounds(code) == on(.right,a),"⌘T puts the two windows of this screen side by side")
        check(bounds(docs) == docs.bounds && bounds(finder) == finder.bounds && m.rows[0].minimized,"other screens, lost and minimized windows stay")
        m.undo()
        check(bounds(shell) == shell.bounds && bounds(code) == code.bounds,"one undo takes all of them back")
        m.rows[0].minimized = false
        m.gap = 8
        m.choose(code)
        m.executeDirect(.spread)
        check(bounds(code) == on(.left,a,gap:8) && bounds(rows[0]) == on(.topRight,a,gap:8) && bounds(shell) == on(.bottomRight,a,gap:8),
              "the chosen window takes the large place, with the gap")
        m.undo()
        m.gap = 0
        m.toggleWindowExclusion(m.rows[0])
        m.choose(code)
        m.executeDirect(.spread)
        check(bounds(rows[0]) == rows[0].bounds && bounds(code) == on(.left,a),"a window kept out of switching is left alone")
        m.undo()
        m.toggleWindowExclusion(m.rows[0])
        let before = m.undoStack.count
        m.choose(docs)
        m.executeDirect(.spread)
        check(m.undoStack.count == before && bounds(docs) == docs.bounds && m.message.contains("두 개 이상") && m.listSpread == nil,
              "one window alone has nothing to share with")
        m.choose(code)
        m.destination = b.id
        check(m.listSpread == nil,"the list shares the screen its picture shows")
        m.destination = nil
        m.spreadPreview = true
        restart()
        check(!m.spreadPreview,"opening the list anew drops the preview")
        for _ in 0..<10 { var more = m.rows[1]; more.id = UUID(); m.rows.append(more) }
        m.choose(m.rows[1])
        m.executeDirect(.spread)
        check(m.undoStack.last?.count == DeckModel.spreadLimit && m.message.contains("9개만") && m.rows.last?.bounds == code.bounds,
              "only the nine in front, and it says so")

        // A tile follows to another display
        for gap:CGFloat in [0,8] {
            for screen in [a,b] {
                check(Tile.allCases.filter { $0 != .center }.allSatisfy { Tile.match($0.frame(in:screen.work,current:.zero,gap:gap),in:screen.work,gap:gap) == $0 },
                      "know a tile by its frame")
            }
        }
        check(Tile.match(code.bounds,in:a.work) == nil && Tile.match(Tile.center.frame(in:a.work,current:shell.bounds),in:a.work) == nil,"any other frame is no tile")
        restart()
        m.choose(code)
        m.executeDirect(.tile(.left))
        m.executeDirect(.nextDisplay)
        check(bounds(code) == on(.left,b),"a left half is a left half on the next display")
        m.executeDirect(.tile(.left))
        check(bounds(code) == on(.wide,b),"and the same key goes on to two thirds there")
        m.executeDirect(.previousDisplay)
        check(bounds(code) == on(.wide,a),"back again as two thirds")
        m.executeDirect(.tile(.fill))
        m.executeDirect(.nextDisplay)
        m.executeDirect(.tile(.fill))
        check(bounds(code).size == code.bounds.size && Display.best(for:bounds(code),in:m.screens)?.id == b.id,
              "fill again still returns to the size before any tile, on the display the window went to")
        restart()
        m.rows[1].bounds = on(.fill,a)
        m.choose(m.rows[1])
        m.executeDirect(.nextDisplay)
        check(bounds(code) == on(.fill,b),"a window filled by hand fills the next display")
        m.executeDirect(.tile(.fill))
        check(bounds(code) == on(.fill,b),"and fill again does not send it back")
        m.choose(shell)
        m.executeDirect(.nextDisplay)
        check(bounds(shell).size == shell.bounds.size && Display.best(for:bounds(shell),in:m.screens)?.id == b.id,"a free window keeps its size")
        m.rows[5].bounds = on(.topRight,b)
        m.choose(m.rows[5])
        m.executeDirect(.nextDisplay)
        check(bounds(shell) == on(.topRight,a),"a tile is known by its frame alone, whoever placed the window")
        restart()
        m.choose(code)
        m.arrange(.right)
        m.choose(m.rows[1])
        check(key(m,kVK_ANSI_M,.command) && bounds(code) == on(.right,b),"⌘M in the list keeps the tile too")

        // The roomy centre
        restart()
        m.choose(shell)
        let centered = Display.fit(shell.bounds.size,around:CGPoint(x:a.work.midX,y:a.work.midY),in:a.work)
        let roomy = Tile.frame(Tile.center.unit,in:a.work,gap:0)
        m.executeDirect(.tile(.center)); check(bounds(shell) == centered,"centre keeps the size")
        m.executeDirect(.tile(.center)); check(bounds(shell) == roomy && roomy.size != centered.size,"centre again takes a roomy size")
        m.executeDirect(.tile(.center)); check(bounds(shell) == centered,"and once more the window's own size")
        m.executeDirect(.tile(.center)); check(bounds(shell) == roomy,"round and round")
        m.rows[5].bounds.origin.x += 60
        m.executeDirect(.tile(.center)); check(bounds(shell).size == roomy.size && bounds(shell).midX == a.work.midX,"moved by hand, it is centred as it is")

        // The windows of one app
        restart()
        m.choose(trip)
        check(!m.options.appCycle && !key(m,kVK_ANSI_Grave,.option) && !m.hold,"⌥` types a backtick in Korean, so it starts nothing until chosen")
        m.configure(\.appCycle,true)
        check(key(m,kVK_ANSI_Grave,.option) && m.hold && m.quick?.scope == .same,"the key above Tab starts a switch within one app")
        check(m.filtered.map(\.id) == [trip.id,docs.id] && m.selected == docs.id,"only that app's windows, and the next one is chosen")
        m.cycleKey(1,sameApp:true); check(m.selected == trip.id,"round to the first")
        check(key(m,kVK_ANSI_Grave,[.option,.shift]) && m.selected == docs.id,"⇧ goes backwards")
        check(key(m,kVK_Tab,.option) && m.selected == trip.id && m.quick?.scope == .same,"Tab stays within the app meanwhile")
        m.cycleKey(1,sameApp:true)
        m.release()
        check(!m.hold && m.selected == docs.id && m.message == "창 전환 완료","letting go switches")
        restart()
        m.choose(trip)
        m.cycleKey(1)
        check(m.quick?.scope == .all && m.selected == code.id,"an ordinary switch walks through all windows")
        m.cycleKey(1,sameApp:true)
        check(m.hold && m.quick?.scope == .same && m.selected == docs.id,"the key above Tab narrows a switch that is under way")
        m.hold = false
        m.choose(shell)
        m.cycleKey(1,sameApp:true)
        check(m.filtered.map(\.id) == [shell.id] && m.selected == shell.id,"an app with one window stays on it")
        m.hold = false
        check(!key(m,kVK_ANSI_Grave) && !m.hold,"without the switch key it is a letter to type")
        m.configure(\.appCycle,false)
        check(!key(m,kVK_ANSI_Grave,.option) && !m.hold,"turned off, the key is left alone")
        restart()
        m.choose(trip)
        m.cycleKey(1)
        check(key(m,kVK_ANSI_Grave,.option) && m.hold && m.quick?.scope == .same && m.selected == docs.id,"turned off, it still narrows a switch that is under way")
        check(key(m,kVK_ANSI_Grave,[.command,.shift]) && m.selected == trip.id,"whatever the switch key")
        m.hold = false
        let live = DeckModel()
        live.rows = Demo.items(); live.screens = Demo.screens; live.page = .deck; live.frontPID = 1
        live.beginSwitch(1,origin:nil,sameApp:true)
        check(live.filtered.count == 2 && live.filtered.allSatisfy { $0.pid == 1 } && live.selected != nil,
              "an app with no window in front still offers its minimized ones")
        live.hold = false

        // Keys and settings
        var prefs = Preferences()
        let keys = Hotkeys()
        var failed = keys.install(access:true,prefs:prefs)
        check(!prefs.appCycle && prefs.cycle.appKey == "⌥ `" && keys.registered[5] == nil && keys.registered[6] == nil && !failed.contains("⌥ `"),
              "the key is not taken from typing until someone turns it on")
        prefs.options = DeckOptions(appCycle:true)
        failed = keys.install(access:true,prefs:prefs)
        check(keys.registered[5] == KeyChord(kVK_ANSI_Grave,optionKey) || failed.contains("⌥ `"),"register the key above Tab")
        check(keys.registered[6] == KeyChord(kVK_ANSI_Grave,optionKey | shiftKey) || failed.contains("⇧⌥ `"),"and its way back")
        prefs.options = DeckOptions(appCycle:false)
        failed = keys.install(access:true,prefs:prefs)
        check(keys.registered[5] == nil && keys.registered[6] == nil && !failed.contains("⌥ `") && !prefs.appCycle,"turned off, the key is not taken")
        prefs.options = DeckOptions(appCycle:true)
        check(prefs.reservedKeys[KeyChord(kVK_ANSI_Grave,optionKey)] == nil,"it may be given to a command, as in settings saved before")
        prefs.cycle = .command
        failed = keys.install(access:true,prefs:prefs)
        check(keys.registered[5] == nil && !prefs.appCycle && CycleKey.command.appKey == nil && CycleKey.off.appKey == nil,"⌘` stays with macOS")
        prefs.cycle = .extra
        prefs.commands = CommandMap()
        prefs.commands?.keys[.swap] = KeyChord(kVK_ANSI_Grave)
        failed = keys.install(access:true,prefs:prefs)
        check(keys.registered[5] == nil && (keys.custom.values.contains(.swap) || failed.contains("⌃⌥`")) &&
              (keys.registered[6] != nil || failed.contains("⇧⌃⌥ `")),"a key someone chose for a command stays with it")
        keys.reset()
        let plain = try! JSONDecoder().decode(DeckOptions.self,from:Data("{}".utf8))
        let on = try! JSONDecoder().decode(DeckOptions.self,from:JSONEncoder().encode(DeckOptions(appCycle:true)))
        check(!plain.appCycle && on.appCycle,"older settings leave the key alone, and a choice is kept")

        // Keys are added where the settings are read as a whole, since the search key has to be known.
        func reread(_ map:CommandMap) -> CommandMap {
            var saved = Preferences()
            saved.commands = map
            return try! JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(saved)).commands ?? CommandMap(keys:[:])
        }
        var earlier = CommandMap()
        earlier.keys[.spread] = nil
        earlier.revision = 3
        check(CommandMap().keys[.spread] == KeyChord(kVK_ANSI_T) && reread(earlier).keys[.spread] == KeyChord(kVK_ANSI_T) &&
              reread(earlier).revision == CommandMap.current,"settings from the last version gain ⌃⌥T")
        earlier.keys[.swap] = KeyChord(kVK_ANSI_T)
        check(reread(earlier).keys[.spread] == nil && reread(earlier).keys[.swap] == KeyChord(kVK_ANSI_T),"unless the key is in use")
        var cleared = CommandMap()
        cleared.keys[.spread] = nil
        check(reread(cleared).keys[.spread] == nil && CommandMap().isDefaultPlacement(.spread),"removed since, it stays removed")
        check(DeckCommand.movement.contains(.spread) && DeckCommand.spread.needsList,"listed among the commands, and it reads every window")

        m.show(preview:true)
        check(key(m,kVK_ANSI_Slash,.command) && m.page == .guide,"⌘/ opens the usage page")
        check(key(m,kVK_Escape) && m.page == .deck,"and Esc returns to the list")
    }
}
