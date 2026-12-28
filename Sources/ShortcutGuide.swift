import AppKit
import Carbon.HIToolbox

enum ShortcutAction: Equatable {
    case none
    case menu(AXUIElement)
    case mac(MacKey)
}

struct ShortcutItem: Equatable {
    let title: String
    let keys: String
    var action: ShortcutAction = .none
    var enabled = true
    var canRun: Bool { enabled && action != .none }
}

struct ShortcutGroup: Equatable {
    let path:[String]
    let items:[ShortcutItem]
    var title:String { path.joined(separator:" › ") }
    var menu:String { path.first ?? "" }

    init(path:[String],items:[ShortcutItem]) {
        self.path = path
        self.items = items
    }
    init(title:String,items:[ShortcutItem]) {
        self.init(path:[title],items:items)
    }
}

// Only a fresh press of the left Command can start a hold. Releasing Shift after ⇧⌘,
// or keeping Command down after a shortcut, must not arm the timer again.
// The right Command is left alone, because many people switch between Korean and English with it.
final class ShortcutGuide {
    private let model: DeckModel
    private var monitor: Any?
    private var interruptionMonitor: Any?
    private var timer: Timer?
    private var panel: ShortcutPanel?
    private var operation: BlockOperation?
    private let reader = OperationQueue()
    var tracking: Bool { timer != nil }
    private var searching: Bool { panel?.search.active == true }

    init(model:DeckModel) {
        self.model = model
        reader.maxConcurrentOperationCount = 1
        reader.qualityOfService = .userInitiated
    }

    private var enabled: Bool {
        model.prefs.guideEnabled && model.access && !model.paused
    }
    private var allowed: Bool {
        enabled && !model.panelVisible() && !model.hold && !model.busy && !model.fileDialog && !model.demo
    }
    func configure() {
        cancel()
        guard enabled && !model.testing else { stop(); return }
        guard monitor == nil else { return }
        // Only modifier changes are observed while idle. No key text is read.
        monitor = NSEvent.addGlobalMonitorForEvents(matching:.flagsChanged) { [weak self] event in
            guard let self else { return }
            if NSEvent.pressedMouseButtons != 0 && !self.searching { self.cancel(); return }
            self.observe(event)
        }
    }

    private static func commandAlone(_ flags:NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command,.shift,.option,.control,.function]) == .command
    }
    private static func rightCommand(_ event:NSEvent) -> Bool {
        event.keyCode == kVK_RightCommand || event.modifierFlags.rawValue & UInt(NX_DEVICERCMDKEYMASK) != 0
    }

    // Only the guide's own input may be used to search. Other apps' events
    // remain interruptions and their key text is never inspected.
    func handleLocal(_ event:NSEvent) -> Bool {
        guard tracking, event.type != .keyUp else { return false }
        if let panel, panel.search.active,
           event.window === panel || (panel.isKeyWindow && event.type == .keyDown) {
            guard event.type == .keyDown else { return false }
            if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
            if event.keyCode == kVK_Escape { cancel(); return true }
            return panel.search.capture(event)
        }
        observe(event)
        return false
    }

    func observe(_ event:NSEvent) {
        if tracking {
            // A row's button needs both halves of the click, including the first
            // click while the other app still owns keyboard focus.
            if event.type == .leftMouseDown, let panel, event.window === panel { return }
            if event.type == .scrollWheel && panel != nil { return }
            if event.type == .flagsChanged && (searching || (Self.commandAlone(event.modifierFlags) && !Self.rightCommand(event))) { return }
            cancel()
            return
        }
        guard event.type == .flagsChanged, Self.commandAlone(event.modifierFlags),
              event.keyCode == kVK_Command, !Self.rightCommand(event), allowed else { return }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Also catch keys handled by the system before reaching AppKit, such as ⌘Tab.
        let downs = CGEventSource.counterForEventType(.combinedSessionState,eventType:.keyDown)
        let hold = Timer(fire:Date(timeIntervalSinceNow:0.65),interval:0.08,repeats:true) { [weak self] timer in
            guard let self, self.timer === timer else { timer.invalidate(); return }
            // While visible, recover from a missed modifier release (e.g. secure input).
            guard self.allowed, self.searching || (Self.commandAlone(NSEvent.modifierFlags) &&
                  CGEventSource.counterForEventType(.combinedSessionState,eventType:.keyDown) == downs),
                  let app = NSWorkspace.shared.frontmostApplication,
                  app.processIdentifier == pid, pid != getpid() else {
                self.cancel()
                return
            }
            if self.panel == nil { self.present(app) }
        }
        timer = hold
        RunLoop.main.add(hold,forMode:.common)
        if !model.testing {
            interruptionMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.keyDown,.leftMouseDown,.rightMouseDown,
                                                                            .otherMouseDown,.scrollWheel]) { [weak self] event in
                self?.observe(event)
            }
        }
    }

    private func present(_ app:NSRunningApplication) {
        guard let hold = timer, WindowBridge.permitted, let area = Display.mouseScreen()?.visibleFrame else { cancel(); return }
        let sheet = ShortcutSheet(name:app.localizedName ?? "현재 앱",icon:app.icon,groups:nil) { [weak self, weak hold] item in
            guard let self, let hold, self.timer === hold, item.canRun else { return }
            self.cancel()
            self.run(item,for:app)
        }
        let window = ShortcutPanel(area:area,sheet:sheet,theme:model.options.theme)
        window.search.close = { [weak self, weak window] in
            if let self, let window, self.panel === window { self.cancel() }
        }
        panel = window
        window.orderFrontRegardless()

        // Show the Mac shortcuts immediately. A slow app never blocks the event loop,
        // and a previous read cannot populate a later hold, even for the same PID.
        let pid = app.processIdentifier
        let task = BlockOperation()
        task.addExecutionBlock { [weak self, weak task, weak window] in
            guard let task, !task.isCancelled else { return }
            let groups = MenuShortcuts.read(pid:pid,cancelled:{ task.isCancelled })
            guard !task.isCancelled else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.panel === window, self.allowed,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                window.update(groups)
            }
        }
        operation = task
        reader.addOperation(task)
    }

    private func run(_ item:ShortcutItem, for app:NSRunningApplication) {
        guard allowed, !model.testing, WindowBridge.permitted, !app.isTerminated,
              NSWorkspace.shared.frontmostApplication == app else { return }
        switch item.action {
        case .none: return
        case .mac(let key):
            let events = key.events()
            guard !events.isEmpty else { model.toast("단축키 전송 실패"); return }
            for event in events { event.post(tap:.cghidEventTap) }
            // macOS 27.3 drops keys for apps that were not chosen and reports nothing.
            if model.reach.limited { model.toast("일부 앱만 허용되어 단축키가 전달되지 않았을 수 있습니다") }
        case .menu:
            let task = BlockOperation()
            task.addExecutionBlock { [weak self, weak task] in
                guard let task, !task.isCancelled else { return }
                let success = MenuShortcuts.press(item,pid:app.processIdentifier) {
                    !task.isCancelled && !app.isTerminated && app.isActive
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.operation === task else { return }
                    self.operation = nil
                    if !success { self.model.toast("메뉴 실행 여부를 확인할 수 없습니다") }
                }
            }
            operation = task
            reader.addOperation(task)
        }
    }

    func cancel() {
        if let interruptionMonitor { NSEvent.removeMonitor(interruptionMonitor); self.interruptionMonitor = nil }
        timer?.invalidate()
        timer = nil
        operation?.cancel()
        operation = nil
        panel?.orderOut(nil)
        panel = nil
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        cancel()
    }
    deinit { stop() }
}
