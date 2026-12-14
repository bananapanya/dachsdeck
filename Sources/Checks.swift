import AppKit
import Carbon.HIToolbox

// Deterministic self-checks use fictitious windows. No event is posted to another app.
extension DachsDeck {
    func runChecks() {
        if let index = CommandLine.arguments.firstIndex(of:"--render-demo"), CommandLine.arguments.count > index+1 {
            let out = URL(fileURLWithPath:CommandLine.arguments[index+1],isDirectory:true)
            do { try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true) }
            catch { print(error); exit(2) }
            model.show()
            panel.setFrameOrigin(NSPoint(x:-30000,y:-30000))
            panel.orderBack(nil)
            render(out,index:0)
            return
        }
        var checks = 0
        func check(_ value: Bool, _ label: String) {
            guard value else { print("FAIL: " + label); exit(1) }
            checks += 1
        }
        let model = self.model
        let screens = Demo.screens
        let area = CGRect(x:-1919, y:-257, width:1919,height:1077)
        check(Display.flip(CGRect(x:-800,y:300,width:800,height:900), top:1000).minY == -200,"screen flip")
        check(Display.best(for:area,in:screens)?.id == 2,"left screen")
        check(Display.best(for:CGRect(x:-50,y:150,width:350,height:300),in:screens)?.id == 1,"largest intersection")
        for gap: CGFloat in [0,8] {
            for tile in Tile.allCases {
                let f = tile.frame(in:area,current:area,gap:gap)
                check(area.contains(f) && f.width > 0 && f.height > 0, tile.rawValue)
            }
            for layout in GroupLayout.allCases {
                let rects = layout.tiles.map { $0.frame(in:area,current:area,gap:gap) }
                for i in rects.indices {
                    for j in rects.indices where j > i {
                        check(!rects[i].intersects(rects[j]),"disjoint \(layout)")
                    }
                }
                if gap == 0 { check(rects.map { $0.width*$0.height }.reduce(0,+) == area.width*area.height,"coverage") }
            }
        }
        check(Search.score("ㄱㅎㅇ",fields:["신제품 기획안"]) != nil,"Hangul initials")
        check(Search.score("sf 교토",fields:["Safari", "교토의 책방"]) != nil,"multi-term")
        check(Search.score("다른 앱",fields:["Safari"]) == nil,"no match")
        check(Cycle.index(current:0,delta:-1,count:3) == 2,"back cycle")
        check(Cycle.index(current:2,delta:1,count:3) == 0,"forward cycle")
        check(Cycle.index(current:0,delta:1,count:0) == nil,"empty list")
        model.show(preview:true)
        func send(_ key: Int, _ flags: NSEvent.ModifierFlags = [], composing: Bool = false) -> Bool {
            let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,
                                     context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:UInt16(key))!
            return model.processKey(e,composing:composing)
        }
        check(model.candidates(.recovery).count == 3,"lost, minimized, hidden")
        check(model.candidates(.same).count == 2,"same app")
        model.gap = 0
        model.hold = true
        check(send(kVK_Space) && !model.hold,"hold to search")
        model.hold = true
        check(send(kVK_Tab) && model.selected == model.rows[1].id,"cycle via tab")
        check(send(kVK_Tab,.shift) && model.selected == model.rows[0].id,"reverse cycle via tab")
        model.hold = false
        check(send(kVK_ANSI_1,.command) && model.filtered.count == 3,"recovery scope")
        check(send(kVK_ANSI_0,.command) && model.filtered.count == 6,"all scope")
        check(send(kVK_ANSI_2,.command) && model.filtered.count == 2,"same scope")
        model.filter(.all)
        check(!send(kVK_Return,composing:true) && model.current?.minimized == true,"IME commit")
        check(send(kVK_Return) && model.current?.minimized == false,"restore")
        model.search("ㄱㅎㅇ")
        check(model.filtered.count == 1 && model.current?.hidden == true,"filtering")
        check(send(kVK_Return) && model.current?.hidden == false,"unhide")
        model.search("Finder")
        check(model.current?.lost(screens) == true,"off-screen")
        check(send(kVK_Return) && model.current?.screen(screens)?.id == 1,"rescue")
        model.show(preview:true)
        let bounds = model.rows.map { $0.bounds }
        for _ in 0..<3 {
            check(send(kVK_Return,.shift),"mark")
            check(send(kVK_DownArrow),"advance")
        }
        check(model.group.count == 3 && model.groupLayout == .focus,"group")
        check(send(kVK_ANSI_S,.command) && model.saved?.ids.count == 3,"save group")
        model.clearGroup()
        check(send(kVK_ANSI_B,.command) && model.marked.count == 3,"recall")
        check(send(kVK_Return) && model.undoStack.count == 1,"apply group")
        check(send(kVK_ANSI_Z,.command) && model.rows.map { $0.bounds } == bounds,"undo")
        model.clearGroup()
        model.choose(model.rows[0])
        check(send(kVK_ANSI_M,.command) && model.current?.screen(screens)?.id == 2,"move display")
        check(send(kVK_RightArrow,.command) && model.current?.bounds.minX == -960,"snap")
        check(model.screens.count == 2 && !Display.connected.isEmpty,"display discovery")
        let keys = Hotkeys()
        let failed = keys.install(access: true, useTab: true)
        keys.reset()
        print("Global hotkeys: " + (failed.isEmpty ? "OK" : "unavailable " + failed.joined(separator:", ")))
        print("PASS: \(checks) checks, \(Display.connected.count) connected display(s), AX = \(WindowBridge.permitted)")
        exit(0)
    }
    private func render(_ folder: URL, index: Int) {
        let names = ["Welcome","DachsDeck","Group","Guide"]
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
            guard let view = self.panel.contentView else { exit(2) }
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { exit(3) }
            view.cacheDisplay(in:view.bounds,to:rep)
            guard let data = rep.representation(using:.png,properties:[:]) else { exit(4) }
            let path = folder.appendingPathComponent(names[index]+".png")
            do { try data.write(to:path) } catch { print(error); exit(5) }
            print(path.path, rep.pixelsWide, rep.pixelsHigh)
            switch index {
            case 0: self.model.show(preview:true)
            case 1:
                self.model.mark(self.model.rows[1])
                self.model.mark(self.model.rows[0])
                self.model.mark(self.model.rows[5])
            case 2: self.model.page = .guide
            default: exit(0)
            }
            self.render(folder,index:index+1)
        }
    }
}
