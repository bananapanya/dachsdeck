import AppKit

extension DeckModel {
    /// macOS starts Finder again at once, and its desktop would blink for nothing.
    func quitRefusal(_ row: WindowItem) -> String? {
        row.bundleID == "com.apple.finder" ? "Finder는 종료할 수 없습니다" : nil
    }
    /// Asks as ⌘Q would, so the app may still ask about unsaved changes.
    static func quit(_ row: WindowItem) -> Bool {
        guard let bundle = row.bundleID, let app = NSRunningApplication(processIdentifier:row.pid),
              app.bundleIdentifier == bundle else { return false }
        return app.terminate()
    }

    /// ⌘⇧W closes the windows chosen together, or the selected one, like every other action on the list.
    func closeSelection() {
        if multiple { dismiss(group); return }
        // Only a row in view. A selection left over from another list is not what anyone means to close.
        guard let row = current, filtered.contains(where:{ $0.id == row.id }) else { return }
        if row.launch != nil { feedback("열린 창이 없는 앱입니다"); return }
        // Closing the window that holds the tab would take its other tabs along.
        if row.tab != nil { feedback("탭은 여기서 닫을 수 없습니다 · ↩로 전환한 뒤 브라우저에서 닫으세요"); return }
        dismiss([row])
    }

    /// Closes windows, or quits their apps, and keeps the list open so the next one can follow.
    /// The windows leave the list at once. One that its app keeps open, to ask about unsaved changes, comes back.
    /// `switching` goes on with the window switch that is under way, as the ⌘Tab of macOS does after Q.
    func dismiss(_ targets: [WindowItem], quit: Bool = false, switching: Bool = false) {
        guard !busy, demo || access, !targets.isEmpty else { return }
        if quit, let reason = targets.lazy.compactMap(quitRefusal).first { feedback(reason); return }
        if !switching { hold = false }
        filling = nil
        let apps = Dictionary(targets.map { ($0.pid,$0) },uniquingKeysWith:{ first,_ in first })
        let ids = Set(targets.map(\.id))
        let windows = Set(rows.filter { quit ? apps[$0.pid] != nil : ids.contains($0.id) }.map(\.id))
        let leaves = { (row: WindowItem) in windows.contains(row.tab?.window ?? row.id) }
        // The row below takes the selection, or the one above at the end of the list.
        let list = filtered, start = list.firstIndex { $0.id == selected } ?? 0
        let next = (list[start...].first { !leaves($0) } ?? list[..<start].last { !leaves($0) })?.id
        let finish = { [self] (refused: Set<UUID>) -> Set<UUID> in
            let gone = windows.subtracting(refused)
            rows.removeAll { gone.contains($0.id) }
            tabs.removeAll { gone.contains($0.window) }
            marked.removeAll { gone.contains($0) }
            if marked.count < 2 { ratio = nil }
            findLaunchers()
            findTabs()
            // A window that would not close keeps the selection, so the note below is about the row in view.
            let kept = filtered.first { $0.id == selected }.map { !gone.contains($0.tab?.window ?? $0.id) } == true
            if !kept { selected = filtered.contains { $0.id == next } ? next : filtered.first?.id }
            if !multiple { destination = nil }
            if let row = targets.first(where:{ refused.contains($0.id) }) { feedback("‘\(row.app)’에서 요청을 처리하지 못했습니다") }
            else if !quit { feedback("창 \(gone.count)개 닫음") }
            else { feedback(apps.count == 1 ? "‘\(targets[0].app)’ 종료" : "앱 \(apps.count)개 종료") }
            if hold { syncPanel() }
            return gone
        }
        // When the app in front quits, macOS hands the keys to the next one. The switch goes on, so take them back.
        if switching { keyUntil = Date().addingTimeInterval(3) }
        if demo { _ = finish([]); return }
        if quit {
            // Asking an app to quit returns at once, so nothing here has to wait for it.
            var refused = Set<UUID>()
            for (pid,row) in apps where !Self.quit(row) { refused.formUnion(rows.filter { $0.pid == pid }.map(\.id)) }
            follow(finish(refused))
            return
        }
        busy = true
        let close = closeWindow
        worker.async { [weak self] in
            var refused = Set<UUID>()
            for row in targets where !close(row) { refused.insert(row.id) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                guard self.access else { return }
                self.follow(finish(refused))
            }
        }
    }

    /// A closing window still answers for a moment, and an app takes a while to quit. They stay out of the list
    /// meanwhile. The last look says so if one is still there.
    private func follow(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        leaving.formUnion(ids)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [weak self] in
            guard let self, self.panelVisible(), !self.demo else { return }
            self.refresh()
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1.8) { [weak self] in
            guard let self else { return }
            self.leaving.subtract(ids)
            guard self.panelVisible(), !self.demo, self.access else { return }
            self.unconfirmed.formUnion(ids)
            self.refresh()
        }
    }
}
