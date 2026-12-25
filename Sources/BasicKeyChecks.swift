import AppKit
import Carbon.HIToolbox

enum BasicKeyChecks {
    static func run(_ check:(Bool,String) -> Void) {
        // Stored text of earlier versions, and keys that never existed there
        func read(_ json:String) -> Preferences? { try? JSONDecoder().decode(Preferences.self,from:Data(json.utf8)) }
        let old = read(#"{"search":"⌃⇧Space","cycle":"⌃⌥ Tab","rescue":false}"#)
        check(old?.search == .shiftSpace && old?.cycle == .extra && old?.inputs.rescueChord == nil,"read the stored keys of earlier versions")
        var own = Preferences()
        own.search = SearchKey(chord:KeyChord(kVK_Space,optionKey))
        own.cycle = CycleKey(chord:KeyChord(kVK_ANSI_J,optionKey | cmdKey))
        own.rescueKey = KeyChord(kVK_ANSI_L,controlKey | shiftKey)
        let data = try! JSONEncoder().encode(own)
        check((try? JSONDecoder().decode(Preferences.self,from:data)) == own,"recorded keys survive relaunch")
        check(String(decoding:try! JSONEncoder().encode(Preferences()),as:UTF8.self).contains("⌃⌥Space"),"unchanged keys are stored as before")
        let bad = read(#"{"search":{"code":8,"modifiers":256},"cycle":{"code":48,"modifiers":4096},"rescueKey":{"code":15,"modifiers":0},"gap":8}"#)
        check(bad?.search == .space && bad?.cycle == .option && bad?.inputs.rescueChord == BasicSlot.rescueDefault && bad?.gap == 8,
              "⌘C, ⌃Tab and a bare letter in a settings file are refused")
        check((try? SettingsFile.decode(JSONEncoder().encode(SettingsFile(own,[])))) != nil,"recorded keys can be moved to another Mac")

        // What each slot takes
        check(BasicSlot.search.accepts(KeyChord(kVK_Space,optionKey)) && !BasicSlot.search.accepts(KeyChord(kVK_Space,controlKey)) &&
              !BasicSlot.search.accepts(KeyChord(kVK_ANSI_A,optionKey)),"⌥Space alone may go with one modifier")
        check(BasicSlot.cycle.accepts(KeyChord(kVK_Tab,optionKey)) && !BasicSlot.cycle.accepts(KeyChord(kVK_Tab,optionKey | shiftKey)) &&
              !BasicSlot.cycle.accepts(KeyChord(kVK_ANSI_Q)) && !BasicSlot.cycle.accepts(KeyChord(kVK_Space)) && BasicSlot.cycle.accepts(KeyChord(kVK_ANSI_J)),
              "the switch key leaves ⇧ and the keys used during a switch alone")
        let m = DeckModel()
        m.rows = Demo.items(); m.screens = Demo.screens; m.page = .deck
        m.beginSwitch(1,origin:m.rows[0])
        check((0..<128).filter { code in
            guard code != kVK_Escape && code != kVK_Tab && code != kVK_Delete && code != kVK_ANSI_KeypadEnter else { return false }
            m.hold = true
            return m.switchKey(code,shift:false,repeated:true)
        }.allSatisfy(DeckModel.switchKeys.contains),"no key used during a switch is missing from the list")
        m.hold = false
        check(own.cycle.releaseFlag == .command && CycleKey.extra.releaseFlag == .option && own.cycle.appKey == nil,"letting go of the right key ends the switch")

        // Recording
        let real = DeckModel()
        var syncs = 0
        real.syncHotkeys = { syncs += 1 }
        real.beginRecording(.search)
        check(real.page == .commands && real.capturingKey,"start recording from another page")
        real.capture(KeyChord(kVK_ANSI_C,cmdKey))
        check(real.basicRecording == .search && real.inputs.search == .space && !real.message.isEmpty,"⌘C is refused and recording goes on")
        real.capture(KeyChord(kVK_Tab,optionKey | shiftKey))
        real.capture(KeyChord(kVK_ANSI_R))
        check(real.basicRecording == .search && real.message.contains("숨은 창"),"a key of another basic function is refused")
        real.capture(KeyChord(kVK_LeftArrow))
        check(real.inputs.search == .space && real.commands.keys[.tile(.left)] == KeyChord(kVK_LeftArrow),"a placement key is never taken silently")
        real.capture(KeyChord(kVK_Space,optionKey))
        check(real.inputs.search.label == "⌥Space" && !real.capturingKey && syncs == 1 && real.prefs.searchHint == "⌥Space","record ⌥Space for search")
        real.beginRecording(.cycle)
        real.capture(KeyChord(kVK_ANSI_J))
        check(real.inputs.cycle == .option && real.message.contains("왼쪽 아래"),"the switch key checks commands too")
        real.capture(KeyChord(kVK_ANSI_J,optionKey | cmdKey))
        check(real.inputs.cycle.label == "⌥⌘J" && real.prefs.reservedKeys[KeyChord(kVK_ANSI_J,optionKey | cmdKey | shiftKey)] == "역순 전환","record a switch key and reserve its way back")
        real.recording = .stack
        real.capture(KeyChord(kVK_ANSI_J,optionKey | cmdKey | shiftKey))
        check(real.commands.keys[.stack] == nil && real.recording == .stack,"a command cannot take the way back")
        real.beginRecording(.rescue)
        check(real.recording == nil,"one recording at a time")
        real.goBack()
        check(!real.capturingKey && real.page == .commands,"escape ends only the recording")
        real.beginRecording(.rescue)
        real.capture(KeyChord(kVK_ANSI_L,controlKey | shiftKey))
        check(real.inputs.label(.rescue) == "⌃⇧L","record a key for hidden windows")
        real.undoInputChange()
        check(real.inputs.label(.rescue) == "⌃⌥R","undo a recorded key")
        real.changeInputs { $0.set(.rescue,nil) }
        check(real.inputs.label(.rescue) == "사용 안 함" && real.prefs.reservedKeys[BasicSlot.rescueDefault] == nil,"a cleared key is free")
        real.changeInputs { $0.restore(.rescue); $0.restore(.search); $0.restore(.cycle) }
        check(real.inputs.basicKeys == InputSettings().basicKeys && real.prefs.rescueKey == nil,"restore each default")
        // A key another app holds: registration fails and the earlier key returns.
        real.access = true
        real.syncHotkeys = { real.failedKeys = real.inputs.search == .d ? ["⌃⌥D"] : [] }
        real.beginRecording(.search)
        real.capture(KeyChord(kVK_ANSI_D))
        check(real.inputs.search == .space && real.message.hasPrefix("⌃⌥D 등록 실패"),"a key that cannot be registered changes nothing")

        // Registration and menu
        let keys = Hotkeys()
        let failed = keys.install(access:true,prefs:own)
        check(keys.registered[1] == own.search.chord || failed.contains("⌥Space"),"register the recorded search key")
        check(keys.registered[3] == own.cycle.back || failed.contains("⇧⌥⌘J"),"register the way back of the switch key")
        check(keys.registered[4] == own.rescueKey || failed.contains("⌃⇧L"),"register the recorded key for hidden windows")
        keys.reset()
        check(KeyChord(kVK_ANSI_Minus).menuKey == "-" && KeyChord(kVK_LeftArrow).menuKey.unicodeScalars.first?.value == UInt32(NSLeftArrowFunctionKey) &&
              own.search.chord?.menuModifiers == .option,"menus show recorded keys")

        check(DeckUpdater.percent(50,of:200) == 25 && DeckUpdater.percent(300,of:200) == 100 && DeckUpdater.percent(5,of:-1) == nil,"download percent")
    }
}
