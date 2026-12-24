import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    func checkRules(_ check: (Bool,String) -> Void) {
        let m = DeckModel()
        m.show(preview:true)
        let rows = m.rows, screens = m.screens, a = screens[0], b = screens[1]
        let before = rows.map(\.bounds)
        func key(_ code:Int, _ flags:NSEvent.ModifierFlags) -> Bool {
            let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,
                                     context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:UInt16(code))!
            return m.processKey(e,composing:false)
        }
        m.choose(rows[1])
        m.cycleKey(1)
        m.step(2)
        check(key(kVK_ANSI_X,.option) && m.switchMoves.map(\.target) == [before[1],before[4]],"swap targets on two screens")
        check(m.rows.map(\.bounds) == before,"no move during swap preview")
        m.release()
        check(m.rows[1].bounds == before[4] && m.rows[4].bounds == before[1],"apply swap")
        m.undo()
        check(m.rows.map(\.bounds) == before,"undo both swapped windows")
        m.mark(rows[1]); m.mark(rows[4])
        check(key(kVK_ANSI_X,[.command,.shift]) && m.undoStack.last?.count == 2,"swap marked pair")
        m.undo(); m.clearGroup()
        check(Placement.exchange(rows[1],rows[3],screens:screens).isEmpty,"no swap off-screen")
        m.beginSwitch(1,origin:rows[1])
        m.quick?.toggleSwap()
        m.quick?.arrow(kVK_RightArrow,paired:true)
        check(m.quick?.swapping == false && m.quick?.paired == true,"changing layout disarms swap")
        m.hold = false

        let rule = AppRule(id:"demo.Safari",name:"Safari",excluded:true,tile:.left,displayKey:a.key,displayName:a.name)
        m.openRules(for:rows[0])
        check(m.page == .rules && m.ruleID == rule.id,"open app rules directly")
        m.updateRules { $0.save(rule); $0.reconnect = true }
        check(m.prefs.rules == nil && m.rules.reconnect,"demo rules isolated")
        m.goBack()
        m.toggleWindowExclusion(rows[5])
        check(m.filtered.count == rows.count,"manual search includes exclusions")
        m.beginSwitch(1,origin:rows[1])
        check(m.filtered.map(\.id) == [rows[1].id,rows[2].id,rows[3].id],"app and window exclusion")
        m.hold = false
        m.toggleWindowExclusion(rows[5])
        m.rows = [rows[4]]
        m.beginSwitch(1,origin:rows[4])
        check(m.filtered.isEmpty && m.current == nil,"all excluded yields no target")
        m.release()
        m.rows = rows
        m.applyRule(rule)
        check(m.rows[4].bounds == Tile.left.frame(in:a.work,current:before[4]) && m.rows[0].minimized,"apply to eligible window only")
        m.undo()
        m.show(preview:true)
        check(m.rules == WindowRules() && m.demoExcluded.isEmpty,"demo resets")
        var prefs = Preferences()
        prefs.gap = 12
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        let old = try! encoder.encode(prefs)
        check((try? decoder.decode(Preferences.self,from:old)) == prefs,"previous preferences remain readable")
        var config = WindowRules(reconnect:true)
        config.save(rule)
        prefs.rules = config
        let encoded = try! encoder.encode(prefs)
        check((try? decoder.decode(Preferences.self,from:encoded)) == prefs,"rule preference round trip")
        check(!rows.contains { String(decoding:encoded,as:UTF8.self).contains($0.title) },"rules contain no window titles")

        var tracker = WindowAutomation()
        let now = Date()
        func plan(_ live:[WindowItem], _ displays:[Display], _ elapsed:TimeInterval, background:Bool = true) -> [Placement] {
            tracker.plan(rows:live,screens:displays,rules:config,gap:8,background:background,now:now.addingTimeInterval(elapsed))
        }
        var window = rows[4]
        window.bundleID = rule.id
        check(plan([window],screens,0).isEmpty,"no rules applied to existing windows")
        tracker.displaysChanged([a],now:now.addingTimeInterval(1))
        window.bounds = rows[1].bounds
        check(plan([window],[a],3).isEmpty,"detached monitor does not trigger placement")
        tracker.displaysChanged(screens,now:now.addingTimeInterval(4))
        check(plan([window],screens,4.2).isEmpty,"wait for display to settle")
        check(plan([window],screens,6,background:false).isEmpty,"no automation over panel")
        var other = window
        other.id = UUID()
        check(plan([other],screens,7).isEmpty,"identical title cannot take another window's slot")
        let restored = plan([window],screens,8)
        check(restored.count == 1 && restored[0].target == before[4],"restore detached monitor frame")
        check(plan([window],screens,9).isEmpty,"no restore loop after undo")
        tracker.launched(window.pid,bundle:rule.id,rules:config,now:now)
        var hidden = window
        hidden.hidden = true
        check(plan([hidden],screens,10).isEmpty,"do not unhide for launch")
        check(plan([window],[b],11).isEmpty,"absent rule target is not guessed")
        let launch = plan([window],screens,12)
        check(launch.count == 1 && launch[0].target == Tile.left.frame(in:a.work,current:window.bounds,gap:8),"tile on first eligible launch window")
        check(plan([window],screens,13).isEmpty,"launch fires once")
        tracker.launched(window.pid,bundle:rule.id,rules:config,now:now)
        tracker.terminated(window.pid)
        check(plan([window],screens,14).isEmpty,"ignore terminated launch")
        tracker.launched(window.pid,bundle:rule.id,rules:config,now:now)
        check(plan([window],screens,32).isEmpty,"do not apply a stale launch")
        tracker.launched(window.pid,bundle:rule.id,rules:config,now:now.addingTimeInterval(33))
        tracker.displaysChanged([b],now:now.addingTimeInterval(34))
        tracker.displaysChanged(screens,now:now.addingTimeInterval(36))
        check(tracker.needsScan(rules:config,now:now.addingTimeInterval(37)),"pending placement requests scan")
        config.save(AppRule(id:rule.id,name:rule.name))
        config.reconnect = false
        tracker.rulesChanged(config)
        check(config.apps.isEmpty && !tracker.needsScan(rules:config),"disabled rules idle")
        config.save(rule)
        config.reconnect = true
        window.bounds = before[4]
        check(plan([window],screens,39).isEmpty,"disabling cancels both queued actions, even when re-enabled")
        let later = now.addingTimeInterval(44)
        check(!tracker.needsScan(rules:config,now:now.addingTimeInterval(41)) && tracker.needsScan(rules:config,now:later,idle:2) &&
              !tracker.needsScan(rules:config,now:later,idle:30),"windows of an untouched Mac are not read again")
        let second = Display(id:44,name:b.name,frame:b.frame,work:b.work,hardwareKey:"second")
        let unplugged = Display(id:45,name:b.name,frame:b.frame,work:b.work,hardwareKey:"second")
        var chosen = rule
        chosen.displayKey = second.key
        check(chosen.destination(for:window,screens:[unplugged])?.id == 45,"stable monitor key after ID change")
        check(chosen.destination(for:window,screens:[second,unplugged]) == nil,"ambiguous monitor is skipped")
    }
}
