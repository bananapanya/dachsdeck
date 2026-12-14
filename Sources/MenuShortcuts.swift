import AppKit
import ApplicationServices
import Carbon.HIToolbox

// Scanning only reads exposed menus. Keep the original AX element until the guide closes.
enum MenuShortcuts {
    private struct Node<Element> {
        let role:String
        var title = ""
        var children = [Element]()
        var keys:String?
        var action:ShortcutAction = .none
        var enabled = true

        func matches(_ item:ShortcutItem) -> Bool {
            role == kAXMenuItemRole && enabled && item.enabled && title == item.title && keys == item.keys
        }
    }

    private static let attributes = [kAXRoleAttribute,kAXTitleAttribute,kAXChildrenAttribute,kAXMenuItemCmdCharAttribute,
                                     kAXMenuItemCmdVirtualKeyAttribute,kAXMenuItemCmdGlyphAttribute,
                                     kAXMenuItemCmdModifiersAttribute,kAXEnabledAttribute] as CFArray

    private static func node(_ element:AXUIElement) -> Node<AXUIElement>? {
        AXUIElementSetMessagingTimeout(element,0.12)
        var raw:CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element,attributes,[],&raw) == .success,
              let a = raw as? [AnyObject], a.count == 8, let role = a[0] as? String else { return nil }
        let title = (a[1] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        let keys = label(a[3] as? String,code:a[4] as? Int,glyph:a[5] as? Int,modifiers:a[6] as? Int)
        return Node(role:role,title:title,children:a[2] as? [AXUIElement] ?? [],keys:keys,
                    action:.menu(element),enabled:a[7] as? Bool == true)
    }

