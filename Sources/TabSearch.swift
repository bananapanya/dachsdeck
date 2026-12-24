import AppKit

extension DeckModel {
    /// Tabs that match the search, as rows. Their windows may have moved or closed since the tabs were read.
    var tabRows: [WindowItem] {
        guard options.tabs, !tabHits.isEmpty else { return [] }
        let windows = Dictionary(rows.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
        return tabHits.compactMap { tab in windows[tab.window].map(tab.row) }
    }
    /// A tab stands for its window in every action. The window then also knows which tab to show.
    func holder(_ row: WindowItem) -> WindowItem {
        guard let tab = row.tab, var window = rows.first(where:{ $0.id == tab.window }) else { return row }
        window.tab = tab
        return window
    }
    var searchName: String { options.tabs ? "창, 탭, 앱" : "창과 앱" }

    /// Runs once per keystroke. A word has to match the tab itself, or a browser's name would list all of its tabs.
    func findTabs() {
        let words = query.split(whereSeparator:\.isWhitespace).map(String.init)
        guard options.tabs, !tabs.isEmpty, scope == .tabs || !words.isEmpty else { tabHits = []; tabScores = [:]; return }
        var apps = [UUID:(names:[String],asked:Bool)]()
        for row in rows {
            let names = [row.app] + aliases(row)
            apps[row.id] = (names,Search.score(query,fields:names,loose:false) != nil)
        }
        if scope == .tabs {
            // Asked for by name, all tabs are listed: the one a window shows too, and a browser's name finds its tabs.
            let hits = tabs.compactMap { tab -> (tab:BrowserTab,score:Int)? in
                guard let app = apps[tab.window],
                      let score = Search.score(query,fields:[tab.title]+app.names,loose:false) else { return nil }
                return (tab,score)
            }.enumerated().sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            tabScores = [:]
            tabHits = hits.map(\.element.tab)
            return
        }
        let hits = tabs.compactMap { tab -> (tab:BrowserTab,score:Int)? in
            guard !tab.current, let app = apps[tab.window],
                  // "google chrome" asks for the browser, although many titles contain "google".
                  (app.asked ? [query] : words).contains(where:{ Search.score($0,fields:[tab.title],loose:false) != nil }),
                  let score = Search.score(query,fields:[tab.title]+app.names,loose:false) else { return nil }
            return (tab,score)
        }.enumerated().sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .prefix(12).map(\.element)
        tabScores = Dictionary(hits.map { ($0.tab.id,$0.score) },uniquingKeysWith:max)
        tabHits = hits.map(\.tab)
    }
    /// Reads the tabs only once someone types or asks for all of them. They are forgotten when the list closes,
    /// even if a scan is still under way.
    func loadTabs(again: Bool = false) {
        guard !demo, access, options.tabs, !tabsRead, panelVisible(),
              scope == .tabs || !query.trimmingCharacters(in:.whitespaces).isEmpty else { return }
        tabsRead = true
        tabsLoading = true
        tabsID += 1
        let token = tabsID, windows = rows, known = tabs, read = readTabs
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let found = read(windows,known)
            DispatchQueue.main.async {
                guard let self, self.tabsID == token else { return }
                self.acceptTabs(found.tabs)
                guard !found.complete else { return }
                // A browser was too busy. Ask once more now, and otherwise with the next letter.
                self.tabsRead = false
                if !again { self.loadTabs(again:true) }
            }
        }
    }
    func acceptTabs(_ found: [BrowserTab]) {
        let top = filtered.first?.id
        tabsLoading = false
        tabs = found
        findTabs()
        // Stay on the best match, unless another row was chosen meanwhile.
        if selected == top || !filtered.contains(where:{ $0.id == selected }) { selected = filtered.first?.id }
    }
    func forgetTabs() {
        tabsID += 1
        tabsRead = false
        tabsLoading = false
        tabs = []
        tabHits = []
        tabScores = [:]
        Search.forget()
    }
}
