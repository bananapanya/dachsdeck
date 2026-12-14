import AppKit
import Carbon.HIToolbox

struct ShortcutItem: Equatable {
    let title: String
    let keys: String
}

struct ShortcutGroup: Equatable {
    let title: String
    let items: [ShortcutItem]
}

// Only a fresh press of Command can start a hold. Releasing Shift after ⇧⌘,
// or keeping Command down after a shortcut, must not arm the timer again.
final class ShortcutGuide {
    private let model: DeckModel
    private var monitor: Any?
    private var interruptionMonitor: Any?
    private var timer: Timer?
    private var panel: ShortcutPanel?
    private var scan: BlockOperation?
    private let reader = OperationQueue()
    var tracking: Bool { timer != nil }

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
            if NSEvent.pressedMouseButtons != 0 { self.cancel(); return }
            self.observe(event)
        }
    }

    private static func commandAlone(_ flags:NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command,.shift,.option,.control,.function]) == .command
    }
    func observe(_ event:NSEvent) {
        if tracking {
            if event.type == .scrollWheel && panel != nil { return }
            if event.type == .flagsChanged && Self.commandAlone(event.modifierFlags) { return }
            cancel()
            return
        }
        guard event.type == .flagsChanged, Self.commandAlone(event.modifierFlags),
              event.keyCode == kVK_Command || event.keyCode == kVK_RightCommand, allowed else { return }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Also catch keys handled by the system before reaching AppKit, such as ⌘Tab.
        let downs = CGEventSource.counterForEventType(.combinedSessionState,eventType:.keyDown)
        let hold = Timer(fire:Date(timeIntervalSinceNow:0.65),interval:0.08,repeats:true) { [weak self] timer in
            guard let self, self.timer === timer else { timer.invalidate(); return }
            // While visible, recover from a missed modifier release (e.g. secure input).
            guard self.allowed, Self.commandAlone(NSEvent.modifierFlags),
                  CGEventSource.counterForEventType(.combinedSessionState,eventType:.keyDown) == downs,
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
        guard WindowBridge.permitted, let area = Display.mouseScreen()?.visibleFrame else { cancel(); return }
        let sheet = ShortcutSheet(name:app.localizedName ?? "현재 앱",icon:app.icon,groups:nil)
        let window = ShortcutPanel(area:area,sheet:sheet,theme:model.options.theme)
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
        scan = task
        reader.addOperation(task)
    }

    func cancel() {
        if let interruptionMonitor { NSEvent.removeMonitor(interruptionMonitor); self.interruptionMonitor = nil }
        timer?.invalidate()
        timer = nil
        scan?.cancel()
        scan = nil
        panel?.orderOut(nil)
        panel = nil
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        cancel()
    }
    deinit { stop() }
}
