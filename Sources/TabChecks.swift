import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    /// Browser tabs in search: reading the strip, ranking, and acting on the window that holds a tab.
    func checkTabs(_ check:(Bool,String)->Void) {
        // Made-up windows, numbered like the elements of a real one
        final class Part {
            let tab:String?, current:Bool, silent:Bool, parts:[Part]
            init(_ parts:[Part] = [],tab:String? = nil,current:Bool = false,silent:Bool = false) {
                self.parts = parts; self.tab = tab; self.current = current; self.silent = silent
            }
        }
        var asked = 0, complete = true
        func read(_ window:Part,limit:Int = 1500,until:Int = .max) -> [String] {
            asked = 0
            let result = TabStrip.tabs(in:window,limit:limit,expired:{ asked >= until }) { part in
                asked += 1
                return part.silent ? nil : .init(isTab:part.tab != nil,title:part.tab ?? "",current:part.current,children:part.parts)
            }
            complete = result.complete
            return result.tabs.map { ($0.current ? "*" : "") + $0.title }
        }
        func tab(_ name:String,_ current:Bool = false) -> Part { Part([Part(tab:"닫기 단추")],tab:name,current:current) }
        let strip = Part([tab("하나"),tab("둘",true),Part([tab("묶음 셋"),tab("묶음 넷")]),tab(""),tab("다섯")])
        let window = Part([Part([Part(),Part([strip])]),Part()])
        check(read(window) == ["하나","*둘","다섯","묶음 셋","묶음 넷"],"read tabs, grouped ones included, and skip nameless ones")
        check(!read(window).contains { $0.contains("닫기") },"never look inside a tab")
        check(read(Part([Part(),Part([Part()])])).isEmpty,"a window without tabs")
        let deep = (0..<40).reduce(tab("깊은 탭")) { inner,_ in Part([inner]) }
        check(read(deep) == ["깊은 탭"] && read(Part((0..<5000).map { _ in Part() })).isEmpty && asked == 1500,"stop after a set number of elements")
        check(complete,"a window too large to search is not a slow one")
        check(read(strip,until:3) == ["하나","*둘"] && !complete,"keep what was read when time runs out")
        let page = Part([Part([tab("페이지 안의 탭")])])
        check(read(Part([strip,page])) == ["하나","*둘","다섯","묶음 셋","묶음 넷"] && asked == 11 && complete,"stay out of the page once the tabs are found")
        check(read(Part([page,Part([tab(""),Part([tab("묶음 하나")])])])) == ["묶음 하나"],"a group in a strip whose other tabs have no name")
        check(read(Part([Part(silent:true),strip])) == ["하나","*둘","다섯","묶음 셋","묶음 넷"] && !complete,"an element that does not answer hides only itself")
        check(read(Part(silent:true)).isEmpty && !complete,"a browser that does not answer is not one without tabs")

        check(["GitHub - 메모리 사용량 - 128MB","GitHub - 메모리 사용량 많음 - 1.2GB","GitHub - 비활성 탭 - 96.4MB 확보됨","GitHub - 비활성 탭",
               "GitHub - Memory usage - 16.0 MB","GitHub - High memory usage - 2GB","GitHub - Inactive tab - 1,024MB freed up",
               "GitHub - 이름이 지정되지 않은 그룹에 속함 - 메모리 사용량 - 15.8MB","GitHub - Part of unnamed group"].allSatisfy { TabStrip.name($0) == "GitHub" },
              "remove what Chrome adds about memory and unnamed groups")
        check(["음악 - 오디오 재생","문서 - 업무 그룹에 속함","메모리 사용량 줄이기","RAM - 16GB","A - B - 3"].allSatisfy { TabStrip.name($0) == $0 },
              "keep titles, groups and sound notes")
        check(TabStrip.name("음악 - 오디오 재생 - 메모리 사용량 - 88MB") == "음악 - 오디오 재생","keep other notes next to memory")

        let m = DeckModel()
        m.show(preview:true)
        let trip = m.rows[0], docs = m.rows[4]
        func names() -> [String] { m.filtered.map { ($0.tab == nil ? "" : "탭 ") + $0.title } }
        func pick(_ name:String) -> WindowItem? { m.filtered.first { $0.tab?.title == name } }
        check(names().count == 6 && m.tabRows.isEmpty,"no tabs before searching")
        m.search("교토")
        check(names() == ["여행 일정 · 교토의 작은 책방","탭 교토 3월 날씨","탭 교토역 근처 지도","탭 교토 숙소 비교"],"windows first, then tabs in order, without the tab already shown")
        check(m.current?.id == trip.id && m.filtered[1].id != trip.id && m.filtered[1].bounds == trip.bounds && m.filtered[1].app == "Safari","a tab describes its window")
        m.search("ㅅㅂㅌ ㅇㅂㄹㅅ"); check(names().isEmpty,"initials that match nothing")
        m.search("ㄱㅌ ㄴㅆ"); check(names() == ["탭 교토 3월 날씨"],"initials")
        m.search("tnrth"); check(names() == ["탭 교토 숙소 비교"],"Korean typed with the English layout")
        m.search("safari"); check(!names().contains { $0.hasPrefix("탭") },"a browser's name alone lists no tabs")
        m.search("safari 숙소"); check(names() == ["탭 교토 숙소 비교"],"browser and title together")
        m.rows[4].app = "교토 브라우저"
        m.search("교토 브라우저"); check(m.tabRows.isEmpty,"a browser's full name lists no tabs that share one of its words")
        m.search("교토"); check(m.tabRows.contains { $0.title == "교토 숙소 비교" },"one word of it still finds titles")
        m.search("브라우저 숙소"); check(m.tabRows.map(\.title) == ["교토 숙소 비교"],"or narrows the search")
        m.rows[4].app = docs.app
        m.search("svlt"); check(!names().contains { $0.hasPrefix("탭") },"scattered letters never match a tab")
        m.search("닥스덱"); check(names().isEmpty && m.current == nil,"no match")

        // Actions work on the window and show the tab
        m.search("숙소")
        let found = m.filtered[0]
        check(m.current?.id == found.id && m.subject?.id == docs.id && m.subject?.tab?.id == found.id && m.subjects.map(\.id) == [docs.id],"a tab stands for its window")
        m.activate()
        check(m.message == "탭 전환 완료" && m.rows[4].title == "교토 숙소 비교" && m.selected == docs.id && m.undoStack.isEmpty,"switch to a tab")
        check(names() == ["교토 숙소 비교"],"the window now shows that tab, so it is listed once")
        m.search("swift evolution")
        m.arrange(.left)
        let half = Tile.left.frame(in:m.screens[1].work,current:docs.bounds)
        check(m.rows[4].title == "Swift Evolution" && m.rows[4].bounds == half && m.undoStack.count == 1,"switch to a tab and place its window")
        check(m.undoStack[0][0].window.tab == nil && m.undoStack[0][0].window.id == docs.id,"undo knows only the window")
        m.search("숙소"); m.activate(); m.undo()
        check(m.rows[4].bounds == docs.bounds && m.rows[4].title == "교토 숙소 비교","undoing a placement leaves the tab alone")
        m.search("evolution"); m.executeDirect(.tile(.right)); m.search("숙소"); m.executeDirect(.tile(.right))
        check(m.rows[4].bounds == Tile.wideRight.frame(in:m.screens[1].work,current:docs.bounds),"placement keys step through sizes across tabs of one window")
        m.search("날씨"); m.activate()
        check(m.rows[0].minimized == false && m.rows[0].title == "교토 3월 날씨","restore a minimized window to show its tab")
        m.search("지도"); m.destination = 2; m.transfer()
        check(m.rows[0].screen(m.screens)?.id == 2 && m.rows[0].title == "교토역 근처 지도","move the window to another display with the tab")
        m.search("날씨"); if let row = m.current { m.bringHere(row) }
        check(m.rows[0].screen(m.screens)?.id == m.mouseScreenID && m.rows[0].title == "교토 3월 날씨","bring the window here with the tab")

        m.search("숙소"); m.search("evolution")
        if let row = pick("Swift Evolution") { m.mark(row) }
        check(m.marked.isEmpty && m.message.contains("탭 대신 창"),"tabs cannot be grouped")
        if let row = pick("Swift Evolution") { m.inspect(row) }
        check(m.page == .inspector && m.aliasID == docs.id && m.query.isEmpty && m.selected == docs.id,"details belong to the window")
        m.goBack()
        m.search("evolution"); if let row = m.current { m.bookmark(row,number:7) }
        check(m.slots[7]?.name == "Safari","pin the browser from its tab")

        // Where tabs are not offered
        m.search("evolution"); check(m.filtered.count == 1 && m.tabRows.count == 1,"a tab that is not showing")
        m.filter(.recovery); check(m.filtered.isEmpty,"hidden windows list no tabs")
        m.filter(.all); m.beginSwitch(1,origin:m.rows[1])
        check(!m.filtered.contains { $0.tab != nil },"switching never offers tabs")
        m.hold = false; m.search(""); m.search("evolution")
        check(m.filtered.count == 1 && m.tabRows.count == 1,"tabs return after switching")
        m.configure(\.tabs,false)
        check(m.tabRows.isEmpty && m.filtered.isEmpty && m.searchName == "창과 앱","turned off")
        m.configure(\.tabs,true)
        m.rows.removeAll { $0.id == docs.id }
        check(m.tabRows.isEmpty,"a tab goes with its window")
        m.didHide()
        check(m.tabs.isEmpty && m.tabHits.isEmpty && m.tabScores.isEmpty,"forget every title when the list closes")

        // Ranking against apps to open, and the limit
        let full = DeckModel()
        full.show(preview:true)
        full.catalog = ["교토 지하철","지도 교토"].map { InstalledApp(name:$0,aliases:[],bundle:"test."+$0,url:URL(fileURLWithPath:"/System/Applications/Maps.app")) }
        full.search("교토")
        check(full.filtered.map { $0.launch != nil ? "앱 "+$0.title : $0.title } ==
              ["여행 일정 · 교토의 작은 책방","앱 교토 지하철","교토 3월 날씨","교토역 근처 지도","교토 숙소 비교","앱 지도 교토"],"better matches first, apps before tabs on a tie")
        full.tabs = (0..<300).map { BrowserTab(window:full.rows[4].id,node:nil,title:"문서 \($0)",current:false) }
        full.findTabs(); full.search("문서")
        check(full.tabRows.count == 12 && full.tabRows[0].title == "문서 0","list only the best tabs")

        // Results that arrive while someone is typing
        let live = DeckModel()
        live.rows = Demo.items(); live.screens = Demo.screens; live.page = .deck
        live.search("교토")
        check(live.selected == live.rows[0].id && live.tabRows.isEmpty,"windows show before the tabs are read")
        let sample = Demo.tabs(live.rows)
        live.acceptTabs(sample)
        check(live.selected == live.rows[0].id && live.tabRows.count == 3,"tabs join without moving the selection")
        live.search("숙소")
        live.acceptTabs([]); check(live.selected == nil,"nothing left to select")
        live.acceptTabs(sample); check(live.current?.title == "교토 숙소 비교","select the best match once tabs arrive")
        live.search("교토"); live.step(2)
        let chosen = live.selected
        live.acceptTabs(sample); check(live.selected == chosen && live.current?.tab != nil,"a chosen tab stays selected when tabs are read again")
        live.acceptScan(live.rows); check(live.selected == chosen && live.tabRows.count == 3,"and when the windows are read again")
        live.forgetTabs(); check(live.tabs.isEmpty && live.tabRows.isEmpty,"nothing is kept")

        // Reading in the background, with made-up answers
        let busy = DeckModel()
        var reads = 0, answers = [(tabs:[BrowserTab],complete:Bool)](), known = [Int](), open = false
        func settle() { for _ in 0..<200 where busy.tabsLoading { RunLoop.main.run(until:Date()+0.005) } }
        busy.rows = live.rows; busy.screens = Demo.screens; busy.page = .deck; busy.access = true
        busy.panelVisible = { open }
        busy.readTabs = { _,tabs in reads += 1; known.append(tabs.count); return answers.isEmpty ? (sample,true) : answers.removeFirst() }
        busy.search("교토")
        check(!busy.tabsLoading && !busy.tabsRead,"nothing is read while the list is closed")
        open = true; busy.search("")
        check(!busy.tabsLoading,"nothing is read before typing")
        busy.search("숙소")
        check(busy.tabsLoading && busy.filtered.isEmpty,"say that tabs are being read")
        settle()
        check(reads == 1 && busy.current?.title == "교토 숙소 비교","list them once they are read")
        busy.search("숙"); check(!busy.tabsLoading,"one reading serves the whole search")
        busy.tabsRead = false; answers = [([],false),(sample,true)]
        busy.search("숙소"); settle()
        check(reads == 3 && busy.tabRows.count == 1 && busy.tabsRead,"ask a busy browser once more")
        busy.tabsRead = false; answers = [(sample,false),(sample,false)]
        busy.search("숙"); settle()
        check(reads == 5 && !busy.tabsLoading && busy.tabRows.count == 1,"but not forever")
        busy.search("숙소"); settle()
        check(reads == 6 && busy.tabsRead && known == [0,6,0,6,6,6],"the next letter asks again, and knows the tabs listed so far")
        busy.tabsRead = false; busy.search("숙"); busy.didHide(); open = false
        RunLoop.main.run(until:Date()+0.05)
        check(busy.tabs.isEmpty && !busy.tabsLoading,"an answer that comes after closing is dropped")

        let old = try! JSONDecoder().decode(DeckOptions.self,from:Data("{}".utf8))
        var off = DeckOptions(); off.tabs = false
        check(old.tabs && (try! JSONDecoder().decode(DeckOptions.self,from:JSONEncoder().encode(off))).tabs == false,"on by default, and the choice is saved")
    }
}
