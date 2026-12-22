import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    /// Placement keys, pinned apps, opening apps from search and dragging with a modifier.
    func checkEveryday(_ check:(Bool,String)->Void) {
        let m = DeckModel()
        m.show(preview:true)
        let rows = m.rows, a = m.screens[0], b = m.screens[1], start = rows[1].bounds
        func at(_ tile:Tile) -> Bool { m.rows[1].bounds == tile.frame(in:a.work,current:start) }
        m.choose(rows[1])
        for tile in [Tile.left,.wide,.one,.left] {
            m.executeDirect(.tile(.left))
            check(at(tile),"repeat left " + tile.rawValue)
        }
        m.executeDirect(.tile(.right))
        check(at(.right),"another direction starts at a half")
        m.executeDirect(.tile(.fill))
        check(at(.fill),"fill")
        m.executeDirect(.tile(.fill))
        check(m.rows[1].bounds == start,"fill again returns to the size before any tile")
        m.executeDirect(.tile(.left))
        m.rows[1].bounds.origin.x += 40
        m.executeDirect(.tile(.left))
        check(at(.left),"a window moved by hand starts over")

        m.arrange(unit:CGRect(x:0.5,y:0.25,width:0.5,height:0.5))
        check(m.rows[1].bounds == CGRect(x:800,y:265,width:800,height:470),"place into a drawn area")
        let size = CGSize(width:600,height:400)
        check(DesktopPreview.unit(from:CGPoint(x:599,y:399),to:CGPoint(x:310,y:-20),in:size) == CGRect(x:0.5,y:0,width:0.5,height:1),
              "drawn area snaps to cells and stays on screen")

        // Settings
        var older = Preferences()
        older.search = .k
        older.commands = CommandMap(enabled:false,keys:[.swap:KeyChord(kVK_LeftArrow)],revision:1)
        older.slots = [4:AppSlot(bundle:"com.apple.Safari",name:"Safari")]
        let decoded = try! JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(older))
        check(decoded.commands?.keys[.swap] == KeyChord(kVK_LeftArrow) && decoded.commands?.keys[.tile(.left)] == nil &&
              decoded.commands?.keys[.tile(.bottomRight)] == nil && decoded.commands?.keys[.tile(.right)] == KeyChord(kVK_RightArrow) &&
              decoded.commands?.enabled == false,"older bindings gain only free placement keys")
        check(decoded.slots == older.slots,"pinned apps survive relaunch")
        let cleared = decoded.commands.map { map -> CommandMap in var map = map; map.keys[.tile(.right)] = nil; return map }!
        check(try! JSONDecoder().decode(CommandMap.self,from:JSONEncoder().encode(cleared)).keys[.tile(.right)] == nil,"a removed key stays removed")
        let real = DeckModel()
        real.changeInputs { $0.search = .k }
        check(real.inputs.search == .k && real.commands.keys[.tile(.bottomRight)] == nil && real.message.isEmpty,"search takes an untouched placement key")
        var fresh = Preferences()
        fresh.search = .k
        check(fresh.map.keys[.tile(.bottomRight)] == nil && fresh.inputs.basicCollision == nil,"no collision before the first change")
        check((try? SettingsFile.decode(JSONEncoder().encode(SettingsFile(fresh,[])))) != nil,"exported settings can always be imported again")

        let keys = Hotkeys()
        var prefs = Preferences()
        prefs.commands = CommandMap()
        prefs.commands?.keys[.favorite(1)] = KeyChord(kVK_ANSI_1)
        prefs.commands?.keys[.favorite(2)] = KeyChord(kVK_ANSI_2)
        prefs.commands?.keys[.tile(.wide)] = KeyChord(kVK_ANSI_W)
        prefs.slots = [2:AppSlot(bundle:"com.apple.finder",name:"Finder")]
        var failed = keys.install(access:true,prefs:prefs,yielding:true)
        var active = Set(keys.custom.values)
        check(!active.contains(.tile(.left)) && !failed.contains("⌃⌥←"),"leave default placement keys to another manager")
        check(active.contains(.tile(.wide)) || failed.contains("⌃⌥W"),"a chosen key stays registered")
        check(!active.contains(.favorite(1)) && (active.contains(.favorite(2)) || failed.contains("⌃⌥2")),"only pinned numbers take a key")
        failed = keys.install(access:true,prefs:prefs)
        active = Set(keys.custom.values)
        check(active.contains(.tile(.left)) || failed.contains("⌃⌥←"),"placement keys return without another manager")
        keys.reset()

        // Pinned apps
        m.show(preview:true)
        m.bookmark(m.rows[3],number:1)
        check(m.slots[1]?.name == "Finder" && m.slots.values.filter { $0.name == "Safari" }.isEmpty && m.prefs.slots == nil,"replace a pinned app")
        m.bookmark(m.rows[3],number:5)
        check(m.slots[1] == nil && m.favorite(m.rows[3]) == 5,"one number per app")
        m.executeDirect(.favorite(5))
        check(m.selected == m.rows[3].id,"open a pinned app")
        func next(_ rows:[WindowItem],_ front:Bool) -> String {
            switch SlotStep(rows,front:front) {
            case .focus(let row): return row.title
            case .hide: return "hide"
            case .open: return "open"
            }
        }
        var one = rows[1], two = rows[5], folded = rows[4]
        one.title = "1"; two.title = "2"; folded.title = "3"; folded.minimized = true
        check(next([one,two],false) == "1" && next([one,two],true) == "2","focus the latest window, then walk through")
        check(next([one,folded],true) == "hide" && next([folded],false) == "3" && next([],false) == "open","hide, restore or open")

        // Opening apps from search
        let installed = AppCatalog.scan()
        check(["com.apple.Safari","com.apple.calculator","com.apple.Terminal"].allSatisfy { id in installed.contains { $0.bundle == id } } &&
              Set(installed.map(\.bundle)).count == installed.count,"list installed apps, including Safari, once each")
        m.show(preview:true)
        func app(_ name:String,_ other:[String] = []) -> InstalledApp {
            InstalledApp(name:name,aliases:other,bundle:"test."+name,url:URL(fileURLWithPath:"/System/Applications/Calculator.app"))
        }
        m.catalog = [app("계산기",["Calculator"]),app("캘린더",["Calendar"]),app("Safari")]
        m.search("calc")
        check(m.filtered.map(\.app) == ["계산기"] && m.current?.launch != nil,"find an app by its English name")
        m.search("ㄱㅅㄱ")
        check(m.filtered.map(\.app) == ["계산기"],"find an app by initials")
        m.search("safari")
        check(m.filtered.count == 3 && m.filtered.last?.launch != nil && m.current?.launch == nil,"open windows come first")
        m.search("calc")
        let before = m.rows.map(\.bounds)
        m.activate(); m.arrange(.left); m.executeDirect(.tile(.right)); m.executeDirect(.zoom); m.transfer()
        m.mark(m.filtered[0]); m.inspect(m.filtered[0])
        check(m.marked.isEmpty && m.page == .deck && m.undoStack.isEmpty && m.rows.map(\.bounds) == before,"an unopened app is never treated as a window")
        m.beginSwitch(1,origin:m.rows[0])
        check(!m.filtered.contains { $0.launch != nil },"switching never offers unopened apps")
        m.hold = false
        m.search("")
        check(m.launchers.isEmpty && m.filtered.count == 6,"clearing search removes apps")
        check(Search.score("rdm",fields:["A rather long document title about nothing much"]) == nil &&
              Search.score("sf",fields:["Safari"]) != nil,"scattered letters only match short names")

        var automation = WindowAutomation(), launched = rows[1]
        launched.bundleID = "test.editor"
        automation.expect(launched.pid,rule:AppRule(id:"test.editor",name:"Editor",tile:.right,displayKey:b.key,displayName:b.name))
        automation.launched(launched.pid,bundle:"test.editor",rules:WindowRules())
        check(automation.awaiting(launched.pid),"wait for the opened app")
        let plan = automation.plan(rows:[launched],screens:[a,b],rules:WindowRules(),gap:0,background:true)
        check(plan.first?.target == Tile.right.frame(in:b.work,current:start) && !automation.awaiting(launched.pid),"open an app straight into place once")

        // Dragging
        func zone(_ x:CGFloat,_ y:CGFloat) -> Tile? { DragGeometry.zone(CGPoint(x:x,y:y),in:[a,b])?.0 }
        check(zone(1599,500) == .right && zone(800,0) == .fill && zone(1599,20) == .topRight && zone(1599,990) == .bottomRight &&
              zone(100,999) == .one && zone(800,999) == .two && zone(800,500) == nil,"snap zones")
        check(DragGeometry.zone(CGPoint(x:-1919,y:500),in:[a,b])?.1 == b,"snap on the screen under the pointer")
        for order in [[a,b],[b,a]] {
            let left = DragGeometry.zone(CGPoint(x:-1,y:500),in:order), right = DragGeometry.zone(CGPoint(x:0,y:500),in:order)
            check(left?.0 == .right && left?.1 == b && right?.0 == .left && right?.1 == a,"each screen owns its side of a shared edge")
        }
        if let edge = Display.connected.first?.frame {
            let drag = WindowDrag(), nowhere = CGPoint(x:-30000,y:-30000)
            drag.begin(nowhere,resize:false)
            drag.track(CGPoint(x:edge.minX+1,y:edge.midY))
            check(!drag.showsSnap,"no snap preview without a window in hand")
            drag.end(nowhere,snap:false)
        }
        let frame = CGRect(x:100,y:100,width:400,height:300)
        check(DragGeometry.moved(frame,size:CGSize(width:200,height:300),from:CGPoint(x:300,y:110),to:CGPoint(x:500,y:210)) ==
              CGRect(x:400,y:200,width:200,height:300),"restored size stays under the pointer")
        check(DragGeometry.resized(frame,from:CGPoint(x:450,y:350),to:CGPoint(x:500,y:380)) == CGRect(x:100,y:100,width:450,height:330) &&
              DragGeometry.resized(frame,from:CGPoint(x:110,y:110),to:CGPoint(x:900,y:900)) == CGRect(x:340,y:300,width:160,height:100),
              "resize from the nearest corner with a minimum size")
    }
}