    static func read(pid:pid_t, cancelled:() -> Bool) -> [ShortcutGroup] {
        guard pid > 0, !cancelled(), AXIsProcessTrusted() else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.15)
        var bar:CFTypeRef?
        guard AXUIElementCopyAttributeValue(app,kAXMenuBarAttribute as CFString,&bar) == .success,
              let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return groups(bar as! AXUIElement,cancelled:cancelled,read:node)
    }

    static func press(_ item:ShortcutItem, pid:pid_t, stillCurrent:() -> Bool) -> Bool {
        var owner:pid_t = 0
        guard pid > 0, item.enabled, case .menu(let element) = item.action, AXIsProcessTrusted(),
              AXUIElementGetPid(element,&owner) == .success, owner == pid,
              node(element)?.matches(item) == true else { return false }
        // An action can take longer than a read. A timeout may still mean it ran, so never retry.
        AXUIElementSetMessagingTimeout(element,1)
        guard stillCurrent() else { return false }
        return AXUIElementPerformAction(element,kAXPressAction as CFString) == .success
    }

    // Group nested commands by menu path. Ignore separators, recent documents and the system menu.
    private static func groups<Element>(_ bar:Element, cancelled:() -> Bool, read:(Element) -> Node<Element>?) -> [ShortcutGroup] {
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        var remaining = 1500
        var paths = [[String]](), rows = [[String]:[ShortcutItem]]()
        func visit(_ element:Element, path:[String], depth:Int) {
            guard depth < 16 else { return }
            guard !cancelled(), ProcessInfo.processInfo.systemUptime < deadline else { remaining = 0; return }
            remaining -= 1
            guard let node = read(element) else { return }
            var next = path
            switch node.role {
            case kAXMenuBarRole, kAXMenuRole: break
            case kAXMenuBarItemRole, kAXMenuItemRole:
                let title = node.title
                guard !title.isEmpty else { return }
                if path.isEmpty && ["Apple","Apple 메뉴",""].contains(title) { return }
                if node.role == kAXMenuItemRole, !path.isEmpty, let keys = node.keys {
                    let item = ShortcutItem(title:title,keys:keys,action:node.action,enabled:node.enabled)
                    if let index = rows[path]?.firstIndex(where:{ $0.title == title && $0.keys == keys }) {
                        if rows[path]?[index].enabled == false && item.enabled { rows[path]?[index] = item }
                    } else {
                        rows[path,default:[]].append(item)
                    }
                }
                guard !node.children.isEmpty, !title.hasPrefix("최근"), !title.lowercased().contains("recent") else { return }
                next.append(title)
                // Reserve the parent before visiting children, even when the
                // first keyed command belongs to a submenu.
                if rows[next] == nil { paths.append(next); rows[next] = [] }
            default: return
            }
            for child in node.children {
                guard remaining > 0 else { return }
                visit(child,path:next,depth:depth+1)
            }
        }
        visit(bar,path:[],depth:0)
        return cancelled() ? [] : paths.compactMap { path in
            guard let items = rows[path], !items.isEmpty else { return nil }
            return ShortcutGroup(path:path,items:items)
        }
    }

    private static let glyphs:[Int:String] = {
        var map = [kMenuTabRightGlyph:"Tab", kMenuTabLeftGlyph:"⇤", kMenuEnterGlyph:"⌤", kMenuSpaceGlyph:"Space",
                   kMenuDeleteLeftGlyph:"⌫", kMenuDeleteRightGlyph:"⌦", kMenuReturnGlyph:"↩", kMenuReturnR2LGlyph:"↩",
                   kMenuEscapeGlyph:"Esc", kMenuClearGlyph:"⌧", kMenuPageUpGlyph:"⇞", kMenuPageDownGlyph:"⇟",
                   kMenuLeftArrowGlyph:"←", kMenuRightArrowGlyph:"→", kMenuUpArrowGlyph:"↑", kMenuDownArrowGlyph:"↓",
                   kMenuNorthwestArrowGlyph:"↖", kMenuSoutheastArrowGlyph:"↘", kMenuHelpGlyph:"Help"]
        for (index,glyph) in (Array(kMenuF1Glyph...kMenuF12Glyph) + Array(kMenuF13Glyph...kMenuF15Glyph)
                              + Array(kMenuF16Glyph...kMenuF19Glyph)).enumerated() { map[glyph] = "F\(index+1)" }
        return map
    }()

    private static let virtualKeys:[Int:String] = {
        var map = KeyChord.labels
        map.merge([kVK_Tab:"Tab", kVK_Delete:"⌫", kVK_ForwardDelete:"⌦", kVK_Escape:"Esc", kVK_PageUp:"⇞",
                   kVK_PageDown:"⇟", kVK_Home:"↖", kVK_End:"↘", kVK_Help:"Help", kVK_ANSI_Semicolon:";",
                   kVK_ANSI_Quote:"'", kVK_ANSI_Backslash:"\\", kVK_ANSI_KeypadEnter:"⌤", kVK_ANSI_KeypadClear:"⌧",
                   kVK_ISO_Section:"§", kVK_JIS_Yen:"¥", kVK_JIS_Underscore:"_"]) { old,_ in old }
        let functions = [kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
                         kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20]
        for (index,key) in functions.enumerated() { map[key] = "F\(index+1)" }
        return map
    }()

    private static let characters:[Int:String] = [
        3:"⌤", 8:"⌫", 9:"Tab", 10:"↩", 13:"↩", 25:"⇤", 27:"Esc", 32:"Space", 127:"⌫",
        NSUpArrowFunctionKey:"↑", NSDownArrowFunctionKey:"↓", NSLeftArrowFunctionKey:"←", NSRightArrowFunctionKey:"→",
        NSDeleteFunctionKey:"⌦", NSHomeFunctionKey:"↖", NSEndFunctionKey:"↘", NSHelpFunctionKey:"Help",
        NSPageUpFunctionKey:"⇞", NSPageDownFunctionKey:"⇟"
    ]

    private static func keyName(_ char:String?, code:Int?, glyph:Int?) -> String? {
        if let glyph, let key = glyphs[glyph] { return key }
        if let char, char.count == 1, let scalar = char.unicodeScalars.first {
            let value = Int(scalar.value)
            if let key = characters[value] { return key }
            if (NSF1FunctionKey...NSF35FunctionKey).contains(value) { return "F\(value-NSF1FunctionKey+1)" }
            if (0x1100...0x11FF).contains(value) || (0x3130...0x318F).contains(value) || (0xAC00...0xD7A3).contains(value),
               let code, let key = virtualKeys[code] { return key }
            if !CharacterSet.controlCharacters.contains(scalar), !(0xF700...0xF8FF).contains(value) { return char.uppercased() }
        }
        // A zeroed AX record is common on commands without a shortcut. Virtual key 0 also means A.
        guard let code, code != 0 else { return nil }
        return virtualKeys[code]
    }

    private static func label(_ char:String? = nil, code:Int? = nil, glyph:Int? = nil, modifiers:Int?) -> String? {
        guard let key = keyName(char,code:code,glyph:glyph), let modifiers, (0...15).contains(modifiers) else { return nil }
        let mask = AXMenuItemModifiers(rawValue:UInt32(modifiers))
        var result = ""
        if mask.contains(.control) { result += "⌃" }
        if mask.contains(.option) { result += "⌥" }
        if mask.contains(.shift) { result += "⇧" }
        if !mask.contains(.noCommand) { result += "⌘" }
        return result + key
    }

    // Explicit local capture uses the physical key only, independent of the input method.
    static func recordedKeys(_ event:NSEvent) -> String? {
        guard event.type == .keyDown, !event.isARepeat, event.keyCode != kVK_Escape,
              let key = virtualKeys[Int(event.keyCode)] else { return nil }
        let flags = event.modifierFlags
        var prefix = ""
        // AppKit also sets .function on plain arrows and F-keys.
        if flags.contains(.function), key.count == 1, key.first?.isLetter == true { prefix += "fn" }
        if flags.contains(.control) { prefix += "⌃" }
        if flags.contains(.option) { prefix += "⌥" }
        if flags.contains(.shift) { prefix += "⇧" }
        if flags.contains(.command) { prefix += "⌘" }
        return prefix + key
    }

    static func check(_ check:(Bool,String) -> Void) {
        func recorded(_ code:Int, _ flags:NSEvent.ModifierFlags) -> String? {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,
                                         context:nil,characters:"ㅁ",charactersIgnoringModifiers:"ㅁ",isARepeat:false,keyCode:UInt16(code))
            return event.flatMap(recordedKeys)
        }
        check(recorded(kVK_ANSI_A,[.shift,.control,.command,.option]) == "⌃⌥⇧⌘A","capture physical keys with Korean input")
        check(recorded(kVK_ANSI_F,[.function,.control]) == "fn⌃F" && recorded(kVK_F2,.function) == "F2" &&
              recorded(kVK_LeftArrow,[.control,.function,.numericPad]) == "⌃←","capture explicit Fn on letters only")
        check(recorded(kVK_Escape,[]) == nil && recorded(kVK_Function,.function) == nil,"skip Escape and unsupported keys")
        check(label("a",code:0,modifiers:0) == "⌘A" && label("",code:0,glyph:0,modifiers:0) == nil,"AX command default and empty record")
        check(label("ㅅ",code:kVK_ANSI_T,modifiers:7) == "⌃⌥⇧⌘T","AX physical key in Korean input")
        check(label("é",modifiers:0) == "⌘É" && label(" ",modifiers:10) == "⌥Space","AX localized key and no Command")
        check(label(code:kVK_F20,modifiers:8) == "F20" && label(glyph:kMenuF13Glyph,modifiers:8) == "F13","AX function keys")
        check(label("\u{F703}",modifiers:12) == "⌃→" && label(glyph:kMenuDeleteLeftGlyph,modifiers:0) == "⌘⌫","AX special keys")
        let menu:[Node<Int>] = [
            Node(role:kAXMenuBarRole,children:[1]), Node(role:kAXMenuBarItemRole,title:"편집",children:[2]),
            Node(role:kAXMenuRole,children:[4,8,3,5]), Node(role:kAXMenuItemRole,title:"복사",keys:"⌘C"),
            Node(role:kAXMenuItemRole,title:"찾기",children:[6]), Node(role:kAXMenuItemRole,title:"최근 항목",children:[7]),
            Node(role:kAXMenuItemRole,title:"다음 찾기",keys:"⌘G",enabled:false), Node(role:kAXMenuItemRole,title:"문서",keys:"⌘1"),
            Node(role:kAXMenuItemRole,title:"복사",keys:"⌘C",enabled:false)
        ]
        let items = groups(0,cancelled:{ false }) { menu[$0] }
        let copy = ShortcutItem(title:"복사",keys:"⌘C")
        check(items == [ShortcutGroup(title:"편집",items:[copy]),
                        ShortcutGroup(path:["편집","찾기"],items:[ShortcutItem(title:"다음 찾기",keys:"⌘G",enabled:false)])],
              "AX deduplication prefers enabled commands and preserves disabled menu items")
        check(menu[3].matches(copy) && !menu[8].matches(copy) &&
              !menu[3].matches(ShortcutItem(title:"복사",keys:"⌘X")) &&
              !menu[3].matches(ShortcutItem(title:"잘라내기",keys:"⌘C")) &&
              !Node<Int>(role:kAXMenuRole,title:"복사",keys:"⌘C").matches(copy),"AX reject disabled or changed commands")
        var reads = 0
        let cancelled = groups(0,cancelled:{ reads >= 4 }) { reads += 1; return menu[$0] }
        check(cancelled.isEmpty && reads == 4,"discard partial results and stop reading on cancellation")
    }
}
