import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    // Deliver Carbon messages to our own event target. Never inject system keyboard input.
    func checkRegisteredKeys(_ check:(Bool,String) -> Void) {
        var prefs = Preferences()
        prefs.cycle = .extra
        prefs.commands = CommandMap(enabled:true)
        prefs.commands?.keys[.tile(.right)] = KeyChord(kVK_RightArrow)
        connectHotkeys()
        defer { keys.reset() }
        _ = keys.install(access:false,prefs:prefs)
        check(keys.custom.isEmpty,"permissions gate global shortcuts")
        let failed = keys.install(access:true,prefs:prefs)
        let available = keys.custom.values
        check(prefs.commands!.keys.allSatisfy { command,key in
            available.contains(command) || failed.contains(key.label)
        },"every binding is registered or reported")
        print("Direct hotkeys: " + (failed.isEmpty ? "OK" : "unavailable " + failed.joined(separator:", ")))
        guard let id = keys.custom.first(where:{ $0.value == .tile(.right) })?.key else { return }
        func send(_ kind:Int, to keyID:Int = id) {
            var event: EventRef?
            let status = CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kind),GetCurrentEventTime(),0,&event)
            guard status == noErr, let event else { check(false,"create local Carbon event"); return }
            var token = EventHotKeyID(signature:Hotkeys.signature,id:UInt32(keyID))
            let set = SetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                        MemoryLayout<EventHotKeyID>.size,&token)
            check(set == noErr && SendEventToEventTarget(event,GetApplicationEventTarget()) == noErr,"receive local Carbon event")
        }
        model.show(preview:true)
        model.changeCommands { $0.keys[.tile(.right)] = KeyChord(kVK_RightArrow) }
        model.choose(model.rows[1])
        let before = model.rows.map(\.bounds)
        send(kEventHotKeyPressed)
        send(kEventHotKeyPressed)
        check(model.undoStack.count == 1 && model.rows[1].bounds == Tile.right.frame(in:model.screens[0].work,current:before[1]),"one action per press")
        send(kEventHotKeyReleased)
        model.undo()
        model.beginSwitch(1,origin:model.rows[1])
        send(kEventHotKeyPressed)
        send(kEventHotKeyReleased)
        check(model.quick?.tile == .right && model.rows.map(\.bounds) == before,"registered hotkey keeps the switch preview")
        model.hold = false
        model.openCommands()
        model.recording = .stack
        send(kEventHotKeyPressed)
        send(kEventHotKeyReleased)
        check(model.recording == .stack && !model.message.isEmpty && model.rows.map(\.bounds) == before,"registered shortcut is captured without executing")
        model.goBack()
        model.goBack()
        if let trigger = keys.custom.first(where:{ $0.value == .gesture })?.key {
            let location = gesture.location
            var cursor = CGPoint.zero
            gesture.location = { cursor }
            model.choose(model.rows[1])
            send(kEventHotKeyPressed,to:trigger)
            cursor.x = -60
            send(kEventHotKeyPressed,to:trigger)
            check(gesture.active && model.rows.map(\.bounds) == before,"held gesture only previews")
            send(kEventHotKeyReleased,to:trigger)
            check(!gesture.active && model.rows[1].bounds == Tile.left.frame(in:model.screens[0].work,current:before[1]),"gesture release executes from its original position")
            model.undo()
            send(kEventHotKeyPressed,to:trigger)
            cursor.x += 12
            send(kEventHotKeyReleased,to:trigger)
            check(model.undoStack.isEmpty && model.rows.map(\.bounds) == before,"neutral release does not move windows")
            var clicked: DeckCommand?
            gesture.begin(menu:true,map:model.commands,library:[]) { clicked = $0 }
            gesture.finish()
            check(clicked == .panel,"menu click still opens search")
            gesture.begin(menu:true,map:model.commands,library:[]) { clicked = $0 }
            cursor.y -= 80
            gesture.finish()
            check(clicked == .tile(.center),"menu drag triggers its direction")
            gesture.location = location
        }
        prefs.commands?.enabled = false
        _ = keys.install(access:true,prefs:prefs)
        check(keys.custom.isEmpty,"disable unregisters commands")
        keys.reset()
        check(keys.registered.isEmpty,"reset releases built-in and custom hotkeys")
    }

    func checkCommands(_ check:(Bool,String) -> Void) {
        let map = CommandMap()
        check(!map.enabled && map.keys.count == 5 && Set(map.keys.values).count == 5,"opt-in defaults")
        check(DeckCommand.tiling.allSatisfy { map.keys[$0] == nil },"leave native tiling shortcuts to macOS by default")
        check(map.keys.values.allSatisfy { $0.valid && Preferences().reservedKeys[$0] == nil },"default bindings are valid")
        check(!KeyChord(kVK_ANSI_G,optionKey).valid && !KeyChord(kVK_Escape).valid,"reject single modifiers and escape")
        let origin = CGPoint(x:-400,y:250)
        var path = GesturePath(origin:origin)
        path.sample(CGPoint(x:-357,y:250))
        check(path.result(map,menu:false) == nil && path.result(map,menu:true) == .panel,"small movements count as a click")
        let offsets = [(44,0),(55,55),(0,55),(-55,55),(-55,0),(-55,-55),(0,-55),(55,-55)]
        for (dir,delta) in zip(PointerDirection.allCases,offsets) {
            path.sample(CGPoint(x:origin.x + CGFloat(delta.0),y:origin.y + CGFloat(delta.1)))
            check(path.direction == dir && path.result(map,menu:false) == map.directions[dir],"direction " + dir.arrow)
            check(PointerDirection.from(drag:CGSize(width:delta.0,height:-delta.1)) == dir,"practice matches screen " + dir.arrow)
        }
        var unmapped = map
        unmapped.directions[.lowerRight] = nil
        check(path.result(unmapped,menu:true) == nil,"unassigned direction is inert")
        path.sample(origin)
        check(path.result(map,menu:true) == nil && path.result(map,menu:false) == nil,"return to origin cancels both triggers")

        let m = DeckModel()
        m.show(preview:true)
        m.openCommands()
        m.recording = .stack
        m.record(KeyChord(kVK_ANSI_X))
        check(m.commands.keys[.stack] == nil && m.recording == .stack,"duplicate blocked")
        m.record(KeyChord(kVK_ANSI_R))
        check(m.commands.keys[.stack] == nil && m.recording == .stack,"reserved key blocked")
        m.record(KeyChord(kVK_ANSI_X,cmdKey | shiftKey))
        check(m.commands.keys[.stack] == nil && m.recording == .stack,"panel swap is reserved")
        m.record(KeyChord(kVK_ANSI_V))
        check(m.commands.keys[.stack] == KeyChord(kVK_ANSI_V) && m.prefs.commands == nil,"demo bindings are isolated")
        m.goBack()
        let rows = m.rows, frames = rows.map(\.bounds), a = m.screens[0], b = m.screens[1]
        m.choose(rows[1])
        for tile in Tile.allCases {
            m.executeDirect(.tile(tile))
            check(m.rows[1].bounds == tile.frame(in:a.work,current:frames[1]),"direct layout " + tile.rawValue)
            m.executeDirect(.undo)
        }
        check(m.rows.map(\.bounds) == frames && m.undoStack.isEmpty,"undo direct layouts")
        for command in [DeckCommand.nextDisplay,.previousDisplay] {
            m.executeDirect(command)
            check(m.rows[1].screen(m.screens) == b,"direct monitor transfer")
            m.executeDirect(.undo)
        }
        m.mouseScreenID = b.id
        m.executeDirect(.here)
        check(m.rows[1].bounds == Tile.center.frame(in:b.work,current:frames[1]),"center under pointer")
        m.undo()
        for (command,layout) in [(DeckCommand.pair,GroupLayout.pair),(.stack,.split)] {
            m.executeDirect(command)
            check([m.rows[1].bounds,m.rows[4].bounds] == layout.tiles.map { $0.frame(in:a.work,current:.zero) },"direct two-window layout")
            m.undo()
        }
        m.executeDirect(.swap)
        check(m.rows[1].bounds == frames[4] && m.rows[4].bounds == frames[1],"swap with previous eligible window")
        m.undo()
        m.demoExcluded.insert(rows[4].id)
        m.executeDirect(.previousWindow)
        check(m.current?.id == rows[5].id && m.undoStack.isEmpty,"previous window respects exclusions")
        let set = Workset(name:"개발",rows:[rows[1],rows[4]],screen:b,layout:.wide,gap:8)
        let action = DeckCommand.workset(set.id)
        m.library = [set]
        m.changeCommands { $0.keys[action] = KeyChord(kVK_ANSI_1); $0.directions[.left] = action }
        m.library[0].name = "이름 변경"
        m.executeDirect(action)
        check(m.rows[1].bounds == Tile.wide.frame(in:b.work,current:frames[1],gap:8) && m.undoStack.last?.count == 2,"renamed workset retains layout, monitor and gap")
        m.undo()
        m.rows.remove(at:4)
        m.executeDirect(action)
        check(m.undoStack.isEmpty && m.rows[1].bounds == frames[1],"no partial application for missing window")
        m.rows = rows
        m.screens = [a]
        m.executeDirect(action)
        check(m.undoStack.isEmpty,"missing destination does not silently redirect a workset")
        let real = DeckModel()
        real.access = true
        real.prefs.commands = m.commands
        let suite = "com.bananapanya.dachsdeck.tests." + UUID().uuidString
        let db = UserDefaults(suiteName:suite)!
        defer { db.removePersistentDomain(forName:suite) }
        real.prefs.write(db)
        check(Preferences.read(db) == real.prefs,"settings with gestures and workset IDs survive relaunch")
        let restored = Hotkeys()
        var options = Preferences.read(db)
        options.commands?.keys = [action:KeyChord(kVK_ANSI_1)]
        let failed = restored.install(access:true,prefs:options,library:[set])
        check(restored.custom.values.contains(action) || failed.contains("⌃⌥1"),"register saved workset at launch")
        _ = restored.install(access:true,prefs:options,library:[])
        check(restored.custom.isEmpty,"no shortcut for a missing workset")
        restored.reset()
        let rejected = KeyChord(kVK_ANSI_W)
        real.syncHotkeys = { [weak real] in
            guard let real else { return }
            real.failedKeys = real.commands.keys[.swap] == rejected ? [rejected.label] : []
        }
        real.openCommands()
        real.recording = .swap
        real.record(rejected)
        check(real.commands == m.commands && real.failedKeys.isEmpty && !real.message.isEmpty,"registration failure restores original binding")
        real.recording = .swap
        real.setPermission(false)
        check(real.recording == nil && real.page == .welcome,"permission loss cancels recording")
        m.openLibrary()
        m.deleteSet()
        m.deleteSet()
        check(m.commands.keys[action] == nil && m.commands.directions[.left] == nil,"deleting a workset removes its bindings")
    }
}
