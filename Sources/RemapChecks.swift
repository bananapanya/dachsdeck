import Foundation

// Pure data only. The live key mapping of this Mac is never read or changed here.
enum RemapChecks {
    static func run(_ check:(Bool,String) -> Void) {
        let caps = RemapKey.capsLock, esc = RemapKey.escape, f19 = RemapKey(0x6E)
        var s = RemapSettings(enabled:false,hangul:.command,pairs:[KeyPair(from:caps,to:esc)])
        check(s.mappings(inputSource:f19).isEmpty,"no key changes while off")
        s.enabled = true
        check(s.mappings(inputSource:f19) == [KeyPair(from:.rightCommand,to:f19),KeyPair(from:caps,to:esc)],"right Command becomes the input source key")
        check(s.mappings(inputSource:nil).first?.to == .f18,"F18 stands in until macOS has a key")
        s.hangul = .caps
        check(s.mappings(inputSource:f19) == [KeyPair(from:caps,to:f19)],"one key is changed only once")
        check(!s.free(caps) && s.free(esc) && s.suggestion?.from != caps,"a used key is not offered again")
        s.hangul = .off
        s.pairs = [KeyPair(from:caps,to:esc),KeyPair(from:esc,to:caps),KeyPair(from:f19,to:f19)]
        check(s.mappings(inputSource:nil).count == 2,"swap two keys and skip a key mapped to itself")

        var fresh = RemapSettings()
        check(!fresh.idle,"nothing to warn about before a key is chosen")
        fresh.choose(.command)
        check(fresh.mappings(inputSource:f19) == [KeyPair(from:.rightCommand,to:f19)],"choosing the switch key turns it on")
        fresh.enabled = false
        check(fresh.idle && fresh.mappings(inputSource:f19).isEmpty,"warn while a chosen key is switched off")
        fresh.choose(.off)
        check(!fresh.enabled && !fresh.idle,"choosing no key does not turn it on")
        fresh.add(KeyPair(from:caps,to:esc))
        check(fresh.mappings(inputSource:nil) == [KeyPair(from:caps,to:esc)],"adding a key turns it on")

        let keys = RemapKey.groups.flatMap(\.1)
        check(Set(keys.map(\.0)).count == keys.count && Set(keys.map(\.1)).count == keys.count,"every key and name is unique")
        check(RemapKey(0x3A).name == "F1" && RemapKey(0x45).name == "F12" && RemapKey(0x68).name == "F13" && RemapKey(0x6F).name == "F20","function key numbers")
        check(KeyRemapper.entry(KeyPair(from:.rightCommand,to:f19)) ==
              ["HIDKeyboardModifierMappingSrc":0x7000000E7,"HIDKeyboardModifierMappingDst":0x70000006E],"macOS mapping format")

        let mine = KeyRemapper.entry(KeyPair(from:caps,to:esc)), next = KeyRemapper.entry(KeyPair(from:.rightCommand,to:f19))
        let other = KeyRemapper.entry(KeyPair(from:.rightOption,to:esc)), rival = KeyRemapper.entry(KeyPair(from:caps,to:f19))
        check(KeyRemapper.merge(current:[other,mine],ours:[mine],wanted:[next]) == [other,next],"replace only our own pairs")
        check(KeyRemapper.merge(current:[other,mine],ours:[mine],wanted:[]) == [other],"quitting leaves other tools alone")
        check(KeyRemapper.merge(current:[rival],ours:[],wanted:[mine,next]) == [rival,next],"another tool keeps its key")
        check(KeyRemapper.merge(current:[],ours:[mine],wanted:[mine]) == [mine],"apply again after a restart")

        func hotkey(_ code:Int,_ flags:Int,_ enabled:Bool = true) -> [String:Any] {
            ["enabled":enabled,"value":["parameters":[65535,code,flags],"type":"standard"] as [String:Any]]
        }
        check(InputSourceKey.find(["60":hotkey(80,0x800000),"61":hotkey(49,0xC0000)]) == f19,"read F19 as the input source key")
        check(InputSourceKey.find(["60":hotkey(49,0x40000),"61":hotkey(79,0)]) == .f18,"fall back to the next source key")
        check(InputSourceKey.find(["60":hotkey(80,0x800000,false)]) == nil && InputSourceKey.find(["60":hotkey(80,0x820000)]) == nil &&
              InputSourceKey.find([:]) == nil,"ignore disabled, combined and missing keys")

        var p = Preferences()
        p.remap = RemapSettings(enabled:true,hangul:.command,pairs:[KeyPair(from:caps,to:esc)])
        let copy = (try? JSONEncoder().encode(p)).flatMap { try? JSONDecoder().decode(Preferences.self,from:$0) }
        check(copy == p && copy?.inputs.remap == p.remap,"remap settings survive a relaunch")
        let damaged = Data(#"{"enabled":true,"hangul":"?","pairs":[{"from":57,"to":41},{"from":1,"to":41},{"from":57}]}"#.utf8)
        check((try? JSONDecoder().decode(RemapSettings.self,from:damaged)) ==
              RemapSettings(enabled:true,pairs:[KeyPair(from:caps,to:esc)]),"skip unknown keys without losing the rest")

        let m = DeckModel()
        var syncs = 0
        m.syncRemap = { syncs += 1 }
        m.changeInputs { $0.remap.enabled = true; $0.remap.hangul = .command }
        check(syncs == 1 && m.prefs.remap?.hangul == .command,"changing keys reaches the keyboard once")
        m.changeInputs { $0.scroll.enabled = true }
        check(syncs == 1,"scroll changes leave the keys alone")
        m.inputTab = .remap
        m.resetInputs(.tab)
        check(syncs == 2 && m.inputs.remap == RemapSettings() && m.scroll.enabled,"key-only reset")
        m.undoInputChange()
        check(m.inputs.remap.hangul == .command,"undo key reset")
        m.resetInputs(.system)
        check(!m.inputs.remap.enabled && m.inputs.remap.hangul == .command,"turning everything off keeps the choice")
    }
}
