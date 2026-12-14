import AppKit
import SwiftUI
import Carbon.HIToolbox

final class DeckPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(model: DeckModel) {
        super.init(contentRect:NSRect(x:0,y:0,width:RootView.width,height:RootView.height),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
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
        appearance = NSAppearance(named:.darkAqua)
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
    lazy var keys = Hotkeys()
    private var item: NSStatusItem!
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
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if testMode { runChecks(); return }
        panel.delegate = self
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName:"rectangle.stack",accessibilityDescription:"DachsDeck")
            button.target = self
            button.action = #selector(menuPress(_:))
            button.sendAction(on:[.leftMouseUp,.rightMouseUp])
            button.toolTip = "DachsDeck · \(model.prefs.searchHint) · 우클릭으로 설정"
        }
        model.close = { [weak self] in self?.hide() }
        model.focus = { [weak self] in DispatchQueue.main.async { self?.panel.focusSearch() } }
        model.request = { [weak self] in
            self?.waitingForPermission = true
            self?.hide()
            WindowBridge.openPermissionPane()
        }
        model.toast = { [weak self] text in self?.toast(text) }
        model.syncHotkeys = { [weak self] in self?.install() }
        keys.callback = { [weak self] id in self?.hotkey(id) }
        model.access = WindowBridge.permitted
        install()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector:#selector(workspaceEvent(_:)),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        center.addObserver(self, selector:#selector(workspaceEvent(_:)),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(workspaceEvent(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.leftMouseDown,.rightMouseDown]) { [weak self] event in
            guard let self, self.panel.isVisible, event.window === self.panel else { return event }
            if event.type != .keyDown {
                self.model.hold = false
                return event
            }
            let composing = (self.panel.firstResponder as? NSTextView)?.hasMarkedText() == true
            return self.model.processKey(event,composing:composing) ? nil : event
        }
        permissionsTimer = Timer.scheduledTimer(withTimeInterval:2.0,repeats:true) { [weak self] _ in
            guard let self, self.waitingForPermission || self.panel.isVisible else { return }
            self.recheck()
        }
        let db = UserDefaults.standard
        if db.bool(forKey:"hasLaunched") && model.prefs.quiet && model.access {
            model.refresh(background:true)
        } else {
            show()
        }
        db.set(true,forKey:"hasLaunched")
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !testMode { show() }
        return true
    }
    private func install() {
        model.failedKeys = keys.install(access:model.access,prefs:model.prefs)
        item?.button?.toolTip = model.failedKeys.isEmpty ? "DachsDeck · \(model.prefs.searchHint) · 우클릭으로 설정" : "DachsDeck · 단축키 충돌  " + model.failedKeys.joined(separator:" ")
    }
    private func recheck() {
        if model.page == .settings { model.readLogin() }
        let prior = model.access
        model.setPermission(WindowBridge.permitted)
        if !prior && model.access {
            waitingForPermission = false
            if panel.isVisible { model.show() }
            else { model.refresh(background:true); toast("DachsDeck 준비 완료   " + model.prefs.searchHint) }
        }
    }
    @objc private func workspaceEvent(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app.activationPolicy == .regular { model.remember(app.processIdentifier) }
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
            hide()
            let menu = NSMenu()
            func line(_ name: String, _ action: Selector) -> NSMenuItem {
                let entry = NSMenuItem(title:name,action:action,keyEquivalent:"")
                entry.target = self
                menu.addItem(entry)
                return entry
            }
            _ = line("창 검색 및 배치     " + model.prefs.searchHint,#selector(openPanel))
            if model.access {
                _ = line("다시 찾기" + (model.prefs.rescue ? "     ⌃⌥R" : ""),#selector(recover))
                if !model.savedSets.isEmpty { _ = line("저장한 조합…",#selector(worksets)) }
            }
            _ = line("사용법",#selector(guide))
            _ = line("예시 창으로 체험",#selector(explore))
            menu.addItem(.separator())
            _ = line("설정…     ⌘,",#selector(settings))
            model.readLogin()
            let loginItem = line(model.login == .approval ? "로그인 항목 승인 필요…" : "로그인할 때 자동 실행",#selector(toggleLogin))
            loginItem.state = model.login == .approval ? .mixed : model.login == .on ? .on : .off
            if !model.access { _ = line("손쉬운 사용 설정 열기…",#selector(permission)) }
            if !model.failedKeys.isEmpty { _ = line("단축키 다시 등록",#selector(retryKeys)) }
            menu.addItem(.separator())
            _ = line("DachsDeck 종료",#selector(quit))
            item.menu = menu
            sender.performClick(nil)
            item.menu = nil
        } else { hotkey(1) }
    }
    @objc private func retryKeys() { install() }
    @objc private func toggleLogin() {
        if model.login == .approval { model.openLoginSettings(); return }
        model.updateLogin(!model.login.requested)
        if !model.loginError.isEmpty || model.login == .approval { settings() }
    }
    @objc private func settings() { show(); model.openSettings() }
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
    private func hotkey(_ id: Int) {
        if model.busy { toast("창 배치가 끝나면 다시 열어 주세요"); return }
        if id == 4 { recover(); return }
        if id == 1 {
            if panel.isVisible { model.cancel() } else { show() }
            return
        }
        let delta = id == 2 ? 1 : -1
        if panel.isVisible && model.page == .deck && !model.demo {
            model.step(delta)
        } else if !model.busy {
            show(delta:delta)
        }
    }
    func show(delta: Int = 0, preview: Bool = false) {
        pendingScan?.cancel()
        model.setPermission(WindowBridge.permitted)
        if model.access { waitingForPermission = false }
        model.show(quick:delta,preview:preview)
        panel.moveToPointerScreen()
        panel.makeKeyAndOrderFront(nil)
        panel.focusSearch()
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
                self?.model.cancel()
            }
        }
        timer?.invalidate()
        if model.hold {
            let t = Timer(timeInterval:0.016,repeats:true) { [weak self] timer in
                guard let self, self.panel.isVisible, self.model.hold else { timer.invalidate(); return }
                if !NSEvent.modifierFlags.contains(.option) { timer.invalidate(); self.model.release() }
            }
            timer = t
            RunLoop.main.add(t,forMode:.common)
        }
    }
    func hide() {
        timer?.invalidate()
        if let monitor = clickMonitor { NSEvent.removeMonitor(monitor); clickMonitor = nil }
        panel.orderOut(nil)
    }
    func windowDidResignKey(_ notification: Notification) {
        // A native pop-up menu temporarily owns key status. Let it finish before checking.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.14) { [weak self] in
            guard let self, self.panel.isVisible, !self.panel.isKeyWindow, !NSApp.isActive else { return }
            if NSApp.currentEvent?.type == .keyDown { self.model.cancel() }
        }
    }
    func toast(_ text: String) {
        lastToast?.orderOut(nil)
        let hud = NSPanel(contentRect:NSRect(x:0,y:0,width:440,height:46),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        hud.backgroundColor = .clear
        hud.isOpaque = false
        hud.level = .popUpMenu
        hud.ignoresMouseEvents = true
        hud.hidesOnDeactivate = false
        hud.contentView = NSHostingView(rootView: Text(text).font(.system(size:14,weight:.medium))
            .foregroundStyle(.white).padding(.horizontal,18).frame(height:44).background(Color.paper,in:Capsule()))
        if let s = Display.mouseScreen()?.visibleFrame { hud.setFrameOrigin(NSPoint(x:s.midX-hud.frame.width/2,y:s.maxY-100)) }
        hud.orderFrontRegardless()
        lastToast = hud
        DispatchQueue.main.asyncAfter(deadline:.now()+2.8) { hud.orderOut(nil) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        if !testMode { keys.reset() }
        if let monitor = eventMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = clickMonitor { NSEvent.removeMonitor(monitor) }
    }
}
