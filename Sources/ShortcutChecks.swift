import AppKit
import Carbon.HIToolbox

enum ShortcutChecks {
    static func run(_ check:(Bool,String) -> Void) {
        let model = DeckModel()
        let guide = ShortcutGuide(model:model)
        func send(_ key:Int = kVK_Command, _ flags:NSEvent.ModifierFlags = .command,
                  _ type:NSEvent.EventType = .flagsChanged) {
            let event = NSEvent.keyEvent(with:type,location:.zero,modifierFlags:flags,timestamp:0,
                                        windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",
                                        isARepeat:false,keyCode:UInt16(key))!
            guide.observe(event)
        }
        send()
        check(!guide.tracking,"hold requires Accessibility")
        model.access = true
        send()
        check(guide.tracking,"left Command starts hold")
        send(kVK_Command,[])
        check(!guide.tracking,"early release cancels hold")
        send(kVK_Command,[.command,.capsLock])
        check(guide.tracking,"hold works with Caps Lock")
        send(kVK_RightCommand,.command)
        check(!guide.tracking,"right Command cancels a hold")
        send(kVK_RightCommand,.command)
        check(!guide.tracking,"right Command never starts a hold")
        let right = NSEvent.ModifierFlags(rawValue:NSEvent.ModifierFlags.command.rawValue | UInt(NX_DEVICERCMDKEYMASK))
        send(kVK_Command,right)
        check(!guide.tracking,"left Command does not start a hold while the right one is down")
        send()
        send(kVK_ANSI_C,.command,.keyDown)
        check(!guide.tracking,"copy cancels hold")
        send()
        send(kVK_Tab,.command,.keyDown)
        check(!guide.tracking,"app switching cancels hold")
        send()
        send(kVK_Shift,[.shift,.command])
        send(kVK_Shift,.command)
        check(!guide.tracking,"releasing another modifier cannot start a hold")
        for modifier:NSEvent.ModifierFlags in [.option,.shift,.control,.function] {
            send(kVK_Command,[.command,modifier])
            check(!guide.tracking,"ignore combined modifiers")
        }
        send()
        model.paused = true
        guide.configure()
        send()
        check(!guide.tracking,"pausing cancels and prevents holds")
        model.paused = false
        model.prefs.shortcutGuide = false
        send()
        check(!guide.tracking,"disabled guide stays off")
        model.prefs.shortcutGuide = nil
        model.panelVisible = { true }
        send()
        check(!guide.tracking,"do not cover settings or shortcut recording")

        let mac = MacShortcuts.groups
        let keys = mac.flatMap(\.items).map(\.keys)
        check(keys.contains("⌘Tab") && keys.contains("⇧⌘4") && Set(keys).count == keys.count,"distinct Mac defaults")
        let columns = ShortcutSheet.columns(mac,count:3)
        check(columns.count == 3 && columns.flatMap { $0 }.count == mac.count &&
              mac.allSatisfy { columns.joined().contains($0) },"keep menus intact across columns")
        let nested = ShortcutGroup(path:["파일","내보내기"],items:mac[0].items)
        let roots = [ShortcutGroup(title:"Finder",items:mac[0].items),
                     ShortcutGroup(title:"파일",items:mac[1].items),nested,
                     ShortcutGroup(title:"편집",items:mac[2].items)]
        check(ShortcutSheet.menuNames(roots) == ["Finder","파일","편집"] &&
              ShortcutSheet.inMenu("파일",roots) == [roots[1],nested] &&
              ShortcutSheet.inMenu(nil,roots) == roots, "menu filter includes nested commands")
        for width in 0...5 {
            let ordered = ShortcutSheet.columns(roots,count:width)
            check(ordered.flatMap { $0 } == roots && ordered.contains { $0.contains(roots[1]) && $0.contains(nested) },
                  "column order and nested menu adjacency")
        }
        check(ShortcutSearch("내보내기").filter(roots) == [nested],"search preserves menu path and action")
        let area = CGRect(x:-1280,y:24,width:1280,height:768)
        let panel = ShortcutPanel(area:area,sheet:ShortcutSheet(name:"테스트",icon:nil,groups:nil),theme:.dark)
        check(!panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel),
              "guide preserves focus")
        check(area.contains(panel.frame),"guide fits the pointer display")
        panel.update([])
        panel.search.mode = .typing
        panel.search.query = "cmd+c"
        panel.update(mac)
        check(panel.canBecomeKey && !panel.canBecomeMain && panel.search.query == "cmd+c" &&
              ShortcutSearch(panel.search.query).filter(mac).flatMap(\.items).map(\.keys) == ["⌘C"],
              "keep a live query while app menus finish loading")
        let key = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,
                                   windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",
                                   isARepeat:false,keyCode:UInt16(kVK_ANSI_F))!
        check(!panel.search.capture(key) && panel.search.query == "cmd+c","ordinary search leaves editing shortcuts alone")
        panel.search.mode = .recording
        check(panel.search.capture(key) && panel.search.query == "⌘F" && panel.search.mode == .typing,
              "explicit key search consumes a single chord")
        let next = ShortcutSheet(name:"다음 앱",icon:nil,groups:nil)
        check(next.search.query.isEmpty && !next.search.active,"a new guide starts without search history")
        if WindowBridge.permitted { localMenu(check) }
    }

    private final class MenuTarget: NSObject {
        var presses = 0
        @objc func run(_ sender:NSMenuItem) { presses += 1 }
    }

    // Only invoke a harmless item on this process's own AppKit menu.
    private static func localMenu(_ check:(Bool,String) -> Void) {
        let original = NSApp.mainMenu
        defer { NSApp.mainMenu = original }
        let bar = NSMenu()
        let edit = NSMenu(title:"편집")
        let find = NSMenu(title:"찾기")
        bar.addItem(withTitle:"테스트",action:nil,keyEquivalent:"").submenu = NSMenu(title:"테스트")
        bar.addItem(withTitle:"편집",action:nil,keyEquivalent:"").submenu = edit
        let target = MenuTarget()
        let action = #selector(MenuTarget.run(_:))
        edit.autoenablesItems = false
        find.autoenablesItems = false
        let copy = edit.addItem(withTitle:"복사",action:action,keyEquivalent:"c")
        copy.target = target
        let disabled = edit.addItem(withTitle:"사용 불가",action:action,keyEquivalent:"d")
        disabled.target = target
        disabled.isEnabled = false
        edit.addItem(withTitle:"단축키 없음",action:nil,keyEquivalent:"")
        edit.addItem(withTitle:"찾기",action:nil,keyEquivalent:"").submenu = find
        let previous = find.addItem(withTitle:"이전",action:action,keyEquivalent:"g")
        previous.target = target
        previous.keyEquivalentModifierMask = [.command,.shift]
        NSApp.mainMenu = bar
        let actual = MenuShortcuts.read(pid:getpid(),cancelled:{ false })
        // Bundled apps can also get Dictation and Character Viewer entries from macOS.
        let items = actual.first { $0.title == "편집" }?.items ?? []
        check(items.contains { $0.title == "복사" && $0.keys == "⌘C" && $0.canRun } &&
              !items.contains { $0.title == "단축키 없음" },
              "read a real local menu without keyless commands")
        guard let item = actual.first(where:{ $0.title == "편집 › 찾기" })?.items.first(where:{ $0.title == "이전" }),
              let off = items.first(where:{ $0.title == "사용 불가" }) else {
            check(false,"find a nested and a disabled menu item")
            return
        }
        let pid = getpid()
        check(!off.canRun && !MenuShortcuts.press(off,pid:pid) { true },"ignore disabled menu commands")
        check(!MenuShortcuts.press(item,pid:pid+1) { true } && !MenuShortcuts.press(item,pid:pid) { false },
              "reject a different owner or a lost target")
        check(item.keys == "⇧⌘G" && item.canRun && MenuShortcuts.press(item,pid:pid) { true },
              "press an enabled nested command")
        // AXPress can return before AppKit delivers the menu action.
        let deadline = Date(timeIntervalSinceNow:0.6)
        while target.presses == 0 && Date() < deadline {
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01))
        }
        check(target.presses == 1,"deliver the selected menu action once")
        previous.isEnabled = false
        check(!MenuShortcuts.press(item,pid:pid) { true },"revalidate enabled state after scanning")
        previous.isEnabled = true
        previous.title = "다른 명령"
        check(!MenuShortcuts.press(item,pid:pid) { true },"never invoke a changed command")
    }
}
