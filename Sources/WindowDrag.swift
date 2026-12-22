import AppKit
import ApplicationServices

private final class MouseTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private let handler: (CGEventType,CGEvent) -> Bool
    var lost: () -> Void = {}
    init?(_ kinds: [CGEventType], enabled: Bool, handler: @escaping (CGEventType,CGEvent) -> Bool) {
        self.handler = handler
        let mask = kinds.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,
                                          eventsOfInterest:mask,callback:{ _,type,event,context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<MouseTap>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                tap.lost()
                return Unmanaged.passUnretained(event)
            }
            return tap.handler(type,event) ? nil : Unmanaged.passUnretained(event)
        },userInfo:Unmanaged.passUnretained(self).toOpaque()),
              let loop = CFMachPortCreateRunLoopSource(nil,port,0) else { return nil }
        self.port = port
        source = loop
        CFRunLoopAddSource(CFRunLoopGetMain(),loop,.commonModes)
        enable(enabled)
    }
    func enable(_ on: Bool) { if let port { CGEvent.tapEnable(tap:port,enable:on) } }
    deinit {
        if let port { CGEvent.tapEnable(tap:port,enable:false); CFMachPortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes) }
    }
}

/// Pure geometry for dragging with a modifier. Coordinates are Accessibility points.
enum DragGeometry {
    static func zone(_ p: CGPoint, in screens: [Display]) -> (Tile,Display)? {
        // The pointer can rest just outside the last pixel, but a neighboring display owns its own edge.
        guard let screen = screens.first(where:{ $0.frame.contains(p) }) ??
                screens.first(where:{ $0.frame.insetBy(dx:-1,dy:-1).contains(p) }) else { return nil }
        let f = screen.frame, edge: CGFloat = 10
        let left = p.x-f.minX < edge, right = f.maxX-p.x < edge, top = p.y-f.minY < edge, bottom = f.maxY-p.y < edge
        guard left || right || top || bottom else { return nil }
        let x = (p.x-f.minX)/f.width, y = (p.y-f.minY)/f.height
        if left { return (y < 0.2 ? .topLeft : y > 0.8 ? .bottomLeft : .left,screen) }
        if right { return (y < 0.2 ? .topRight : y > 0.8 ? .bottomRight : .right,screen) }
        if top { return (x < 0.12 ? .topLeft : x > 0.88 ? .topRight : .fill,screen) }
        return (x < 1.0/3 ? .one : x < 2.0/3 ? .two : .three,screen)
    }
    /// Keeps the grabbed spot under the pointer when a tiled window returns to its former size.
    static func moved(_ frame: CGRect, size: CGSize, from start: CGPoint, to p: CGPoint) -> CGRect {
        let fraction = CGPoint(x:(start.x-frame.minX)/frame.width,y:(start.y-frame.minY)/frame.height)
        return CGRect(x:(p.x-size.width*fraction.x).rounded(),y:(p.y-size.height*fraction.y).rounded(),
                      width:size.width,height:size.height)
    }
    /// The corner nearest to the grabbed spot follows the pointer. The opposite corner stays.
    static func resized(_ frame: CGRect, from start: CGPoint, to p: CGPoint) -> CGRect {
        let dx = p.x-start.x, dy = p.y-start.y, least = CGSize(width:160,height:100)
        var r = frame
        if start.x < frame.midX {
            r.size.width = max(least.width,frame.width-dx); r.origin.x = frame.maxX-r.width
        } else { r.size.width = max(least.width,frame.width+dx) }
        if start.y < frame.midY {
            r.size.height = max(least.height,frame.height-dy); r.origin.y = frame.maxY-r.height
        } else { r.size.height = max(least.height,frame.height+dy) }
        return CGRect(x:r.minX.rounded(),y:r.minY.rounded(),width:r.width.rounded(),height:r.height.rounded())
    }
}

/// Hold ⌃⌥ and drag anywhere in a window to move it, or drag with the right button to resize it.
/// Only button presses are watched while idle. Pointer motion is read during a drag we started.
final class WindowDrag {
    struct Outcome {
        let row: WindowItem
        let before: CGRect
        let after: CGRect
        let tile: Tile?
    }
    var allowed: () -> Bool = { false }
    var previous: () -> [WindowItem] = { [] }
    /// The size a window had before it was tiled, when it still sits in that tile.
    var freeSize: (WindowItem) -> CGSize? = { _ in nil }
    var gap: () -> CGFloat = { 0 }
    var finished: (Outcome) -> Void = { _ in }

    private let queue = DispatchQueue(label:"DachsDeck.drag",qos:.userInteractive)
    private var press: MouseTap?
    private var motion: MouseTap?
    private var overlay: NSPanel?
    // Main thread.
    private var token = 0
    private var active = false
    /// A window was found under the pointer. Without one there is nothing to snap.
    private var holding = false
    private var moved = false
    private var writing = false
    private var resizing = false
    private var origin = CGPoint.zero
    private var latest = CGPoint.zero
    private var screens = [Display]()
    // Worker queue.
    private var grabbed: (row:WindowItem,node:AXUIElement,frame:CGRect,size:CGSize)?

