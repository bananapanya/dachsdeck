import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    func checkTools(_ check:(Bool,String)->Void) {
        check(Search.score("ㅊㅗ개ㅡㄷ",fields:["Chrome"]) != nil,"wrong Korean layout")
        check(Search.score("chrome",fields:["Chrome"])! > Search.score("ㅊㅗ개ㅡㄷ",fields:["Chrome"])!,"exact names win")
        check(Search.score("rldghlrdks",fields:["기획안"]) == nil,"spelling still matters")
        check(Search.score("rlghlrdks",fields:["기획안"]) != nil,"wrong Latin layout")
        let m = DeckModel()
        m.show(preview:true)
        let rows = m.rows, a = m.screens[0], b = m.screens[1]
        m.choose(rows[1])
        m.executeDirect(.neighbor(.left))
        check(m.selected == rows[4].id,"neighbor ignores hidden windows")
        m.executeDirect(.neighbor(.right))
        check(m.selected == rows[1].id,"neighbor across monitor boundary")
        m.executeDirect(.zoom)
        check(m.current?.bounds == a.work,"zoom")
        m.executeDirect(.zoom)
        check(m.current?.bounds == rows[1].bounds,"zoom return")
        m.inspect(rows[1])
        m.aliasText = "회사 프로젝트"
        m.saveAlias()
        m.rows[1].title = "new tab"
        m.search("ㅎㅅ ㅍㄹㅈㅌ")
        check(m.filtered.map(\.id) == [rows[1].id],"alias survives tab title changes")
        m.search("")
        m.bookmark(rows[1],number:3)
        m.executeDirect(.favorite(3))
        check(m.selected == rows[1].id && m.commands.keys[.favorite(3)] == KeyChord(kVK_ANSI_3),"bookmark with hotkey")
        m.inspect(rows[1])
        m.widthText = "99999"
        m.resizeWindow()
        check(m.page == .inspector && m.current?.bounds == rows[1].bounds,"reject oversized exact frame")
        m.widthText = "1280"
        m.heightText = "720"
        m.resizeWindow()
        check(m.current?.bounds.size == CGSize(width:1280,height:720),"point size")
        m.configure(\.displayOnly,true)
        m.beginSwitch(1,origin:rows[1])
        check(m.quick?.scope == .display && m.filtered.allSatisfy { $0.screen(m.screens) == a },"display-only default")
        m.hold = false
        m.show(preview:true)
        let before = m.rows.map(\.bounds)
        m.choose(m.rows[1])
        m.executeDirect(.concentrate)
        check(m.session.minimized.count == 2 && !m.rows[1].minimized && m.rows[5].minimized,"isolate one")
        m.executeDirect(.concentrate)
        check(m.rows[0].minimized && !m.rows[5].minimized && m.rows[2].hidden,"restore only changes made by us")
        m.executeDirect(.gather)
        check(m.rows.allSatisfy { $0.screen(m.screens) == a },"gather windows")
        m.undo()
        check(m.rows.map(\.bounds) == before,"undo gather")
        m.choose(m.rows[1])
        m.configure(\.suggest,true)
        m.configure(\.linked,true)
        m.arrange(.left)
        m.step(1)
        check(m.targetDisplay == a && m.subjects.first?.id == m.rows[1].id,"fill preview keeps the anchor display")
        check(m.filling?.other == .right && !m.filtered.contains(where:{ $0.id == m.rows[1].id }),"opposite suggestions")
        m.choose(m.rows[5])
        m.activate()
        check(m.filling == nil && m.rows[1].bounds.maxX == m.rows[5].bounds.minX && m.session.pair != nil,"fill remaining area")
        let first = m.rows[1].bounds, second = m.rows[5].bounds
        var larger = first
        larger.size.width += 75
        check(m.session.pair?.adjusted(larger,second)?.target.minX == larger.maxX,"drag divider")
        check(m.session.pair?.adjusted(first.offsetBy(dx:20,dy:0),second) == nil,"ignore whole-window drag")
        m.restore(at:0)
        check(m.rows.map(\.bounds) == before,"reconstruct multiple undo entries")
        m.undo()
        check(m.rows[1].bounds == first && m.rows[5].bounds == second,"undo timeline restore")
        m.mark(m.rows[1])
        m.mark(m.rows[5])
        m.ratio = 70
        m.gap = 8
        m.beginSave()
        m.draftName = "7대3"
        m.save()
        let custom = m.library[0]
        let moves = m.groupMoves
        check(moves[0].target.maxX + 8 == moves[1].target.minX && moves[0].target.width > 2*moves[1].target.width,"custom split and gap")
        check(custom.plan(m.rows,screens:m.screens)?.map(\.target) == moves.map(\.target),"custom ratio in workset")
        let vertical = GroupLayout.split.placements(m.group,on:b,gap:8,percent:60)
        var bottom = vertical[1].target
        bottom.origin.y -= 60
        bottom.size.height += 60
        check(LinkedPair(vertical)?.adjusted(vertical[0].target,bottom)?.target.maxY == bottom.minY-8,"vertical linked split")
        // Two linked windows are read only while a drag may be moving their border.
        let resting = DeckModel(), border = LinkedResize()
        var linking = DeckOptions(), held = false, reads = 0
        linking.linked = true
        resting.prefs.options = linking
        resting.access = true
        border.buttonDown = { held }
        border.read = { reads += 1; return $0 }
        border.start(resting)
        resting.session.pair = LinkedPair(vertical)
        RunLoop.main.run(until:Date()+0.15)
        check(resting.session.pair != nil && !border.sampling && reads == 0,"linked windows are left alone until a press")
        held = true
        border.pressed(resting)
        for _ in 0..<200 where reads < 5 { RunLoop.main.run(until:Date()+0.01) }
        check(border.sampling && reads >= 5,"a held button keeps following the border")
        held = false
        for _ in 0..<200 where border.sampling { RunLoop.main.run(until:Date()+0.01) }
        let after = reads
        RunLoop.main.run(until:Date()+0.15)
        check(!border.sampling && reads == after,"reading stops once the button is up and the windows rest")
        border.pressed(resting)
        resting.session.pair = nil
        check(!border.sampling,"unlinking stops the reading at once")
        m.clearGroup()
        m.mark(m.rows[1])
        m.mark(m.rows[4])
        m.beginSave(profile:true)
        m.draftName = "외장 화면"
        m.launchProfile = true
        m.save()
        let profile = m.library[0]
        check(profile.frames?.count == 2 && profile.launch == true,"snapshot workset")
        check(profile.plan(m.rows,screens:[a]) == nil,"missing monitor blocks profile")
        check(profile.plan(m.rows,screens:[b,a])?.map(\.target) == m.group.map(\.bounds),"snapshot retains both displays")
        var prefs = Preferences()
        prefs.options = DeckOptions(theme:.light,linked:true,autoUpdate:true)
        prefs.commands = m.commands
        prefs.rules = WindowRules(reconnect:true)
        let file = SettingsFile(prefs,m.library)
        let data = try! JSONEncoder().encode(file)
        let raw = String(decoding:data,as:UTF8.self)
        check(!m.rows.contains { raw.contains($0.title) } && !raw.contains("live"),"settings export privacy")
        let restored = try! SettingsFile.decode(data)
        check(restored.prefs.options?.autoUpdate == false && restored.prefs.options?.theme == .light && restored.prefs.rules == prefs.rules,"portable preferences")
        check(restored.sets[0].plan(m.rows,screens:[a,b]) != nil,"portable multi-monitor profile")
        let legacy = Data(#"{"gap":8,"cycle":"renamed","options":{"linked":true,"theme":"renamed"},"rules":{"apps":{"a":{"id":"a","name":"A","excluded":true,"tile":"renamed"},"b":{"id":"b"}}}}"#.utf8)
        let old = try? JSONDecoder().decode(Preferences.self,from:legacy)
        check(old?.gap == 8 && old?.cycle == .option && old?.options?.linked == true && old?.options?.outline == true
              && old?.options?.theme == .system && old?.rules?.apps.keys.sorted() == ["a"] && old?.rules?.apps["a"]?.excluded == true,
              "unknown or missing fields keep the other settings")
        let suite = "com.bananapanya.dachsdeck.check.\(UUID().uuidString)"
        if let db = UserDefaults(suiteName:suite) {
            let one = try! JSONEncoder().encode(file.sets[0])
            db.set(Data("[".utf8) + one + Data(#",{"id":"broken"}]"#.utf8),forKey:Shelf.key)
            check(Shelf.load(db).map(\.id) == [file.sets[0].id] && db.data(forKey:Shelf.key + ".unreadable") != nil,
                  "one unreadable layout keeps the others")
            db.set(Data("broken".utf8),forKey:Preferences.key)
            check(Preferences.read(db) == Preferences() && db.data(forKey:Preferences.key + ".unreadable") != nil,
                  "unreadable preferences are kept for recovery")
            db.removePersistentDomain(forName:suite)
        }
        var invalid = file
        invalid.sets[0].frames = []
        let bad = try! JSONEncoder().encode(invalid)
        check((try? SettingsFile.decode(bad)) == nil,"reject invalid profile")
        invalid = file
        invalid.prefs.commands?.keys[.zoom] = KeyChord(kVK_ANSI_X)
        let conflict = try! JSONEncoder().encode(invalid)
        check((try? SettingsFile.decode(conflict)) == nil,"reject duplicate binding")
        var saved = rows[1]
        saved.bundleID = "test.editor"
        var launch = Workset(name:"개발",rows:[saved,rows[4]],screen:a,layout:.pair,gap:0)
        var new = saved
        new.id = UUID()
        new.title = "untitled"
        var other = new
        other.id = UUID()
        launch.bindLaunched([new,other],launched:["test.editor"])
        check(launch.resolve([new,other])[0] == nil,"ambiguous new windows stay unbound")
        launch.bindLaunched([new],launched:["test.editor"])
        check(launch.resolve([new])[0]?.id == new.id,"bind a uniquely launched window")
        m.show(preview:true)
        m.beginSwitch(1,origin:m.rows[0])
        check(m.switchKey(kVK_ANSI_N,shift:false,repeated:false) && m.rows[1].minimized && !m.hold,"switch minimize")
        m.selected = m.rows[4].id
        check(m.switchKey(kVK_ANSI_H,shift:false,repeated:false) && m.rows[0].hidden && m.rows[4].hidden,"hide app")
        check(m.switchKey(kVK_ANSI_W,shift:false,repeated:false) && m.rows.count == 5,"close one")
        check(!UpdatePackage.valid("1.0/../2") && !UpdatePackage.valid("3.0.0-beta") && UpdatePackage.valid("1.0.10"),"release version validation")
        let release = UpdatePackage.Release(tag_name:"v0.10.0",draft:false,prerelease:false,assets:[.init(name:"DachsDeck-0.10.0.dmg",size:200)])
        check((try? release.newer(than:"0.9.9")) == "0.10.0" && (try? release.newer(than:"1.0.0")) == nil,"numeric update order")
        check(!UpdatePackage.trusted(URL(fileURLWithPath:"/usr/bin/true")),"reject another developer")
    }
}
