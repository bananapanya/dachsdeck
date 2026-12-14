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
        send(kVK_RightCommand,[.command,.capsLock])
        check(guide.tracking,"right Command works with Caps Lock")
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
        let area = CGRect(x:-1280,y:24,width:1280,height:768)
        let panel = ShortcutPanel(area:area,sheet:ShortcutSheet(name:"테스트",icon:nil,groups:nil),theme:.dark)
        check(!panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel),
              "guide preserves focus")
        check(area.contains(panel.frame),"guide fits the pointer display")
        panel.update([])
        panel.update(mac)
        if WindowBridge.permitted { localMenu(check) }
    }

    // Exercise the AX attribute conversions on this process's own AppKit menu.
    private static func localMenu(_ check:(Bool,String) -> Void) {
        let original = NSApp.mainMenu
        defer { NSApp.mainMenu = original }
        let bar = NSMenu()
        let edit = NSMenu(title:"편집")
        let find = NSMenu(title:"찾기")
        bar.addItem(withTitle:"테스트",action:nil,keyEquivalent:"").submenu = NSMenu(title:"테스트")
        bar.addItem(withTitle:"편집",action:nil,keyEquivalent:"").submenu = edit
        edit.addItem(withTitle:"복사",action:nil,keyEquivalent:"c")
        edit.addItem(withTitle:"단축키 없음",action:nil,keyEquivalent:"")
        edit.addItem(withTitle:"찾기",action:nil,keyEquivalent:"").submenu = find
        find.addItem(withTitle:"이전",action:nil,keyEquivalent:"g").keyEquivalentModifierMask = [.command,.shift]
        NSApp.mainMenu = bar
        let actual = MenuShortcuts.read(pid:getpid(),cancelled:{ false })
        // Bundled apps can also get Dictation and Character Viewer entries from macOS.
        let items = actual.first { $0.title == "편집" }?.items ?? []
        check(items.contains(ShortcutItem(title:"복사",keys:"⌘C")) && !items.contains { $0.title == "단축키 없음" },
              "read a real local menu without keyless commands")
        check(actual.contains(ShortcutGroup(title:"편집 › 찾기",items:[.init(title:"이전",keys:"⇧⌘G")])),
              "read a real local submenu and modifiers")
    }
}