    func start() -> Bool {
        stop()
        press = MouseTap([.leftMouseDown,.rightMouseDown],enabled:true) { [weak self] type,event in
            guard let self else { return false }
            if self.active { return true }
            let held = event.flags.intersection([.maskControl,.maskAlternate,.maskShift,.maskCommand])
            guard held == [.maskControl,.maskAlternate], self.allowed() else { return false }
            self.begin(event.location,resize:type == .rightMouseDown)
            return true
        }
        motion = MouseTap([.leftMouseDragged,.rightMouseDragged,.leftMouseUp,.rightMouseUp],enabled:false) { [weak self] type,event in
            guard let self, self.active else { return false }
            if type == .leftMouseUp || type == .rightMouseUp { self.end(event.location) } else { self.track(event.location) }
            return true
        }
        press?.lost = { [weak self] in self?.press?.enable(true) }
        motion?.lost = { [weak self] in guard let self, self.active else { return }; self.end(self.latest,snap:false) }
        if press == nil || motion == nil { stop(); return false }
        return true
    }
    func stop() {
        if active { end(latest,snap:false) }
        press = nil
        motion = nil
    }
    var showsSnap: Bool { overlay?.isVisible == true }
    func begin(_ point: CGPoint, resize: Bool) {
        token += 1
        active = true
        holding = false
        moved = false
        writing = false
        resizing = resize
        origin = point
        latest = point
        screens = Display.connected
        motion?.enable(true)
        let apps = AppInfo.snapshot(), old = previous(), free = freeSize, id = token
        queue.async { [self] in
            grabbed = nil
            guard let row = WindowBridge.row(at:point,apps:apps,previous:old), !row.full, let node = row.ax else { return }
            let size = resize ? nil : DispatchQueue.main.sync { free(row) }
            grabbed = (row,node,row.bounds,size ?? row.bounds.size)
            DispatchQueue.main.async { [self] in
                guard id == token, active else { return }
                holding = true
                if moved { track(latest) }
            }
            _ = WindowBridge.raise(row)
        }
    }
    func track(_ point: CGPoint) {
        latest = point
        if !moved { moved = hypot(point.x-origin.x,point.y-origin.y) >= 5 }
        guard moved else { return }
        show(resizing || !holding ? nil : DragGeometry.zone(point,in:screens))
        write()
    }
    // Never queue one write per event. A slow app then gets fewer, current positions instead of a backlog.
    private func write() {
        guard !writing else { return }
        writing = true
        let point = latest, start = origin, resize = resizing, id = token
        queue.async { [self] in
            if let held = grabbed {
                let frame = resize ? DragGeometry.resized(held.frame,from:start,to:point)
                    : DragGeometry.moved(held.frame,size:held.size,from:start,to:point)
                WindowBridge.nudge(held.node,to:frame,resize:resize || held.size != held.frame.size)
            }
            DispatchQueue.main.async { [self] in
                guard id == token else { return }
                writing = false
                if active && latest != point { write() }
            }
        }
    }
    func end(_ point: CGPoint, snap: Bool = true) {
        let zone = snap && moved && !resizing ? DragGeometry.zone(point,in:screens) : nil
        let space = gap()
        if moved { latest = point; writing = false; write() }
        active = false
        motion?.enable(false)
        show(nil)
        guard moved else { return }
        queue.async { [self] in
            guard let held = grabbed else { return }
            grabbed = nil
            if let (tile,screen) = zone {
                _ = WindowBridge.setFrame(held.node,target:tile.frame(in:screen.work,current:held.frame,gap:space))
            }
            guard let after = WindowBridge.frame(held.node) else { return }
            let outcome = Outcome(row:held.row,before:held.frame,after:after,tile:zone?.0)
            DispatchQueue.main.async { self.finished(outcome) }
        }
    }
    private func show(_ zone: (Tile,Display)?) {
        guard let (tile,screen) = zone, let top = NSScreen.screens.first?.frame.maxY else { overlay?.orderOut(nil); return }
        let rect = Display.flip(tile.frame(in:screen.work,current:screen.work,gap:gap()).insetBy(dx:4,dy:4),top:top)
        let panel = overlay ?? SnapOverlay()
        overlay = panel
        if panel.isVisible && panel.frame == rect { return }
        panel.setFrame(rect,display:true)
        panel.orderFrontRegardless()
    }
}

private final class SnapOverlay: NSPanel {
    init() {
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        backgroundColor = .clear
        level = .floating
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
        contentView?.wantsLayer = true
        contentView?.layer?.cornerRadius = 10
        contentView?.layer?.borderWidth = 2
        contentView?.layer?.borderColor = NSColor.controlAccentColor.cgColor
        contentView?.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
    }
}

extension DeckModel {
    func dragged(_ outcome: WindowDrag.Outcome) {
        guard access, !demo, !WindowBridge.close(outcome.before,outcome.after) else { return }
        session.pair = nil
        if let tile = outcome.tile { notePlaced(outcome.row,tile:tile,before:outcome.before,landed:outcome.after) }
        else { session.placed[outcome.row.id] = nil }
        remember([Placement(window:outcome.row,target:outcome.before)])
        refresh(background:!panelVisible())
    }
}
