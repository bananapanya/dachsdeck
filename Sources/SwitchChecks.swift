import AppKit
import Carbon.HIToolbox

extension DachsDeck {
    func checkSwitching(_ check: (Bool,String) -> Void) {
        checkPanelKeys(check)
        let m = DeckModel()
        m.show(preview:true)
        let rows = m.rows, bounds = rows.map(\.bounds)
        let a = m.screens[0], b = m.screens[1]
        func press(_ key: Int, _ more: NSEvent.ModifierFlags = [], repeatKey: Bool = false) {
            let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:more.union(.option),
                                     timestamp:0,windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",
                                     isARepeat:repeatKey,keyCode:UInt16(key))!
            check(m.processKey(e,composing:false),"switch key \(key)")
        }
        m.choose(rows[1])
        press(kVK_Tab)
        check(m.hold && m.current?.id == rows[2].id && m.originWindow?.id == rows[1].id,"start from current window")
        press(kVK_RightArrow,.shift)
        press(kVK_Tab)
        press(kVK_Tab)
        check(m.switchMoves.map(\.window.id) == [rows[4].id,rows[1].id],"Tab changes only the selected partner")
        check(m.switchMoves.map(\.target) == [Tile.right,Tile.left].map { $0.frame(in:a.work,current:.zero) },"pair uses original display")
        press(kVK_RightArrow,.shift,repeatKey:true)
        check(m.quick?.tile == .right,"ignore key repeat for fractions")
        press(kVK_RightArrow,.shift)
        press(kVK_ANSI_M)
        check(m.switchMoves.map(\.target) == [Tile.wideRight,Tile.one].map { $0.frame(in:b.work,current:.zero) },"chain display with asymmetric pair")
        check(m.rows.map(\.bounds) == bounds && m.undoStack.isEmpty,"preview before release")
        let planned = m.switchMoves
        m.release()
        m.release()
        check(planned.allSatisfy { p in m.rows.first { $0.id == p.window.id }?.bounds == p.target },"preview equals placement")
        check(m.undoStack.count == 1 && m.undoStack[0].count == 2,"pair commits once")
        m.undo()
        check(m.rows.map(\.bounds) == bounds,"restore both screens")
        m.choose(rows[1])
        press(kVK_Tab,.shift)
        press(kVK_LeftArrow)
        press(kVK_LeftArrow)
        press(kVK_LeftArrow)
        check(m.current?.id == rows[0].id && m.quick?.tile == .one,"reverse to first third")
        press(kVK_Delete)
        check(m.hold && m.switchMoves.isEmpty,"clear placement only")
        press(kVK_DownArrow)
        check(m.switchMoves.first?.target.midX == a.work.midX,"center action")
        press(kVK_UpArrow)
        check(m.switchMoves.first?.target == a.work,"fill action")
        press(kVK_Escape)
        m.release()
        check(!m.hold && m.rows.map(\.bounds) == bounds && m.rows[0].minimized,"cancel without unminimizing")
        m.choose(rows[0])
        press(kVK_Tab)
        press(kVK_ANSI_S)
        check(m.order == .app && m.prefs.order == nil && m.selected == rows[1].id,"sort retains selection and isolates demo")
        press(kVK_ANSI_F)
        check(m.filtered.count == 3,"visible scope")
        press(kVK_ANSI_F)
        check(m.filtered.count == 2 && m.filtered.allSatisfy { $0.pid == rows[0].pid },"filter by original app")
        press(kVK_ANSI_F)
        check(m.filtered.count == 3 && m.filtered.allSatisfy { $0.screen(m.screens)?.id == a.id },"filter by pointer display")
        press(kVK_ANSI_S)
        press(kVK_ANSI_S)
        check(m.order == .screen,"screen order")
        press(kVK_Space)
        m.release()
        check(!m.hold && m.filtered.count == 6 && m.undoStack.isEmpty,"Space drops temporary scope")
        m.sortWindows(.title)
        m.rows[0].title = "A 10"
        m.rows[4].title = "A 2"
        let titles = m.filtered.filter { $0.pid == rows[0].pid }.map(\.title)
        check(titles == ["A 2","A 10"],"natural number order")
        m.search("A 10")
        check(m.current?.id == rows[0].id,"search while sorted")
        m.search("")
        m.sortWindows(.recent)
        m.rows = rows
        m.beginSwitch(1,origin:rows[1])
        press(kVK_UpArrow,.shift)
        check(m.switchMoves.map(\.target) == [Tile.top,Tile.bottom].map { $0.frame(in:a.work,current:.zero) },"vertical pair")
        m.acceptScan(rows.reversed())
        check(m.rows.map(\.id) == rows.map(\.id),"refresh preserves cycling order")
        m.acceptScan(rows.filter { $0.id != rows[2].id })
        m.release()
        check(!m.hold && m.undoStack.isEmpty,"vanished selection cannot redirect a layout")
        m.rows = rows
        m.beginSwitch(1,origin:rows[1])
        press(kVK_UpArrow,.shift)
        m.acceptScan(rows.filter { $0.id != rows[1].id })
        m.release()
        check(m.undoStack.isEmpty,"missing partner cannot cause a partial layout")
        m.rows = rows
        m.beginSwitch(1,origin:rows[1])
        press(kVK_ANSI_M)
        m.screens = [b]
        m.release()
        check(m.undoStack.isEmpty,"unplugged monitor cancels transfer")
        m.screens = [a,b]
        m.rows = []
        m.loading = true
        m.beginSwitch(1,origin:nil)
        press(kVK_RightArrow)
        m.release()
        check(m.quick?.waiting == true && m.undoStack.isEmpty,"wait for first scan")
        m.acceptScan(rows)
        check(!m.hold && m.rows[0].bounds == Tile.right.frame(in:a.work,current:.zero),"first scan commits exact preview")
        m.undo()
        m.rows = []
        m.loading = true
        m.beginSwitch(1,origin:nil)
        press(kVK_UpArrow)
        m.release()
        press(kVK_Escape)
        m.acceptScan(rows)
        check(m.undoStack.isEmpty,"cancel deferred switch")
        m.choose(rows[1])
        m.cycleKey(1)
        press(kVK_LeftArrow,.shift)
        m.rows[1].full = true
        m.release()
        check(m.undoStack.isEmpty,"full-screen partner blocks pair")
        m.rows = rows
        m.beginSwitch(1,origin:rows[1])
        press(kVK_ANSI_M)
        m.release()
        check(m.rows[2].screen(m.screens)?.id == a.id,"move only without tiling")
        m.undo()
        m.rows = []
        m.loading = true
        m.beginSwitch(1,origin:nil)
        press(kVK_RightArrow)
        m.release()
        m.cycleKey(1)
        m.acceptScan(rows)
        check(m.hold && m.quick?.waiting == false && m.undoStack.isEmpty,"new key hold cancels earlier deferred action")
        m.release()
        check(m.undoStack.isEmpty,"new switch does not inherit previous tile")
    }

    // Exercise AppKit's local event monitor without posting any system-wide key events.
    private func checkPanelKeys(_ check: (Bool,String) -> Void) {
        model.show(preview:true)
        model.choose(model.rows[1])
        let original = model.rows.map(\.bounds)
        panel.alphaValue = 0
        panel.orderBack(nil)
        check(!panel.canBecomeKey && !panel.isKeyWindow && panel.ignoresMouseEvents,"test panel never takes input focus")
        installPanelMonitor()
        func send(_ code: Int, _ flags: NSEvent.ModifierFlags, type: NSEvent.EventType = .keyDown) {
            let event = NSEvent.keyEvent(with:type,location:.zero,modifierFlags:flags,timestamp:0,
                                         windowNumber:panel.windowNumber,context:nil,characters:"",
                                         charactersIgnoringModifiers:"",isARepeat:false,keyCode:UInt16(code))!
            NSApp.sendEvent(event)
        }
        send(kVK_Tab,.option)
        check(model.hold && model.selected == model.rows[2].id,"panel receives Option-Tab")
        send(kVK_RightArrow,[.option,.shift])
        send(kVK_Shift,.option,type:.flagsChanged)
        check(model.switchMoves.count == 2 && model.rows.map(\.bounds) == original,"releasing Shift leaves preview armed")
        send(kVK_Option,[],type:.flagsChanged)
        check(!model.hold && model.undoStack.last?.count == 2,"panel commits on Option key-up")
        send(kVK_ANSI_Z,.command)
        check(model.rows.map(\.bounds) == original,"panel undo restores pair")
        let global: NSEvent.ModifierFlags = [.control,.option]
        model.changeCommands { $0.keys[.tile(.left)] = KeyChord(kVK_LeftArrow) }
        model.choose(model.rows[1])
        send(kVK_LeftArrow,global)
        check(model.rows[1].bounds == Tile.left.frame(in:model.screens[0].work,current:original[1]),"demo global shortcut")
        send(kVK_ANSI_Z,global)
        check(model.rows.map(\.bounds) == original,"demo global undo")
        model.openCommands()
        model.recording = .tile(.top)
        send(kVK_ANSI_T,global)
        check(model.commands.keys[.tile(.top)] == KeyChord(kVK_ANSI_T) && model.recording == nil,"record a shortcut through AppKit")
        model.recording = .swap
        send(kVK_Escape,[])
        check(model.recording == nil && model.page == .commands,"escape cancels only recording")
        send(kVK_Escape,[])
        send(kVK_ANSI_T,global)
        check(model.rows[1].bounds == Tile.top.frame(in:model.screens[0].work,current:original[1]),"custom shortcut dispatch")
        send(kVK_ANSI_Z,global)
        send(kVK_Tab,global)
        send(kVK_RightArrow,global)
        check(model.quick?.tile == .right && model.rows.map(\.bounds) == original,"switch preview takes priority over a direct shortcut")
        send(kVK_Escape,[])
        checkRegisteredKeys(check)
        panel.orderOut(nil)
    }
}
