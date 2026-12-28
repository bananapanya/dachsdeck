import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

final class DeckPanel: NSPanel {
    private let interactive: Bool
    override var canBecomeKey: Bool { interactive }
    override var canBecomeMain: Bool { false }

    init(model: DeckModel) {
        interactive = !model.testing
        super.init(contentRect:NSRect(x:0,y:0,width:RootView.width,height:RootView.height),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        ignoresMouseEvents = !interactive
        title = "DachsDeck"
        isFloatingPanel = true
        isOpaque = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isMovableByWindowBackground = false
        becomesKeyOnlyIfNeeded = false
        hidesOnDeactivate = false
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        animationBehavior = .none
        let view = NSHostingView(rootView: RootView(model:model))
        view.sizingOptions = []
        contentView = view
        setContentSize(NSSize(width:RootView.width,height:RootView.height))
        appearance = model.options.theme.appearance
    }
    func fit(_ model:DeckModel) {
        guard interactive, let area = Display.mouseScreen()?.visibleFrame else { return }
        let style = model.useStage ? model.style : .classic
        let size = style.size(in:area.size,count:model.useStage ? model.filtered.count : 0)
        hasShadow = !style.fillsScreen
        if frame.size != size { setContentSize(size) }
        moveToPointerScreen()
    }
    func moveToPointerScreen() {
        guard let area = Display.mouseScreen()?.visibleFrame else { center(); return }
        setFrameOrigin(NSPoint(x:round(area.midX-frame.width/2),y:round(area.midY-frame.height/2 + max(0,area.height-frame.height)*0.07)))
    }
    func focusSearch() {
        func find(_ parent: NSView) -> FindField? {
            if let field = parent as? FindField { return field }
            for v in parent.subviews { if let found = find(v) { return found } }
            return nil
        }
        if let contentView, let field = find(contentView), field.currentEditor() == nil {
            makeFirstResponder(field)
        }
    }
}

@main
final class DachsDeck: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = DeckModel()
    lazy var panel = DeckPanel(model:model)
    private lazy var shortcutGuide = ShortcutGuide(model:model)
    lazy var keys = Hotkeys()
    lazy var gesture = PointerGesture(showHUD:!testMode)
    private let scrollFilter = ScrollFilter()
    private let remapper = KeyRemapper()
    private let commandTab = CommandTab()
    private let outline = WindowOutline()
    private let linkedResize = LinkedResize()
    private let drag = WindowDrag()
    private var appWatch: NSKeyValueObservation?
    private var gestureKey: Int?
    private var item: NSStatusItem!
    private var updateDot: NSView?
    private var updateWatch: AnyCancellable?
    private var eventMonitor: Any?
    private var clickMonitor: Any?
    private var timer: Timer?
    private var permissionsTimer: Timer?
    private var pendingScan: DispatchWorkItem?
    private var lastToast: NSPanel?
    private var waitingForPermission = false
    private var testMode: Bool { CommandLine.arguments.contains("--render-demo") || CommandLine.arguments.contains("--check") }
    static func main() {
        let app = NSApplication.shared
        let delegate = DachsDeck()
        app.setActivationPolicy(.accessory)
        app.mainMenu = editingMenu()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    /// Never shown, because a menu bar app has no menu bar of its own. Every text field, including those in
    /// file dialogs, still gets the usual editing keys from here, whatever the input source.
    static func editingMenu() -> NSMenu {
        let edit = NSMenu(title:"편집"), menu = NSMenu()
        for (title,action,key) in [("실행 취소",Selector(("undo:")),"z"),("실행 복귀",Selector(("redo:")),"Z"),
                                   ("오려두기",#selector(NSText.cut(_:)),"x"),("복사하기",#selector(NSText.copy(_:)),"c"),
                                   ("붙여넣기",#selector(NSText.paste(_:)),"v"),("전체 선택",#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:title,action:action,keyEquivalent:key)
        }
        menu.addItem(withTitle:edit.title,action:nil,keyEquivalent:"").submenu = edit
        return menu
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if testMode { runChecks(); return }
        panel.delegate = self
        model.syncPanel = { [weak self] in
            guard let self, self.panel.isVisible else { return }
            if self.model.hold { self.panel.fit(self.model) }
            else {
                // A normal key release hides the panel. Avoid flashing the search panel first.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.panel.isVisible, !self.model.hold else { return }
                    self.panel.fit(self.model)
                }
            }
        }
        model.presentPanel = { [weak self] in self?.show() }
        model.appearanceChanged = { [weak self] in
            guard let self else { return }
            self.panel.appearance = self.model.options.theme.appearance
            self.model.updater.schedule(self.model.prefs.options?.autoUpdate == true)
        }
        if let error = UserDefaults.standard.string(forKey:"lastUpdateError") {
            // Shown apart from the status, which the first automatic check replaces.
            model.updater.lastFailure = "지난 업데이트 실패 · " + error
            UserDefaults.standard.removeObject(forKey:"lastUpdateError")
        }
        model.updater.probe()
        model.appearanceChanged()
        outline.observe(model)
        linkedResize.start(model)
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName:"rectangle.stack",accessibilityDescription:"DachsDeck")
            button.target = self
            button.action = #selector(menuPress(_:))
            button.sendAction(on:[.leftMouseUp,.rightMouseUp])
            button.toolTip = "DachsDeck · \(model.prefs.searchHint) · 우클릭으로 메뉴 열기"
        }
        updateWatch = model.updater.$available.combineLatest(model.updater.$staged).receive(on:RunLoop.main)
            .sink { [weak self] available,staged in self?.markUpdate(available != nil || staged) }
        model.panelVisible = { [weak self] in self?.panel.isVisible == true }
        model.close = { [weak self] in self?.hide() }
        model.focus = { [weak self] in DispatchQueue.main.async { self?.panel.focusSearch() } }
        model.request = { [weak self] in
            guard let self else { return }
            self.waitingForPermission = true
            self.hide()
            WindowBridge.openPermissionPane()
            if let text = self.model.permission.reminder(limited:self.model.access) { self.toast(text,seconds:30) }
        }
        model.toast = { [weak self] text in self?.toast(text) }
        model.syncHotkeys = { [weak self] in self?.install() }
        model.reconnect = { [weak self] in
            self?.scrollFilter.stop()
            self?.shortcutGuide.stop()
            self?.install()
        }
        model.syncScroll = { [weak self] in self?.configureScrolling() }
        model.syncRemap = { [weak self] in self?.configureRemap() }
        scrollFilter.observed = { [weak self] device in
            guard let self, self.model.page == .commands, self.model.inputTab == .scroll,
                  !self.model.demo, self.model.lastScroll != device, self.panel.isVisible else { return }
            self.model.lastScroll = device
        }
        scrollFilter.failed = { [weak self] in self?.model.scrollActive = false }
        connectHotkeys()
        connectDrag()
        model.access = WindowBridge.permitted
        install()
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didActivateApplicationNotification,NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self,selector:#selector(workspaceEvent(_:)),name:event,object:nil)
        }
        center.addObserver(self, selector:#selector(workspaceEvent(_:)),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        for name in [NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.screensDidSleepNotification,NSWorkspace.willSleepNotification] {
            center.addObserver(self,selector:#selector(dismissGuide(_:)),name:name,object:nil)
        }
        NotificationCenter.default.addObserver(self,selector:#selector(workspaceEvent(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        installPanelMonitor()
        permissionsTimer = Timer.scheduledTimer(withTimeInterval:2.0,repeats:true) { [weak self] _ in
            guard let self else { return }
            if self.waitingForPermission || self.panel.isVisible || self.model.prefs.map.enabled ||
                self.model.prefs.scroll?.enabled == true || self.model.prefs.cycle == .command ||
                self.model.prefs.guideEnabled { self.recheck() }
            if self.model.access && !self.panel.isVisible && !self.model.demo &&
                self.model.automation.needsScan(rules:self.model.rules,idle:Self.idleTime()) {
                if WindowBridge.permitted { self.model.refresh(background:true) }
                else { self.model.setPermission(false) }
            }
            if self.model.updater.waitingForIdle && !self.panel.isVisible && self.model.restartsQuietly &&
                Self.idleTime() >= 300 { self.model.updater.install() }
        }
        // Nothing here is urgent. Let the system combine this wake-up with others.
        permissionsTimer?.tolerance = 0.5
        let db = UserDefaults.standard
        // After an update the app comes back the way it was: in the menu bar, with no window in the way.
        let updated = CommandLine.arguments.contains(UpdatePackage.relaunchFlag)
        if db.bool(forKey:"hasLaunched") && (model.prefs.quiet || updated) && model.access {
            model.refresh(background:true)
            if updated { toast("DachsDeck \(UpdatePackage.current) 업데이트 완료") }
        } else {
            show()
        }
        db.set(true,forKey:"hasLaunched")
    }
    /// Seconds since the last key, click, scroll or pointer movement.
    static func idleTime() -> TimeInterval {
        guard let any = CGEventType(rawValue:~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:any)
    }
    func connectHotkeys() {
        commandTab.allowed = { [weak self] in
            guard let self else { return false }
            return self.model.access && !self.model.busy && !self.model.paused &&
                !self.model.demo && !self.model.fileDialog && self.model.prefs.cycle == .command &&
                (!self.panel.isVisible || self.model.page == .deck)
        }
        commandTab.onTab = { [weak self] id in
            DispatchQueue.main.async {
                guard let self, self.commandTab.allowed() else { return }
                self.hotkey(id)
            }
        }
        commandTab.unavailable = { [weak self] in
            guard let self else { return }
            self.model.hold = false
            let name = CycleKey.command.label
            if !self.model.failedKeys.contains(name) { self.model.failedKeys.append(name) }
        }
        keys.callback = { [weak self] id in self?.hotkey(id) }
        keys.released = { [weak self] key in self?.finishGesture(key.code) }
    }
    private func connectDrag() {
        drag.allowed = { [weak self] in
            guard let self else { return false }
            return self.model.access && !self.model.busy && !self.model.paused && !self.model.fileDialog && !self.panel.isVisible
        }
        drag.previous = { [weak self] in self?.model.cache ?? [] }
        drag.freeSize = { [weak self] row in self?.model.placement(row)?.before.size }
        drag.gap = { [weak self] in CGFloat(self?.model.prefs.gap ?? 0) }
        drag.finished = { [weak self] in self?.model.dragged($0) }
        // Menu bar apps send no launch notification, so watch the list to notice other window managers.
        appWatch = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _,_ in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.model.rival != RivalManager.running() { self.install() }
                else if self.model.prefs.remap?.enabled == true,
                        (self.model.remapState == .karabiner) != KeyRemapper.karabinerRunning { self.configureRemap() }
            }
        }
    }
    func installPanelMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp,.flagsChanged,.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] event in
            guard let self else { return event }
            if self.shortcutGuide.handleLocal(event) { return nil }
            guard event.type != .otherMouseDown, self.panel.isVisible, event.window === self.panel else { return event }
            if event.type == .keyUp {
                if self.finishGesture(Int(event.keyCode)) { return nil }
                return event
            }
            if event.type == .flagsChanged {
                if self.model.hold && !event.modifierFlags.contains(self.model.switchCycle.releaseFlag) {
                    self.timer?.invalidate()
                    self.model.release()
                }
                return event
            }
            if event.type != .keyDown {
                if self.model.useStage { return event }
                self.model.hold = false
                return event
            }
            let composing = (self.panel.firstResponder as? NSTextView)?.hasMarkedText() == true
            if !composing && self.model.demo && !self.model.hold && self.model.page == .deck && self.model.commands.enabled,
               let binding = self.model.commands.keys.first(where:{ $0.value == KeyChord(event) }) {
                if !event.isARepeat {
                    if binding.key == .gesture { self.gestureKey = Int(event.keyCode) }
                    self.dispatchCommand(binding.key)
                }
                return nil
            }
            let handled = self.model.processKey(event,composing:composing)
            if self.model.hold && self.timer?.isValid != true { self.watchSwitchRelease() }
            return handled ? nil : event
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !testMode { show() }
        return true
    }
    private func configureScrolling() {
        scrollFilter.configure(model.prefs.scroll ?? ScrollSettings(),access:model.filtersInput && !testMode && !model.paused)
        model.scrollActive = scrollFilter.active
    }
    /// Unlike the shortcuts, this needs no permission and keeps working while they are paused.
    private func configureRemap() {
        guard !testMode else { return }
        let settings = model.prefs.remap ?? RemapSettings()
        let key = settings.enabled && settings.hangul != .off ? InputSourceKey.current() : nil
        if model.inputSourceKey != key { model.inputSourceKey = key }
        let pairs = settings.mappings(inputSource:key)
        let resting = settings.enabled && KeyRemapper.karabinerRunning
        let done = remapper.apply(resting ? [] : pairs)
        let state: RemapState = resting ? .karabiner : pairs.isEmpty ? .off : done ? .active : .failed
        if model.remapState != state { model.remapState = state }
    }
    private func install() {
        configureScrolling()
        configureRemap()
        shortcutGuide.configure()
        gesture.cancel()
        gestureKey = nil
        let rival = RivalManager.running()
        if model.rival != rival { model.rival = rival }
        if model.paused { keys.reset(); model.failedKeys = [] }
        else { model.failedKeys = keys.install(access:model.access,prefs:model.prefs,library:model.savedSets,
                                                 yielding:rival != nil && !model.keysShared) }
        drag.stop()
        if model.filtersInput && !model.paused && !testMode && (model.prefs.options ?? DeckOptions()).grab { _ = drag.start() }
        commandTab.stop()
        if model.prefs.cycle == .command && !model.paused && model.filtersInput && !testMode && !commandTab.start() {
            model.failedKeys.append(CycleKey.command.label)
        }
        item?.button?.sendAction(on:menuGestures ? [.leftMouseDown,.rightMouseUp] : [.leftMouseUp,.rightMouseUp])
        item?.button?.toolTip = model.failedKeys.isEmpty ? "DachsDeck · \(model.prefs.searchHint) · 우클릭으로 메뉴 열기" : "DachsDeck · 단축키 충돌  " + model.failedKeys.joined(separator:" ")
    }
    private func recheck() {
        // The input source key may have changed in System Settings meanwhile.
        if panel.isVisible && !model.demo && model.page == .commands && model.inputTab == .remap { configureRemap() }
        if model.page == .settings && !model.demo && panel.isVisible {
            model.readLogin()
            let permitted = CGPreflightScreenCaptureAccess()
            if model.captureAllowed != permitted { model.captureAllowed = permitted }
        }
        let prior = model.access
        model.setPermission(WindowBridge.permitted)
        if !prior && model.access {
            waitingForPermission = false
            if panel.isVisible { model.show() }
            else {
                model.refresh(background:true)
                toast((ControlReach.now([]).limited ? "일부 앱만 허용됨   " : "권한 허용됨   ") + model.prefs.searchHint)
            }
        }
    }
    @objc private func dismissGuide(_ note: Notification) { shortcutGuide.cancel() }
    @objc private func workspaceEvent(_ note: Notification) {
        if note.name == NSWorkspace.didActivateApplicationNotification ||
            note.name == NSWorkspace.activeSpaceDidChangeNotification ||
            note.name == NSApplication.didChangeScreenParametersNotification { shortcutGuide.cancel() }
        if note.name == NSApplication.didChangeScreenParametersNotification {
            gesture.cancel()
            model.session.pair = nil
            let screens = Display.connected
            if model.prefs.rules?.reconnect == true { model.automation.displaysChanged(screens) }
            if model.hold && !model.demo && screens != model.screens {
                model.hold = false
                model.screens = screens
                model.feedback("화면 구성 변경으로 창 전환 취소")
                panel.moveToPointerScreen()
            }
        }
        if model.hold && panel.isVisible && !panel.isKeyWindow && Date() < model.keyUntil { panel.makeKey() }
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            let pid = app.processIdentifier
            switch note.name {
            case NSWorkspace.didLaunchApplicationNotification:
                guard model.access, !model.demo, let bundle = app.bundleIdentifier,
                      !model.launching.contains(bundle), model.rules.apps[bundle]?.tile != nil else { return }
                model.automation.launched(pid,bundle:bundle,rules:model.rules)
            case NSWorkspace.didTerminateApplicationNotification:
                model.automation.terminated(pid)
                guard app.activationPolicy == .regular else { return }
            default: if app.activationPolicy == .regular { model.remember(pid) }
            }
        }
        // Helpers and agents start all the time and never add a window to the list.
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app.activationPolicy != .regular, note.name != NSWorkspace.didTerminateApplicationNotification { return }
        scheduleScan()
    }
    private func scheduleScan() {
        pendingScan?.cancel()
        guard model.access else { return }
        let scan = DispatchWorkItem { [weak self] in
            guard let self, !self.model.hold, !self.model.loading else { return }
            if !WindowBridge.permitted { self.model.setPermission(false); return }
            if self.panel.isVisible && self.model.page == .deck && !self.model.demo {
                self.model.screens = Display.connected
            }
            self.model.refresh(background: !self.panel.isVisible)
        }
        pendingScan = scan
        DispatchQueue.main.asyncAfter(deadline:.now()+0.42,execute:scan)
    }
    @objc private func menuPress(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp || NSEvent.modifierFlags.contains(.control) {
            model.cancel()
            model.readLogin()
            item.menu = statusMenu()
            sender.performClick(nil)
            item.menu = nil
        } else if menuGestures && NSApp.currentEvent?.type == .leftMouseDown && !panel.isVisible {
            beginGesture(menu:true)
        } else { hotkey(1) }
    }
    // The panel is nonactivating. Keep app commands in the status item so
    // opening DachsDeck never replaces the front app's menu bar.
    func statusMenu() -> NSMenu {
        let menu = NSMenu(title:"DachsDeck")
        menu.autoenablesItems = false
        @discardableResult
        func line(_ title:String,_ action:Selector,_ key:String = "",in parent:NSMenu? = nil) -> NSMenuItem {
            let entry = NSMenuItem(title:title,action:action,keyEquivalent:key)
            entry.target = self
            (parent ?? menu).addItem(entry)
            return entry
        }
        func submenu(_ title:String) -> NSMenu {
            let group = NSMenu(title:title)
            group.autoenablesItems = false
            menu.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu = group
            return group
        }
        func link(_ title:String,_ url:URL,in parent:NSMenu) {
            line(title,#selector(openLink(_:)),in:parent).representedObject = url
        }
        if let version = model.updater.pendingVersion {
            let notice = line("새 버전 \(version) 설치 후 재시작",#selector(installUpdate))
            notice.isEnabled = !model.updater.installing
            notice.image = NSImage(systemSymbolName:"arrow.down.circle",accessibilityDescription:nil)
            // Built with the macOS 27 SDK, menus leave out pictures unless told otherwise.
            #if compiler(>=6.4)
            if #available(macOS 27.0,*) { notice.preferredImageVisibility = .visible }
            #endif
            menu.addItem(.separator())
        }
        func show(_ key:KeyChord?,on entry:NSMenuItem) {
            guard let key, !model.paused, !model.failedKeys.contains(key.label) else { return }
            entry.keyEquivalent = key.menuKey
            entry.keyEquivalentModifierMask = key.menuModifiers
        }
        show(model.prefs.search.chord,on:line("창 검색",#selector(openPanel)))
        let hidden = line("숨은 창 찾기",#selector(recover))
        if model.access { show(model.prefs.inputs.rescueChord,on:hidden) }
        hidden.isEnabled = model.access
        line("저장한 배치…",#selector(worksets)).isEnabled = model.access && !model.savedSets.isEmpty
        line("배치 기록…",#selector(history)).isEnabled = model.access && !model.undoStack.isEmpty
        if !model.session.minimized.isEmpty && !model.demo { line("다른 창 복원",#selector(restoreFocus)) }
        menu.addItem(.separator())
        line("설정…",#selector(settings),",")
        let shortcuts = submenu("설정 바로가기")
        for section in SettingsSection.sections.dropFirst() {
            let entry = line(section.name + "…",#selector(openSection(_:)),in:shortcuts)
            entry.representedObject = section
        }
        let files = submenu("파일")
        line("설정 가져오기…",#selector(importFile),in:files)
        line("설정 내보내기…",#selector(exportFile),in:files)
        let login = line(model.login == .approval ? "로그인 항목 승인…" : "로그인 시 자동 실행",#selector(toggleLogin))
        login.state = model.login == .approval ? .mixed : model.login == .on ? .on : .off
        if !model.access { line("권한 설정…",#selector(permission)) }
        if !model.failedKeys.isEmpty { line("단축키 다시 등록",#selector(retryKeys)) }
        line(model.paused ? "단축키와 스크롤 다시 켜기" : "단축키와 스크롤 일시 중지",#selector(togglePause))
        menu.addItem(.separator())
        let help = submenu("도움말")
        line("DachsDeck 사용법",#selector(guide),in:help)
        link("웹사이트",ProjectLink.website,in:help)
        link("GitHub",ProjectLink.repository,in:help)
        help.addItem(.separator())
        link("문제 신고 및 기능 제안",ProjectLink.issues,in:help)
        link("후원하기",ProjectLink.sponsor,in:help)
        help.addItem(.separator())
        line("예시 창으로 연습",#selector(explore),in:help)
        line("DachsDeck에 관하여",#selector(about))
        line("업데이트 확인…",#selector(checkUpdates))
        menu.addItem(.separator())
        line("DachsDeck 종료",#selector(quit),"q")
        return menu
    }

    @objc private func openSection(_ sender:NSMenuItem) {
        guard let section = sender.representedObject as? SettingsSection else { return }
        showSettings(section)
    }
    private func showSettings(_ section:SettingsSection) {
        guard !model.busy else { return }
        show()
        model.selectSettings(section)
    }
    @objc private func about() { AboutPanel.show() }
    @objc private func checkUpdates() {
        guard !model.busy else { return }
        show()
        model.checkUpdates()
    }
    // The settings page shows the progress, and the reason when this copy cannot be replaced.
    @objc private func installUpdate() {
        guard !model.busy else { return }
        showSettings(.files)
        model.updater.update()
    }
    @objc private func openLink(_ sender:NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }
    private func markUpdate(_ known:Bool) {
        guard let button = item.button, known != (updateDot != nil) else { return }
        if !known { updateDot?.removeFromSuperview(); updateDot = nil; return }
        let dot = UpdateDot()
        dot.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(dot)
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant:6),dot.heightAnchor.constraint(equalToConstant:6),
                                     dot.topAnchor.constraint(equalTo:button.topAnchor,constant:3),
                                     dot.trailingAnchor.constraint(equalTo:button.trailingAnchor,constant:-2)])
        updateDot = dot
    }
    @objc private func importFile() { settingsFile(importing:true) }
    @objc private func exportFile() { settingsFile(importing:false) }
    private func settingsFile(importing:Bool) {
        guard !model.busy else { return }
        showSettings(.files)
        model.transferSettings(importing:importing)
    }
    @objc private func history() {
        guard !model.busy else { return }
        show()
        if model.access { model.page = .timeline }
    }
    private var menuGestures: Bool {
        !model.paused && model.access && model.prefs.map.enabled && model.prefs.map.menuDrag
    }
    @objc private func togglePause() {
        model.paused.toggle()
        install()
        item.button?.image = NSImage(systemSymbolName:model.paused ? "pause.circle" : "rectangle.stack",accessibilityDescription:"DachsDeck")
    }
    @objc private func restoreFocus() {
        if !model.demo && !model.session.minimized.isEmpty { model.toggleFocus([],windows:[]) }
    }
    @objc private func retryKeys() { install() }
    @objc private func toggleLogin() {
        if model.login == .approval { model.openLoginSettings(); return }
        model.updateLogin(!model.login.requested)
        if !model.loginError.isEmpty || model.login == .approval { settings() }
    }
    @objc private func settings() { showSettings(.general) }
    @objc private func worksets() { show(); if model.access { model.openLibrary() } }
    @objc private func recover() {
        if !panel.isVisible || model.page != .deck || model.demo { show() }
        guard model.page == .deck else { return }
        model.clearGroup()
        model.search("")
        model.filter(.recovery)
    }
    @objc private func permission() { model.request() }
    @objc private func openPanel() { show() }
    @objc private func explore() { show(preview:true) }
    @objc private func guide() { show(); model.page = .guide }
    @objc private func quit() { NSApp.terminate(nil) }
    @discardableResult
    private func finishGesture(_ code:Int) -> Bool {
        guard gestureKey == code else { return false }
        gestureKey = nil
        guard gesture.active, !gesture.fromMenu else { return false }
        gesture.finish()
        return true
    }
    private func beginGesture(menu:Bool) {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let inDemo = model.demo
        gesture.theme = model.options.theme
        gesture.begin(menu:menu,map:model.commands,library:model.library) { [weak self] command in
            guard let self, self.model.demo == inDemo, !self.model.busy else { return }
            guard command == .panel || inDemo || pid == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            self.dispatchCommand(command)
        }
    }
    private func dispatchCommand(_ command:DeckCommand) {
        guard !model.busy else { return }
        if panel.isVisible && model.page != .deck { return }
        model.hold = false
        if command == .gesture { beginGesture(menu:false); return }
        gesture.cancel()
        switch command {
        case .panel: hotkey(1)
        case .recovery:
            if model.demo { model.clearGroup(); model.search(""); model.filter(.recovery) }
            else { recover() }
        case .timeline:
            if !panel.isVisible { show() }
            if model.page == .deck { model.page = .timeline }
        case .library,.settings,.rules:
            if !panel.isVisible { show() }
            if command == .library { model.openLibrary() }
            else if command == .rules { model.openRules() }
            else { model.openSettings() }
        default: model.executeDirect(command)
        }
    }
    private func hotkey(_ id: Int) {
        shortcutGuide.cancel()
        guard !model.paused || id == 1 else { return }
        if model.capturingKey, let key = keys.registered[id] {
            model.capture(key)
            return
        }
        if model.busy { toast("창 배치가 끝나면 다시 여세요"); return }
        if let key = keys.registered[id], model.hold, key.modifiers & cmdKey == 0,
           model.switchKey(key.code,shift:key.modifiers & shiftKey != 0,repeated:false) { return }
        if let key = keys.registered[id], var command = keys.custom[id] {
            if model.demo {
                guard model.commands.enabled,
                      let match = model.commands.keys.first(where:{ $0.value == key }) else { return }
                command = match.key
            }
            if command == .gesture { gestureKey = key.code }
            dispatchCommand(command)
            return
        }
        gesture.cancel()
        if id == 4 { recover(); return }
        if id == 1 {
            if panel.isVisible { model.cancel() } else { show() }
            return
        }
        // 2 and 3 walk through every window, 5 and 6 through those of the app in front.
        let delta = id == 2 || id == 5 ? 1 : -1, sameApp = id >= 5
        if panel.isVisible && model.page == .deck {
            model.cycleKey(delta,sameApp:sameApp)
            if model.hold && timer?.isValid != true { watchSwitchRelease() }
        } else if !model.busy {
            show(delta:delta,sameApp:sameApp)
        }
    }
    func show(delta: Int = 0, preview: Bool = false, sameApp: Bool = false) {
        shortcutGuide.cancel()
        guard !model.busy else { toast("창 배치가 끝나면 다시 여세요"); return }
        pendingScan?.cancel()
        model.setPermission(WindowBridge.permitted)
        if model.access { waitingForPermission = false }
        model.show(quick:delta,preview:preview,sameApp:sameApp)
        panel.fit(model)
        panel.makeKeyAndOrderFront(nil)
        panel.focusSearch()
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
                if self?.model.fileDialog != true { self?.model.cancel() }
            }
        }
        watchSwitchRelease()
    }
    private func watchSwitchRelease() {
        // Carbon may open the panel after the key-up event has already gone by.
        timer?.invalidate()
        if model.hold {
            let t = Timer(timeInterval:0.016,repeats:true) { [weak self] timer in
                guard let self, self.panel.isVisible, self.model.hold else { timer.invalidate(); return }
                if !NSEvent.modifierFlags.contains(self.model.switchCycle.releaseFlag) { timer.invalidate(); self.model.release() }
            }
            timer = t
            RunLoop.main.add(t,forMode:.common)
        }
    }
    func hide() {
        outline.hide()
        gesture.cancel()
        gestureKey = nil
        timer?.invalidate()
        if let monitor = clickMonitor { NSEvent.removeMonitor(monitor); clickMonitor = nil }
        panel.orderOut(nil)
        model.hold = false
        model.didHide()
    }
    func windowDidResignKey(_ notification: Notification) {
        // A native pop-up menu temporarily owns key status. Let it finish before checking.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.14) { [weak self] in
            guard let self, !self.model.fileDialog, self.panel.isVisible, !self.panel.isKeyWindow, !NSApp.isActive else { return }
            if NSApp.currentEvent?.type == .keyDown { self.model.cancel() }
        }
    }
    /// Hugs a short message and wraps a long one, such as an error that names a window.
    static func toastPanel(_ text: String) -> NSPanel {
        let label = Text(text).font(.system(size:13)).lineLimit(2).multilineTextAlignment(.center)
            .foregroundStyle(Color.primary).padding(.horizontal,16).padding(.vertical,10)
            .background(Color.paper,in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.line))
        let size = NSHostingController(rootView:label).sizeThatFits(in:CGSize(width:492,height:200))
        let hud = NSPanel(contentRect:CGRect(x:0,y:0,width:size.width.rounded(.up),height:size.height.rounded(.up)),
                          styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        hud.backgroundColor = .clear
        hud.isOpaque = false
        hud.level = .popUpMenu
        hud.ignoresMouseEvents = true
        hud.hidesOnDeactivate = false
        hud.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        let view = NSHostingView(rootView:label)
        // Otherwise the panel shrinks to the height of a single line and cuts the text.
        view.sizingOptions = []
        hud.contentView = view
        return hud
    }
    func toast(_ text: String, seconds: Double = 2.8) {
        lastToast?.orderOut(nil)
        let hud = Self.toastPanel(text)
        hud.appearance = model.options.theme.appearance
        if let s = Display.mouseScreen()?.visibleFrame { hud.setFrameOrigin(NSPoint(x:s.midX-hud.frame.width/2,y:s.maxY-100)) }
        // A message that eases in and out is noticed without startling.
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        hud.alphaValue = still ? 1 : 0
        hud.orderFrontRegardless()
        if !still { NSAnimationContext.runAnimationGroup { $0.duration = 0.14; hud.animator().alphaValue = 1 } }
        lastToast = hud
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds) {
            guard !still, hud.isVisible else { hud.orderOut(nil); return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; hud.animator().alphaValue = 0 }) { hud.orderOut(nil) }
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        shortcutGuide.stop()
        scrollFilter.stop()
        if !testMode { remapper.stop() }
        commandTab.stop()
        drag.stop()
        gesture.cancel()
        if !testMode {
            keys.reset()
            let active = model.demo ? model.liveFocus : model.session.minimized
            for row in active { _ = WindowBridge.minimize(row,to:false) }
            model.updater.installOnQuit()
        }
        if let monitor = eventMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = clickMonitor { NSEvent.removeMonitor(monitor) }
    }
}

// Colored mark on the template status item icon. Redrawn when the menu bar appearance changes.
private final class UpdateDot: NSView {
    override init(frame: NSRect) { super.init(frame:frame); wantsLayer = true }
    required init?(coder: NSCoder) { nil }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateLayer() {
        layer?.cornerRadius = 3
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor(Color.accent).cgColor }
    }
}
