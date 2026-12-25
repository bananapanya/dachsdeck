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
            // The same pictures on every Mac, whatever its own appearance is.
            NSApp.appearance = NSAppearance(named:CommandLine.arguments.contains("--dark") ? .darkAqua : .aqua)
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
        let kept = Search.score("sf 교토",fields:["Safari", "교토의 책방"])
        Search.forget()
        check(kept == 90 && Search.score("sf 교토",fields:["Safari", "교토의 책방"]) == kept,"a score is the same from kept texts and from new ones")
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
        check(send(kVK_ANSI_S,.command) && model.page == .nameSet,"name group")
        model.draftName = "개발"
        check(send(kVK_Return) && model.library.count == 1,"save group")
        let set = model.library[0]
        let encoded = try! JSONEncoder().encode(set)
        let raw = String(decoding:encoded,as:UTF8.self)
        check(!model.rows.contains { raw.contains($0.title) } && !raw.contains("live"),"no titles or window handles")
        let decoded = try! JSONDecoder().decode(Workset.self,from:encoded)
        check(decoded.live.isEmpty && decoded.valid,"portable data")
        var changed = Demo.items()
        check(decoded.resolve(changed).compactMap { $0 }.count == 3,"reconnect across launches")
        changed[0].title = "different document"
        check(decoded.resolve(changed)[0] == nil,"do not guess a different title")
        changed[0].title = model.rows[0].title
        changed[4].title = changed[0].title
        check(decoded.resolve(changed)[0] == nil,"ambiguous window")
        check(set.resolve(model.rows).map { $0?.id } == model.marked.map(Optional.some),"live matches")
        check(set.target([]) == nil,"removed monitor")
        model.clearGroup()
        check(send(kVK_ANSI_B,.command) && model.page == .library,"open library")
        check(send(kVK_Return) && model.marked.count == 3,"recall")
        check(send(kVK_Return) && model.undoStack.count == 1,"apply group")
        check(send(kVK_ANSI_Z,.command) && model.rows.map { $0.bounds } == bounds,"undo")
        model.clearGroup()
        model.choose(model.rows[0])
        check(send(kVK_ANSI_M,.command) && model.current?.screen(screens)?.id == 2,"move display")
        check(send(kVK_RightArrow,.command) && model.current?.bounds.minX == -960,"snap")
        check(model.screens.count == 2 && !Display.connected.isEmpty,"display discovery")
        check(LoginState(.requiresApproval).requested && !LoginState(.notRegistered).requested,"login approval")
        check(LoginState(.enabled) == .on && LoginState(.notFound) == .unavailable,"login state")
        check(send(kVK_ANSI_Comma,.command) && model.page == .settings,"settings")
        check(send(kVK_Escape) && model.page == .deck,"return from settings")
        model.bringHere(model.rows[0])
        check(model.current?.screen(screens)?.id == 1,"bring to pointer")
        model.openLibrary()
        model.beginSave(rename:true)
        model.draftName = "개발용"
        model.save()
        check(model.chosenSet?.name == "개발용","rename")
        model.deleteSet()
        check(model.deleting && model.library.count == 1,"delete confirmation")
        model.deleteSet()
        check(model.library.isEmpty && model.savedSets.isEmpty,"delete and isolate demo")
        let dbName = "com.bananapanya.dachsdeck.tests." + UUID().uuidString
        let db = UserDefaults(suiteName:dbName)!
        var options = Preferences.read(db)
        check(options.quiet && !options.singleClick && options.rescue,"startup defaults")
        options.order = .screen
        options.search = .k
        options.cycle = .off
        options.gap = 12
        options.write(db)
        check(Preferences.read(db) == options,"settings round trip")
        Shelf.store([set],db)
        check(Shelf.load(db).first?.resolve(Demo.items()).compactMap { $0 }.count == 3,"persistent workset")
        Shelf.store([],db)
        check(Shelf.load(db).isEmpty,"persistent deletion")
        db.removePersistentDomain(forName:dbName)
        let navigation = DeckModel()
        navigation.show(preview:true)
        navigation.openSettings()
        check(navigation.settingsSection == .general, "settings starts in General")
        navigation.openCommands()
        navigation.recording = .swap
        for section in SettingsSection.sections.reversed() {
            navigation.selectSettings(section)
            check(navigation.settingsSection == section && navigation.recording == nil, "switch settings sections without stale recording")
        }
        navigation.goBack()
        check(navigation.page == .deck, "settings returns to original panel in one step")
        let status = statusMenu()
        check(status.item(withTitle:"파일")?.submenu?.items.count == 2 &&
              status.item(withTitle:"설정…")?.keyEquivalent == "," &&
              status.items.last?.keyEquivalent == "q","status menu files and native shortcuts")
        let about = status.indexOfItem(withTitle:"DachsDeck에 관하여")
        check(about >= 0 && status.item(at:about+1)?.title == "업데이트 확인…" &&
              status.item(withTitle:"도움말")?.submenu?.items.map(\.title) ==
              ["DachsDeck 사용법","웹사이트","GitHub","","문제 신고 및 기능 제안","후원하기","","예시 창으로 연습"],"about, update check and help links")
        let updates = DeckUpdater()
        let idle = updates.badge == nil
        updates.available = "99.0.0"
        let found = updates.badge == "새 버전 99.0.0" && updates.pendingVersion == "99.0.0"
        updates.checking = true
        check(idle && found && updates.badge == "다운로드 중","new version badge follows known version only")
        updates.install()
        check(!updates.installing && !updates.waitingForIdle,"nothing installs before an update is verified")
        let quiet = DeckModel()
        let free = quiet.restartsQuietly
        quiet.paused = true
        let paused = quiet.restartsQuietly
        quiet.paused = false
        quiet.excludedWindows = [UUID()]
        let excluded = quiet.restartsQuietly
        quiet.excludedWindows = []
        quiet.session.aliases[UUID()] = "별명"
        let named = quiet.restartsQuietly
        quiet.session.aliases = [:]
        quiet.busy = true
        check(free && !paused && !excluded && !named && !quiet.restartsQuietly,"an automatic restart waits for what lasts until quitting")
        checkSwitching(check)
        checkRules(check)
        checkCommands(check)
        checkTools(check)
        checkStage(check)
        checkEveryday(check)
        checkPermission(check)
        checkTabs(check)
        checkTidy(check)
        checkTyping(check)
        checkFlow(check)
        InputChecks.scroll(check)
        InputChecks.settings(check)
        RemapChecks.run(check)
        BasicKeyChecks.run(check)
        MenuShortcuts.check(check)
        MacShortcuts.check(check)
        ShortcutSearch.check(check)
        ShortcutChecks.run(check)
        if CommandLine.arguments.contains("--verify-input-registration") { InputChecks.registration(check) }
        let keys = Hotkeys()
        let failed = keys.install(access: true, prefs: Preferences())
        keys.reset()
        print("Global hotkeys: " + (failed.isEmpty ? "OK" : "unavailable " + failed.joined(separator:", ")))
        print("PASS: \(checks) checks, \(Display.connected.count) connected display(s), AX = \(WindowBridge.permitted)")
        exit(0)
    }
    private func savePreview(_ view:NSView,to path:URL) {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { exit(3) }
        view.cacheDisplay(in:view.bounds,to:rep)
        guard let data = rep.representation(using:.png,properties:[:]) else { exit(4) }
        do { try data.write(to:path) } catch { print(error); exit(5) }
        print(path.path, rep.pixelsWide, rep.pixelsHigh)
    }
    private func render(_ folder: URL, index: Int) {
        let names = ["Welcome","DachsDeck","Group","Guide","SwitchSettings","Worksets","Rescue","QuickSwitch","Swap","Rules","Pair","Shortcuts","Gestures","Scroll","MacKeys","Advanced","Inspector","Ratio","Timeline","Light","Fill","Profile","Overview","Aero","Strip","Single","Icons","List","Grouped","Settings","Permission","Tabs","AllTabs","Spread","AppSwitch","Remap"]
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
            guard let view = self.panel.contentView else { exit(2) }
            self.savePreview(view,to:folder.appendingPathComponent(names[index]+".png"))
            switch index {
            case 0: self.model.show(preview:true)
            case 1:
                self.model.mark(self.model.rows[1])
                self.model.mark(self.model.rows[0])
                self.model.mark(self.model.rows[5])
            case 2: self.model.page = .guide
            case 3: self.model.selectSettings(.switcher)
            case 4:
                let m = self.model
                m.sampleSets = [
                    Workset(name:"개발과 디버깅",rows:m.group,screen:m.screens[0],layout:.focus,gap:8),
                    Workset(name:"문서 비교",rows:[m.rows[4],m.rows[2]],screen:m.screens[1],layout:.pair,gap:4),
                    Workset(name:"여행 준비",rows:[m.rows[0],m.rows[2]],screen:m.screens[0],layout:.wide,gap:8)
                ]
                m.openLibrary()
            case 5:
                self.model.page = .deck
                self.model.clearGroup()
                self.model.filter(.recovery)
            case 6:
                let m = self.model
                m.show(preview:true)
                m.demoOptions.style = .classic
                m.choose(m.rows[1])
                m.cycleKey(1)
                m.step(2)
                m.quick?.arrow(kVK_RightArrow,paired:true)
            case 7: self.model.quick?.toggleSwap()
            case 8:
                let m = self.model
                m.openRules(for:m.rows[1])
                m.updateRules {
                    $0.reconnect = true
                    $0.save(AppRule(id:"demo.Visual Studio Code",name:"Visual Studio Code",tile:.wide,
                                    displayKey:m.screens[1].key,displayName:m.screens[1].name))
                    $0.save(AppRule(id:"demo.Finder",name:"Finder",excluded:true))
                }
            case 9:
                let m = self.model
                m.goBack()
                m.mark(m.rows[1])
                m.mark(m.rows[4])
            case 10:
                self.model.openSettings()
                self.model.openCommands()
            case 11: self.model.inputTab = .gestures
            case 12:
                self.model.inputTab = .scroll
                self.model.changeInputs { $0.scroll.enabled = true }
            case 13: self.model.inputTab = .mac
            case 14:
                self.model.show(preview:true)
                self.model.page = .advanced
            case 15:
                self.model.inspect(self.model.rows[1])
                self.model.aliasText = "닥스덱 개발"
                self.model.bookmark(self.model.rows[1],number:1)
            case 16:
                let m = self.model
                m.saveAlias()
                m.message = ""
                m.mark(m.rows[1])
                m.mark(m.rows[5])
                m.ratio = 70
            case 17:
                let m = self.model
                m.placeGroup()
                m.clearGroup()
                m.choose(m.rows[4])
                m.arrange(.right)
                m.page = .timeline
            case 18:
                self.model.page = .deck
                self.model.message = ""
                self.model.demoOptions.theme = .light
                self.panel.appearance = NSAppearance(named:.aqua)
            case 19:
                self.model.demoOptions.suggest = true
                self.model.arrange(.left)
                self.model.message = ""
            case 20:
                let m = self.model
                m.filling = nil
                m.mark(m.rows[1])
                m.mark(m.rows[4])
                m.beginSave(profile:true)
            case 21...27:
                let m = self.model
                if index == 21 {
                    self.panel.appearance = NSAppearance(named:.darkAqua)
                    m.show(preview:true)
                    m.demoOptions = DeckOptions()
                    m.beginSwitch(1,origin:m.rows[0])
                }
                let style:SwitchStyle = [.overview,.aero,.strip,.single,.icons,.list,.overview][index-21]
                m.selectStyle(style)
                if index == 22 || index == 27 { m.selected = m.rows[0].id }
                if index == 27 { m.setGrouping(.apps) }
                self.panel.setContentSize(style.size(in:CGSize(width:1100,height:690),count:m.filtered.count))
            case 28:
                self.panel.appearance = nil
                self.model.openSettings()
                self.model.settingsTab = .general
                self.panel.setContentSize(NSSize(width:RootView.width,height:RootView.height))
            case 29:
                self.model.permission = ControlPermission(27,3)
                self.model.page = .welcome
            case 30:
                self.model.show(preview:true)
                self.model.search("교토")
                self.model.step(1)
            case 31:
                self.model.search("")
                self.model.filter(.tabs)
                self.model.step(4)
            case 32:
                let m = self.model
                m.show(preview:true)
                m.rows[0].minimized = false
                m.rows[3].bounds.origin.x = 640
                m.choose(m.rows[1])
                m.spreadPreview = true
            case 33:
                let m = self.model
                self.panel.appearance = NSAppearance(named:.darkAqua)
                m.show(preview:true)
                m.demoOptions = DeckOptions()
                m.choose(m.rows[0])
                m.cycleKey(1,sameApp:true)
                self.panel.setContentSize(SwitchStyle.overview.size(in:CGSize(width:1100,height:690),count:m.filtered.count))
            case 34:
                let m = self.model
                self.panel.appearance = nil
                m.show(preview:true)
                m.selectSettings(.input(.remap))
                m.changeInputs {
                    $0.remap = RemapSettings(enabled:true,hangul:.command,pairs:[KeyPair(from:.capsLock,to:.escape)])
                }
                self.panel.setContentSize(NSSize(width:RootView.width,height:RootView.height))
            default: self.renderShortcutGuide(folder); return
            }
            self.render(folder,index:index+1)
        }
    }

    // Never read the user's menus or execute a command when rendering documentation.
    private func renderShortcutGuide(_ folder:URL) {
        func menu(_ path:[String],_ items:[(String,String)]) -> ShortcutGroup {
            let target = AXUIElementCreateApplication(getpid())
            return ShortcutGroup(path:path,items:items.map {
                ShortcutItem(title:$0.0,keys:$0.1,action:.menu(target),enabled:!["⌘Z","⇧⌘Z","⌘V"].contains($0.1))
            })
        }
        let groups = [
            menu(["Finder"],[("설정…","⌘,"),("Finder 가리기","⌘H"),("기타 가리기","⌥⌘H")]),
            menu(["파일"],[("새로운 Finder 윈도우","⌘N"),("새로운 폴더","⇧⌘N"),("새로운 탭","⌘T"),
                          ("열기","⌘O"),("윈도우 닫기","⌘W"),("정보 가져오기","⌘I"),("복제","⌘D"),
                          ("훑어보기","⌘Y"),("휴지통으로 이동","⌘⌫"),("찾기","⌘F")]),
            menu(["편집"],[("실행 취소","⌘Z"),("실행 복귀","⇧⌘Z"),("복사하기","⌘C"),
                          ("붙여넣기","⌘V"),("모두 선택","⌘A"),("이모티콘 및 기호","⌃⌘Space")]),
            menu(["보기"],[("아이콘","⌘1"),("목록","⌘2"),("계층","⌘3"),("갤러리","⌘4"),
                          ("사이드바 가리기","⌃⌘S"),("미리보기 보기","⇧⌘P"),("경로 막대 보기","⌥⌘P"),
                          ("상태 막대 보기","⌘/"),("보기 옵션","⌘J"),("전체 화면 시작","⌃⌘F")]),
            menu(["이동"],[("뒤로","⌘["),("앞으로","⌘]"),("상위 폴더","⌘↑"),("최근 항목","⇧⌘F"),
                          ("문서","⇧⌘O"),("데스크탑","⇧⌘D"),("다운로드","⌥⌘L"),("홈","⇧⌘H"),
                          ("AirDrop","⇧⌘R"),("응용 프로그램","⇧⌘A"),("폴더로 이동…","⇧⌘G")]),
            menu(["윈도우"],[("최소화","⌘M"),("모두 최소화","⌥⌘M"),("이전 탭 보기","⌃⇧Tab"),("다음 탭 보기","⌃Tab")]),
            menu(["윈도우","이동 및 크기 조절"],[("왼쪽","fn⌃←"),("오른쪽","fn⌃→"),("위쪽","fn⌃↑"),("아래쪽","fn⌃↓")])
        ]
        let icon = NSWorkspace.shared.icon(forFile:"/System/Library/CoreServices/Finder.app")
        let sheet = ShortcutSheet(name:"Finder",icon:icon,groups:groups)
        let panel = ShortcutPanel(area:CGRect(x:-30000,y:-30000,width:1360,height:940),sheet:sheet,theme:.dark)
        panel.orderBack(nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
            guard let view = panel.contentView else { exit(2) }
            self.savePreview(view,to:folder.appendingPathComponent("ShortcutGuide.png"))
            exit(0)
        }
    }
}
