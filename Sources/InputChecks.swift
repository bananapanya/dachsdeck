import AppKit
import Carbon.HIToolbox

// Exercise events in memory. No input is posted and no macOS preference is changed.
enum InputChecks {
    // Optional registration probe: pass everything through and remove both taps synchronously
    // before returning to the run loop. No keyboard/mouse activity is required or recorded.
    static func registration(_ check:(Bool,String) -> Void) {
        guard WindowBridge.permitted else { print("Input filter registration skipped: no AX permission"); return }
        let scrolling = ScrollFilter()
        scrolling.configure(ScrollSettings(enabled:true,wheel:ScrollAxes()),access:true)
        let enabled = scrolling.active
        scrolling.stop()
        let tab = CommandTab()
        tab.allowed = { false }
        let attached = tab.start()
        tab.stop()
        print("Input filter registration: scroll = \(enabled), Command-Tab = \(attached)")
        check(!scrolling.active,"scroll filter stops synchronously")
    }
    static func scroll(_ check:(Bool,String) -> Void) {
        func event(pixel:Bool = false) -> CGEvent {
            let e = CGEvent(scrollWheelEvent2Source:nil,units:pixel ? .pixel : .line,
                            wheelCount:2,wheel1:2,wheel2:-3,wheel3:0)!
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1,value:1.25)
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2,value:-1.75)
            return e
        }
        func values(_ e:CGEvent) -> [Double] {
            [.scrollWheelEventDeltaAxis1,.scrollWheelEventPointDeltaAxis1,.scrollWheelEventFixedPtDeltaAxis1,
             .scrollWheelEventDeltaAxis2,.scrollWheelEventPointDeltaAxis2,.scrollWheelEventFixedPtDeltaAxis2]
                .map { e.getDoubleValueField($0) }
        }
        var settings = ScrollSettings()
        let wheel = event()
        let before = values(wheel)
        let originalY = NSEvent(cgEvent:wheel)?.scrollingDeltaY ?? 0
        let originalX = NSEvent(cgEvent:wheel)?.scrollingDeltaX ?? 0
        check(settings.apply(to:wheel) == nil && values(wheel) == before,"disabled scroll is unchanged")
        settings.enabled = true
        check(settings.apply(to:wheel) == .wheel,"classify mechanical mouse")
        check(originalY != 0 && NSEvent(cgEvent:wheel)?.scrollingDeltaY == -originalY,"AppKit sees the opposite vertical wheel direction")
        check(originalX != 0 && NSEvent(cgEvent:wheel)?.scrollingDeltaX == originalX,"AppKit preserves horizontal wheel movement")
        check(values(wheel) == before.enumerated().map { $0.offset < 3 ? -$0.element : $0.element },"invert only wheel vertical lines, points and fraction")
        settings.apply(to:wheel)
        check(values(wheel) == before,"double inversion is lossless")
        check(NSEvent(cgEvent:wheel)?.scrollingDeltaY == originalY,"AppKit sees original wheel direction after restoration")
        let track = event(pixel:true)
        track.setIntegerValueField(.scrollWheelEventScrollPhase,value:2)
        let touch = values(track)
        check(settings.apply(to:track) == .touch && values(track) == touch,"leave trackpad intact")
        settings.touch.horizontal = true
        settings.smoothWheel = true
        check(settings.apply(to:track) == .touch && values(track) == touch.enumerated().map {
            $0.offset < 3 ? $0.element : -$0.element
        },"independent horizontal adjustment")
        track.setIntegerValueField(.scrollWheelEventScrollPhase,value:0)
        track.setIntegerValueField(.scrollWheelEventMomentumPhase,value:1)
        check(settings.apply(to:track) == .touch && values(track) == touch,"momentum follows touch direction")
        check(track.getIntegerValueField(.scrollWheelEventMomentumPhase) == 1,"momentum phase preserved")
        let smooth = event(pixel:true)
        check(settings.classify(smooth) == .wheel,"opt-in smooth wheel")
        settings.smoothWheel = false
        check(settings.classify(smooth) == .touch,"pixel input defaults to touch")
        settings.wheel.horizontal = true
        settings.apply(to:wheel)
        check(values(wheel) == before.map { -$0 },"both wheel axes")
        let filter = ScrollFilter()
        filter.configure(settings,access:false)
        check(!filter.active,"no scroll tap without permission")
        filter.configure(ScrollSettings(),access:true)
        check(!filter.active,"no tap for system defaults")
        let tab = CommandTab()
        var result = [Int]()
        tab.onTab = { result.append($0) }
        let e = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_Tab),keyDown:true)!
        e.flags = .maskCommand
        check(settings.apply(to:e) == nil,"wheel filter ignores keys")
        check(tab.consume(.keyDown,event:e) && result == [2],"optional Command-Tab")
        e.flags = []
        check(tab.consume(.keyUp,event:e) && !tab.consume(.keyUp,event:e),"paired key up consumed once")
        e.flags = [.maskCommand,.maskShift]
        check(tab.consume(.keyDown,event:e) && result == [2,3],"reverse Command-Tab")
        _ = tab.consume(.keyUp,event:e)
        for flags:CGEventFlags in [[],.maskAlternate,[.maskCommand,.maskControl],[.maskCommand,.maskAlternate]] {
            e.flags = flags
            check(!tab.consume(.keyDown,event:e),"pass other Tab chords")
        }
        e.flags = .maskCommand
        tab.allowed = { false }
        check(!tab.consume(.keyDown,event:e),"pass through when paused")
        tab.allowed = { true }
        e.setIntegerValueField(.keyboardEventKeycode,value:Int64(kVK_ANSI_C))
        check(!tab.consume(.keyDown,event:e) && result == [2,3],"pass other commands")
    }
    static func settings(_ check:(Bool,String)->Void) {
        let m = DeckModel()
        m.access = true
        m.prefs.gap = 8
        var scrollSyncs = 0, keySyncs = 0
        m.syncScroll = { scrollSyncs += 1 }
        m.syncHotkeys = { keySyncs += 1 }
        m.openCommands()
        m.changeInputs { $0.scroll.enabled = true }
        check(scrollSyncs == 1 && keySyncs == 0 && m.commands == CommandMap(),"scroll works independently")
        m.changeInputs { $0.commands.enabled = true; $0.cycle = .command; $0.search = .d }
        check(keySyncs == 1 && m.switchCycle.releaseFlag == .command,"Command release is active only by choice")
        let legacy = try? JSONEncoder().encode(m.prefs)
        let migrated = legacy.flatMap { try? JSONDecoder().decode(Preferences.self,from:$0) }
        check(migrated?.guideEnabled == true && migrated?.inputBackup?.guideEnabled == true,
              "missing guide setting defaults on for existing preferences and backups")
        m.changeInputs { $0.guideEnabled = false }
        check(!m.prefs.guideEnabled && keySyncs == 2 && scrollSyncs == 1,"guide change reconfigures keyboard monitoring")
        m.resetInputs(.tab)
        check(m.prefs.guideEnabled,"shortcut tab reset restores guide")
        m.undoInputChange()
        check(!m.inputs.guideEnabled && m.inputs.cycle == .command,"undo restores guide setting")
        m.changeInputs { $0.guideEnabled = true }
        m.page = .deck
        m.rows = Demo.items()
        m.screens = Demo.screens
        m.beginSwitch(1,origin:m.rows[1])
        let arrow = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command,.shift],timestamp:0,
                                     windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",
                                     isARepeat:false,keyCode:UInt16(kVK_LeftArrow))!
        check(m.processKey(arrow,composing:false) && m.quick?.paired == true && m.quick?.tile == .left,
              "Cmd+Shift+arrow during Command-Tab previews a pair")
        m.hold = false
        m.openCommands()
        m.recording = .stack
        let chord = KeyChord(kVK_ANSI_X)
        m.record(chord)
        check(m.transferKey?.source == .swap && m.commands.keys[.swap] == chord,"moving a shortcut requires confirmation")
        m.confirmTransfer()
        check(m.commands.keys[.swap] == nil && m.commands.keys[.stack] == chord,"move shortcut atomically")
        m.undoInputChange()
        check(m.commands.keys[.swap] == chord && m.commands.keys[.stack] == nil,"undo shortcut transfer")
        m.recording = .swap
        m.record(KeyChord(kVK_ANSI_Y))
        m.restoreKey(.swap)
        check(m.commands.keys[.swap] == chord,"restore a single key")
        check(m.bindingMatches("ctrl + alt + x",title:"맞바꾸기",key:chord.label),"find hotkey by text")
        check(m.bindingMatches("직전창",title:"직전 창과 맞바꾸기",key:nil),"find action by Korean name")
        m.changeInputs { $0.commands.keys[.stack] = KeyChord(kVK_Space) }
        m.changeInputs { $0.search = .space }
        check(m.inputs.search == .d && m.commands.keys[.stack] == KeyChord(kVK_Space),"basic key cannot displace custom shortcut")
        m.setPreference(\.search,.space)
        check(m.prefs.search == .d,"settings respects reverse key conflict")
        m.changeCommands { $0.keys[.stack] = nil }
        m.changeInputs { $0.commands.directions[.up] = .swap; $0.scroll.touch.horizontal = true }
        let saved = m.inputs
        m.inputTab = .scroll
        m.resetInputs(.tab)
        check(m.scroll == ScrollSettings() && m.commands == saved.commands && m.inputs.search == .d,"scroll-only reset")
        m.undoInputChange()
        check(m.inputs == saved && m.previousInput == nil,"undo reset")
        m.inputTab = .gestures
        m.resetInputs(.tab)
        check(m.commands.directions == CommandMap().directions && m.scroll == saved.scroll,"gesture-only reset")
        m.undoInputChange()
        m.resetInputs(.system)
        check(!m.commands.enabled && !m.scroll.enabled && m.inputs.cycle == .off && m.inputs.search == .off &&
              !m.inputs.rescue && !m.prefs.guideEnabled && m.commands.keys == saved.commands.keys,
              "restore native behavior without forgetting bindings")
        m.undoInputChange()
        check(m.prefs.guideEnabled,"undo restores guide after disabling all shortcuts")
        m.changeInputs { $0.guideEnabled = false }
        let beforeReset = m.inputs
        m.resetInputs(.all)
        check(m.inputs == InputSettings() && m.prefs.gap == 8,"factory restore leaves unrelated settings intact")
        let encoded = try? JSONEncoder().encode(m.prefs)
        if let restored = encoded.flatMap({ try? JSONDecoder().decode(Preferences.self,from:$0) }) {
            m.prefs = restored
        } else { check(false,"persist input backup") }
        m.undoInputChange()
        check(m.inputs == beforeReset && !m.prefs.guideEnabled && m.prefs.gap == 8,"recover settings after relaunch")
        let real = m.prefs
        m.show(preview:true)
        m.changeInputs { $0.scroll.enabled = true }
        m.resetInputs(.all)
        m.undoInputChange()
        check(m.prefs == real && m.scroll.enabled && m.inputs.guideEnabled && !m.prefs.guideEnabled,
              "demo changes never affect live preferences")
    }
}
