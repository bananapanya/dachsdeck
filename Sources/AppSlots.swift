import AppKit
import Carbon.HIToolbox

/// An app pinned to a number. Stored with the settings, so it survives quitting either app.
struct AppSlot: Codable, Equatable {
    var bundle: String
    var name: String
}

/// Other window managers that already answer to the ⌃⌥ placement keys.
enum RivalManager {
    static let names = ["com.knollsoft.Rectangle":"Rectangle", "com.knollsoft.Hookshot":"Rectangle Pro",
                        "com.crowdcafe.windowmagnet":"Magnet", "com.hegenberg.BetterSnapTool":"BetterSnapTool",
                        "com.manytricks.Moom":"Moom", "com.divisiblebyzero.Spectacle":"Spectacle"]
    static func running() -> String? {
        NSWorkspace.shared.runningApplications.lazy.compactMap { $0.bundleIdentifier.flatMap { names[$0] } }.first
    }
}

/// What pressing a slot does next, decided from the app's windows in front-to-back order.
enum SlotStep {
    case focus(WindowItem), hide, open
    init(_ windows: [WindowItem], front: Bool) {
        let usable = windows.filter { !$0.minimized }
        if front && !usable.isEmpty {
            // Raising the rearmost window each time walks through all of them.
            if usable.count > 1, let last = usable.last { self = .focus(last) } else { self = .hide }
        } else if let row = usable.first ?? windows.first { self = .focus(row) }
        else { self = .open }
    }
}

extension DeckModel {
    var keysShared: Bool { prefs.options?.shareKeys ?? false }
    /// True while a default placement key is left to another running window manager.
    func withheld(_ command: DeckCommand) -> Bool {
        !demo && rival != nil && !keysShared && commands.isDefaultPlacement(command)
    }
    var slots: [Int:AppSlot] { demo ? demoSlots : prefs.slots ?? [:] }
    func favorite(_ row: WindowItem) -> Int? {
        guard let key = appKey(row) else { return nil }
        return slots.first { $0.value.bundle == key }?.key
    }
    private func appKey(_ row: WindowItem) -> String? { row.launch != nil ? row.bundleID : ruleKey(row) }

    func bookmark(_ row: WindowItem, number: Int?) {
        guard let key = appKey(row) else { feedback("이 앱은 번호를 지정할 수 없습니다"); return }
        var next = slots.filter { $0.value.bundle != key }
        if let number, (1...9).contains(number) { next[number] = AppSlot(bundle:key,name:row.app) }
        if demo { demoSlots = next } else { setPreference(\.slots,next.isEmpty ? nil : next) }
        guard let number, next[number] != nil else { feedback("‘\(row.app)’ 번호 해제됨"); return }
        let command = DeckCommand.favorite(number), binding = KeyChord(KeyChord.numbers[number-1])
        if commands.keys[command] == nil && !commands.keys.values.contains(binding) {
            changeCommands { $0.keys[command] = binding }
        }
        let label = commands.enabled ? commands.keys[command]?.label : nil
        feedback(label.map { "‘\(row.app)’ 앱은 이제 어디서나 \($0) 키로 열립니다" } ?? "‘\(row.app)’ \(number)번 · 전역 단축키는 꺼져 있습니다")
    }
    func clearSlot(_ number: Int) {
        var next = slots
        next[number] = nil
        if demo { demoSlots = next } else { setPreference(\.slots,next.isEmpty ? nil : next) }
    }

    /// Opens the app, brings its latest window forward, walks through its windows, or hides it.
    func openSlot(_ number: Int) {
        guard !busy else { return }
        guard let slot = slots[number] else { commandNotice("\(number)번에 지정한 앱 없음"); return }
        if demo {
            guard let row = rows.first(where:{ ruleKey($0) == slot.bundle }) else { commandNotice("‘\(slot.name)’ 창 없음"); return }
            run([Placement(window:row,target:row.bounds)],focusOnly:true)
            return
        }
        guard access, WindowBridge.permitted else { setPermission(false); return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier:slot.bundle).first(where:{ !$0.isTerminated }) else {
            launch(slot.bundle,name:slot.name)
            return
        }
        // Read only this app. A full scan would wait for unrelated, possibly busy apps.
        let info = AppInfo(pid:app.processIdentifier,name:app.localizedName ?? slot.name,icon:app.icon,hidden:app.isHidden,bundleID:slot.bundle)
        let front = !panelVisible() && NSWorkspace.shared.frontmostApplication?.processIdentifier == info.pid
        let old = cache.filter { $0.pid == info.pid }
        if panelVisible() { cancel() }
        requestID += 1
        loading = false
        busy = true
        worker.async { [weak self] in
            let windows = WindowBridge.ordered(WindowBridge.windows(info,old:old),front:front ? info.pid : nil,recency:[])
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                switch SlotStep(windows,front:front) {
                case .focus(let row): self.run([Placement(window:row,target:row.bounds)],focusOnly:true)
                case .hide: app.hide()
                case .open: self.launch(slot.bundle,name:slot.name)
                }
            }
        }
    }
    private func launch(_ bundle: String, name: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle) else {
            commandNotice("‘\(name)’ 앱이 설치되어 있지 않습니다"); return
        }
        openApp(WindowItem(pid:0,app:name,title:name,bounds:.zero,icon:nil,ax:nil,bundleID:bundle,launch:url))
    }
}
