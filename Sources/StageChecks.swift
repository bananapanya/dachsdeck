import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    func checkStage(_ check:(Bool,String)->Void) {
        let m = DeckModel()
        m.show(preview:true)
        let rows = m.rows, origin = rows[0], second = rows[4]
        let area = CGSize(width:1024,height:635)
        let many = (0..<47).map { i -> WindowItem in
            var item = rows[i % rows.count]
            item.id = UUID()
            return item
        }
        for style in SwitchStyle.allCases {
            let size = style.size(in:area,count:many.count)
            let pages = many.map { SwitchPage(many,selected:$0.id,style:style,size:size) }
            check(pages.allSatisfy { p in
                p.displayed.contains { $0.id == many[p.index].id } && p.capacity >= p.displayed.count &&
                    Set(p.displayed.map(\.id)).count == p.displayed.count
            },"all selections visible in \(style)")
            check(SwitchPage([],selected:nil,style:style,size:size).displayed.isEmpty,"empty \(style)")
        }
        let aero = SwitchPage(rows,selected:rows.last?.id,style:.aero,size:area)
        check(aero.displayed[0].id == rows.last?.id && aero.displayed[1].id == origin.id,"aero wraps in order")
        check(WindowShots.match(row:origin,frames:[origin.bounds,origin.bounds],titles:[nil,nil]) == nil,"skip ambiguous window")
        check(WindowShots.match(row:origin,frames:[origin.bounds,origin.bounds],titles:[second.title,origin.title]) == 1,"match by title")
        check(WindowShots.match(row:origin,frames:[second.bounds],titles:[origin.title]) == nil,"reject another frame")
        m.beginSwitch(1,origin:origin)
        check(m.useStage && m.style == .overview && m.filtered.count == rows.count,"default window overview")
        m.quick?.arrow(kVK_RightArrow,paired:true)
        let initial = m.selected
        for _ in SwitchStyle.allCases { _ = m.switchKey(kVK_ANSI_V,shift:false,repeated:false) }
        check(m.style == .overview && m.quick?.paired == true && m.selected == initial,"layout survives style changes")
        m.quick?.resetLayout()
        _ = m.switchKey(kVK_ANSI_G,shift:false,repeated:false)
        check(m.groupMode == .apps && m.filtered.count == 5 && m.filtered.first?.id == second.id,"group prefers visible member")
        m.clickSwitch(second)
        check(m.filtered.count == 6 && m.hold && m.current?.id == second.id,"expand group on click")
        _ = m.switchKey(kVK_ANSI_E,shift:false,repeated:false)
        check(m.filtered.count == 5 && m.current?.id == second.id && m.rows[0].minimized,"collapse does not minimize")
        m.quick?.scope = .same
        check(m.filtered.count == 2,"same-app scope never collapses")
        m.quick?.scope = .all
        m.toggleGroup(second)
        m.clickSwitch(origin)
        check(!m.hold && m.current?.id == origin.id,"choose expanded member")
        m.beginSwitch(1,origin:origin)
        check(m.expandedApps.isEmpty && m.filtered.count == 5,"start with folded groups")
        _ = m.switchKey(kVK_Space,shift:false,repeated:false)
        check(!m.useStage && m.filtered.count == 6,"search always sees every window")
        m.beginSwitch(1,origin:second)
        m.selected = rows[1].id
        var cleaned = false
        m.clearShots = { cleaned = true }
        _ = m.switchKey(kVK_ANSI_I,shift:false,repeated:false)
        check(!m.hold && cleaned && !m.rows[1].minimized && m.rows[5].minimized,"switcher focus and thumbnail cleanup")
        m.executeDirect(.concentrate)
        m.manageGroup(origin,collapse:true)
        check(m.rows[0].minimized && m.rows[4].minimized && !m.rows[1].minimized,"collapse one app")
        m.manageGroup(origin,collapse:false)
        check(!m.rows[0].minimized && !m.rows[4].minimized,"unfold one app")
        m.mark(m.rows[1])
        m.mark(m.rows[5])
        m.manageGroup(m.rows[1],collapse:true)
        check(m.rows[1].minimized && m.rows[5].minimized && !m.rows[4].minimized,"collapse selection across apps")
        m.manageGroup(m.rows[1],collapse:false)
        check(!m.rows[1].minimized && !m.rows[5].minimized && m.rows[2].hidden,"restore selection only")
        m.executeDirect(.concentrate)
        check(m.rows[0].minimized && m.rows[4].minimized && !m.rows[1].minimized && !m.rows[5].minimized,"focus keeps selection")
        m.executeDirect(.concentrate)
        check(!m.rows[0].minimized && !m.rows[4].minimized && m.rows[2].hidden,"exit focus keeps hidden windows hidden")
        m.selectStyle(.list)
        m.configure(\.previews,false)
        let data = try! JSONEncoder().encode(m.options)
        let saved = try! JSONDecoder().decode(DeckOptions.self,from:data)
        check(saved.grouping == .apps && saved.previews == false && saved.style == .list,"save appearance")
        check(m.prefs.options == nil,"demo settings isolated")
        let legacy = try! JSONEncoder().encode(DeckOptions())
        let migrated = try! JSONDecoder().decode(DeckOptions.self,from:legacy)
        check(migrated.style == nil && migrated.grouping == nil && migrated.previews == nil,"legacy options decode")
    }
}
