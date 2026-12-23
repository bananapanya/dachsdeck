import AppKit
import CryptoKit
import ApplicationServices

extension Display {
    static var connected: [Display] {
        let screens = NSScreen.screens
        let top = screens.first?.frame.maxY ?? 0
        return screens.enumerated().map { index, s in
            let number = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            let id = number?.uint32Value ?? UInt32(index)
            let serial = CGDisplaySerialNumber(id)
            let identifier = "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(serial)"
            let key = serial == 0 ? nil : Data(SHA256.hash(data:Data(identifier.utf8))).base64EncodedString()
            return Display(id:id, name:s.localizedName, frame:flip(s.frame,top:top),
                           work:flip(s.visibleFrame,top:top), hardwareKey:key)
        }
    }
    static func mouseScreen() -> NSScreen? {
        screen(at:NSEvent.mouseLocation) ?? NSScreen.main
    }
    // Cocoa reports a pointer at the top edge as y == frame.maxY, which CGRect.contains excludes.
    static func screen(at point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point,$0.frame,false) }
    }
}

struct WindowItem: Identifiable {
    var id = UUID()
    var pid: pid_t
    var app: String
    var title: String
    var bounds: CGRect
    var icon: NSImage?
    var ax: AXUIElement?
    var minimized = false
    var hidden = false
    var full = false
    var remembered = false
    var rank = Int.max
    var main = false
    var bundleID: String? = nil
    /// Set only for an installed app offered by search. It has no window, process or bounds yet.
    var launch: URL? = nil
    /// Set for a tab found by search. The rest describes the window that holds it.
    var tab: BrowserTab? = nil
    /// The title is a generated name such as "앱 · 창 2", which follows z-order rather than the window.
    var untitled = false

    var canAutoPlace: Bool { !full && !hidden && !minimized && !remembered && !bounds.isEmpty }
    func screen(_ screens: [Display]) -> Display? { Display.best(for: bounds, in: screens) }
    func lost(_ screens: [Display]) -> Bool { !full && bounds.width > 0 && bounds.height > 0 && screen(screens) == nil }
    func recoverable(_ screens: [Display]) -> Bool { minimized || hidden || lost(screens) || remembered }
    func status(_ screens: [Display]) -> String? {
        if minimized { return "최소화" }
        if hidden { return "숨김" }
        if lost(screens) { return "화면 밖" }
        if remembered { return "최근 공간" }
        if full { return "전체 화면" }
        return nil
    }
    func same(as old: WindowItem) -> Bool {
        guard pid == old.pid, let a = ax, let b = old.ax else { return id == old.id }
        return CFEqual(a, b)
    }
}

struct AppInfo {
    let pid: pid_t
    let name: String
    let icon: NSImage?
    let hidden: Bool
    var bundleID: String? = nil
    static func snapshot() -> [AppInfo] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, !app.isTerminated,
                  app.processIdentifier != getpid() else { return nil }
            return AppInfo(pid: app.processIdentifier, name: app.localizedName ?? "앱", icon: app.icon, hidden: app.isHidden, bundleID: app.bundleIdentifier)
        }
    }
}

struct Placement {
    var window: WindowItem
    var target: CGRect
    var timestamp = Date()
    /// The frame a size step started from. Set only for such a step.
    var basis: CGRect? = nil
    /// Meant for the middle of the screen. A window that will not take the size stays in the middle as it is.
    var centered = false
}

struct ActionReport {
    var errors = [String]()
    var previous = [Placement]()
    var adjusted = 0
    /// Frames the windows really ended up with. Apps may round a size to their own grid.
    var landed = [UUID:CGRect]()
}

// This bridge never captures screen pixels. AX supplies titles and states. CG supplies only z-order and bounds.
enum WindowBridge {
    static var permitted: Bool { AXIsProcessTrusted() }
    static func openPermissionPane() {
        // This shows a prompt before macOS 27.3 and lists the app under recent requests from then on.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func value(_ el: AXUIElement, _ key: String) -> AnyObject? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, key as CFString, &raw) == .success else { return nil }
        return raw
    }
    static func props(_ el: AXUIElement, _ keys: [String], _ status: UnsafeMutablePointer<AXError>? = nil) -> [AnyObject]? {
        var raw: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(el, keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
        status?.pointee = error
        guard error == .success, let a = raw as? [AnyObject], a.count == keys.count else { return nil }
        return a
    }
    private static func rect(_ p: AnyObject, _ s: AnyObject) -> CGRect? {
        guard CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size),
              point.x.isFinite, point.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 1, size.height > 1 else { return nil }
        return CGRect(origin: point, size: size)
    }
    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let a = props(el, [kAXPositionAttribute, kAXSizeAttribute]) else { return nil }
        return rect(a[0], a[1])
    }
    private static func item(_ w: AXUIElement, _ app: AppInfo, index: Int) -> WindowItem? {
        AXUIElementSetMessagingTimeout(w, 0.18)
        let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXPositionAttribute,
                    kAXSizeAttribute, kAXMinimizedAttribute, "AXFullScreen", kAXMainAttribute]
        guard let a = props(w, keys), a[0] as? String == kAXWindowRole else { return nil }
        let sub = a[1] as? String ?? ""
        let title = (a[2] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let mini = (a[5] as? Bool) == true
        let r = rect(a[3], a[4])
        if !mini && (sub == kAXFloatingWindowSubrole || (sub == kAXUnknownSubrole && title.isEmpty)) { return nil }
        if !mini && !app.hidden && (r == nil || r!.width < 70 || r!.height < 45) { return nil }
        let fallback = index == 0 ? app.name : "\(app.name) · 창 \(index + 1)"
        return WindowItem(pid: app.pid, app: app.name, title: title.isEmpty ? fallback : title,
                          bounds: r ?? .zero, icon: app.icon, ax: w, minimized: mini, hidden: app.hidden,
                          full: (a[6] as? Bool) == true, main: (a[7] as? Bool) == true, bundleID: app.bundleID,
                          untitled: title.isEmpty)
    }

    static func focusedWindow(_ pid:pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.25)
        guard let focused = value(app,kAXFocusedWindowAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        return (focused as! AXUIElement)
    }

    static func focusedItem(_ app:AppInfo, previous:[WindowItem]) -> WindowItem? {
        guard let node = focusedWindow(app.pid), var row = item(node,app,index:0) else { return nil }
        if let past = previous.first(where:{ row.same(as:$0) }) { row.id = past.id }
        return row
    }

    static func windows(_ app: AppInfo, old: [WindowItem]) -> [WindowItem] {
        let node = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(node, 0.22)
        var raw: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(node, kAXWindowsAttribute as CFString, &raw)
        // A busy app times out. Keep its known windows and their IDs (aliases, favorites, layouts)
        // instead of dropping them for this scan and probing each one again.
        if status == .cannotComplete && !old.isEmpty { return old }
        let list = (raw as? [AXUIElement]) ?? []
        var result: [WindowItem] = []
        for (i,w) in list.enumerated() {
            guard var row = item(w, app, index: i) else { continue }
            if let past = old.first(where: { row.same(as: $0) }) { row.id = past.id }
            if !result.contains(where: { $0.id == row.id }) { result.append(row) }
        }
        // Some apps omit windows on other Spaces. Keep only previously seen, still resolvable AX objects.
        for past in old where !result.contains(where: { $0.id == past.id }) {
            guard let ax = past.ax, var row = item(ax, app, index: result.count) else { continue }
            row.id = past.id
            row.remembered = true
            result.append(row)
        }
        return result
    }

    static func scan(_ apps: [AppInfo], previous: [WindowItem], front: pid_t?, recency: [pid_t]) -> [WindowItem] {
        guard permitted else { return [] }
        let lock = NSLock()
        var all = [[WindowItem]](repeating: [], count: apps.count)
        DispatchQueue.concurrentPerform(iterations: apps.count) { i in
            let app = apps[i]
            let rows = windows(app, old: previous.filter { $0.pid == app.pid })
            lock.lock()
            all[i] = rows
            lock.unlock()
        }
        return ordered(all.flatMap { $0 }, front: front, recency: recency)
    }

    // Refresh visible window order even when the user switched between windows of the same app.
    static func ordered(_ rows: [WindowItem], front: pid_t?, recency: [pid_t]) -> [WindowItem] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] ?? []
        var z: [pid_t:[(Int, CGRect)]] = [:]
        for (i,d) in list.enumerated() {
            guard d[kCGWindowLayer as String] as? Int == 0, let pid = d[kCGWindowOwnerPID as String] as? pid_t,
                  let dict = d[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict) else { continue }
            z[pid, default: []].append((i, frame))
        }
        var flat = rows
        let visiblePIDs = Set(z.keys)
        for i in flat.indices {
            let w = flat[i], b = w.bounds
            if !w.minimized && !w.hidden && !w.remembered,
               let match = z[w.pid]?.firstIndex(where: {
                   let r = $0.1
                   return abs(b.minX-r.minX)<3 && abs(b.minY-r.minY)<3 && abs(b.width-r.width)<4 && abs(b.height-r.height)<4
               }), let hit = z[w.pid]?.remove(at: match) {
                flat[i].rank = hit.0
            } else {
                flat[i].rank = 100000 + (recency.firstIndex(of: w.pid) ?? 1000)*100 + i
            }
            if w.pid == front && w.main && flat[i].rank >= 100000 && !w.minimized && !w.hidden && !w.remembered
               && !visiblePIDs.contains(w.pid) {
                flat[i].rank = -1
            }
        }
        return flat.sorted { $0.rank < $1.rank }
    }

    static func canLink(_ node:AXUIElement) -> Bool {
        guard let state = props(node,[kAXMinimizedAttribute,"AXFullScreen"]),
              state[0] as? Bool == false, state[1] as? Bool != true else { return false }
        var pid:pid_t = 0
        return AXUIElementGetPid(node,&pid) == .success && NSRunningApplication(processIdentifier:pid)?.isHidden == false
    }
    static func minimize(_ row:WindowItem, to state:Bool) -> Bool {
        guard let node = row.ax, (value(node,"AXFullScreen") as? Bool) != true,
              let before = value(node,kAXMinimizedAttribute) as? Bool, before != state else { return false }
        return flag(node,kAXMinimizedAttribute,state)
    }
    static func requestClose(_ row:WindowItem) -> Bool {
        guard let node = row.ax, let control = value(node,kAXCloseButtonAttribute),
              CFGetTypeID(control) == AXUIElementGetTypeID() else { return false }
        return AXUIElementPerformAction(control as! AXUIElement,kAXPressAction as CFString) == .success
    }
    static func flag(_ node: AXUIElement, _ attr: String, _ value: Bool) -> Bool {
        AXUIElementSetAttributeValue(node, attr as CFString, value ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }
    /// True when raising the window would change nothing, so a shortcut can skip activation and its delays.
    private static func isFocused(_ row: WindowItem) -> Bool {
        guard let node = row.ax, !row.minimized, !row.hidden, !row.remembered,
              DispatchQueue.main.sync(execute:{ NSWorkspace.shared.frontmostApplication?.processIdentifier }) == row.pid,
              let focused = focusedWindow(row.pid) else { return false }
        return CFEqual(focused,node)
    }
    /// The topmost ordinary window under a point in Accessibility coordinates.
    static func row(at point: CGPoint, apps: [AppInfo], previous: [WindowItem]) -> WindowItem? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] ?? []
        for entry in list where entry[kCGWindowLayer as String] as? Int == 0 {
            guard let dict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation:dict), bounds.contains(point),
                  entry[kCGWindowAlpha as String] as? Double != 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t else { continue }
            // Never reach through a window that belongs to an app we cannot control.
            guard let app = apps.first(where:{ $0.pid == pid }) else { return nil }
            return windows(app,old:previous.filter { $0.pid == pid }).first { !$0.remembered && close($0.bounds,bounds) }
        }
        return nil
    }
    private static func bringForward(_ row: WindowItem, delay: Bool) -> String? {
        guard let w = row.ax, let app = NSRunningApplication(processIdentifier: row.pid), !app.isTerminated,
              value(w, kAXRoleAttribute) != nil else { return "창이 닫혔습니다" }
        AXUIElementSetMessagingTimeout(w, 0.55)
        let wasHidden = app.isHidden
        if wasHidden { DispatchQueue.main.sync { _ = app.unhide() } }
        let mini = (value(w, kAXMinimizedAttribute) as? Bool) == true
        if mini && !flag(w, kAXMinimizedAttribute, false) { return "최소화를 풀 수 없습니다" }
        if mini || wasHidden { Thread.sleep(forTimeInterval: 0.085) }
        _ = flag(w, kAXMainAttribute, true)
        _ = AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        let requested = DispatchQueue.main.sync { app.activate(options: []) }
        _ = flag(w, kAXFocusedAttribute, true)
        let raised = AXUIElementPerformAction(w, kAXRaiseAction as CFString) == .success
        if delay || mini || row.remembered {
            Thread.sleep(forTimeInterval: row.remembered ? 0.36 : mini ? 0.21 : 0.04)
            _ = AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        if !raised && !requested && !app.isActive { return "창을 앞으로 가져오지 못했습니다" }
        if wasHidden && app.isHidden { return "앱의 숨김이 유지되고 있습니다" }
        if mini && (value(w, kAXMinimizedAttribute) as? Bool) == true { return "최소화가 유지되고 있습니다" }
        return nil
    }
    /// Reads the frame until it matches, stops changing or time runs out. Most apps match on the first read.
    private static func settled(_ node: AXUIElement, _ target: CGRect, from start: CGRect?) -> CGRect? {
        let begin = ProcessInfo.processInfo.systemUptime
        var last = frame(node), since = begin
        while let now = last, !close(now,target) {
            Thread.sleep(forTimeInterval:0.008)
            let time = ProcessInfo.processInfo.systemUptime
            guard let next = frame(node) else { return now }
            if next != now { since = time }
            last = next
            // A window that has not reacted at all may still be busy, so give it longer.
            let reacted = start.map { !close($0,next) } ?? true
            if time-since > (reacted ? 0.06 : 0.16) || time-begin > 0.4 { break }
        }
        return last
    }
    /// Assistive tools can leave this flag on. It makes some apps animate or ignore frame changes.
    private static func withoutEnhancedUI<T>(_ node: AXUIElement, _ body: () -> T) -> T {
        var pid: pid_t = 0
        guard AXUIElementGetPid(node,&pid) == .success else { return body() }
        let app = AXUIElementCreateApplication(pid), key = "AXEnhancedUserInterface"
        AXUIElementSetMessagingTimeout(app,0.1)
        guard value(app,key) as? Bool == true, flag(app,key,false) else { return body() }
        defer { _ = flag(app,key,true) }
        return body()
    }
    static func setFrame(_ node: AXUIElement, target: CGRect) -> CGRect? {
        withoutEnhancedUI(node) { applyFrame(node,target:target) }
    }
    /// One write without waiting, for positions that are replaced many times a second.
    static func nudge(_ node: AXUIElement, to target: CGRect, resize: Bool) {
        var origin = target.origin, size = target.size
        if let p = AXValueCreate(.cgPoint,&origin) { _ = AXUIElementSetAttributeValue(node,kAXPositionAttribute as CFString,p) }
        if resize, let s = AXValueCreate(.cgSize,&size) { _ = AXUIElementSetAttributeValue(node,kAXSizeAttribute as CFString,s) }
    }
    static func raise(_ row: WindowItem) -> Bool { isFocused(row) || bringForward(row,delay:false) == nil }
    private static func applyFrame(_ node: AXUIElement, target: CGRect) -> CGRect? {
        let start = frame(node)
        var origin = target.origin, size = target.size
        guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { return nil }
        func move() { _ = AXUIElementSetAttributeValue(node, kAXPositionAttribute as CFString, p) }
        func resize() { _ = AXUIElementSetAttributeValue(node, kAXSizeAttribute as CFString, s) }
        // A first resize fits the source display. Retry after moving onto a larger display.
        resize()
        move()
        resize()
        move()
        guard let actual = settled(node,target,from:start) else { return nil }
        if close(actual,target) { return actual }
        // Some apps defer resizing while the previous live resize finishes.
        resize()
        move()
        return settled(node,target,from:start) ?? actual
    }
    /// An app answered a size step with a size of its own. The position was meant for the size that was asked,
    /// so move the window to where its own size keeps the same sides or centre.
    static func keepAnchor(_ node: AXUIElement, after: CGRect, target: CGRect, basis: CGRect) -> CGRect {
        let kept = Display.anchored(after.size,target:target,basis:basis)
        guard abs(kept.minX-after.minX) >= 1 || abs(kept.minY-after.minY) >= 1 else { return after }
        return setFrame(node,target:kept) ?? after
    }
    static func close(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX-rhs.minX)<3 && abs(lhs.minY-rhs.minY)<3 && abs(lhs.width-rhs.width)<3 && abs(lhs.height-rhs.height)<3
    }
    /// A window meant for the middle that did not take the size: it goes to the middle with the size it has,
    /// instead of resting where the corner of the larger frame would have been.
    static func keepMiddle(_ node: AXUIElement, after: CGRect, target: CGRect, screens: [Display]) -> CGRect {
        let middle = Display.fit(after.size,around:CGPoint(x:target.midX,y:target.midY),
                                 in:Display.best(for:target,in:screens)?.work ?? target)
        return close(after,middle) ? after : setFrame(node,target:middle) ?? after
    }
    /// `still` leaves the order of the windows alone: only `lead` comes forward, and only if it is not in front.
    /// That is for windows already in view, where raising each one would flash through all of their apps.
    static func perform(_ actions: [Placement], focusOnly: Bool, screens: [Display], exchange: Bool = false,
                        quiet: Bool = false, tab: AXUIElement? = nil, still: Bool = false, lead: UUID? = nil) -> ActionReport {
        dispatchPrecondition(condition: .notOnQueue(.main))
        var report = ActionReport()
        guard permitted else { report.errors.append("창을 움직일 권한이 없습니다"); return report }
        if exchange {
            // Validate both ends before the first write. The preview may have used a cached frame.
            guard actions.count == 2, actions.allSatisfy({ action in
                guard let node = action.window.ax, let live = frame(node) else { return false }
                return close(live,action.window.bounds) && (value(node,"AXFullScreen") as? Bool) != true
            }) else { report.errors.append("창 상태 변경으로 맞바꾸기 취소"); return report }
        }
        // Before anything moves, so the window comes forward already showing the tab.
        switch tab.map(press) ?? .success {
        case .success, .cannotComplete: break // A busy browser may still follow after a late answer.
        case .invalidUIElement: report.errors.append("탭이 닫혔습니다"); return report
        default: report.errors.append("탭으로 전환하지 못했습니다")
        }
        // Raise the first item last so it ends up focused after a group layout.
        for action in actions.reversed() {
            let row = action.window, label = row.app + " · "
            guard let node = row.ax else { continue }
            if quiet {
                guard DispatchQueue.main.sync(execute: { Display.connected == screens }) else {
                    report.errors.append("모니터 구성 변경으로 자동 배치 중단")
                    break
                }
                guard row.canAutoPlace, let app = NSRunningApplication(processIdentifier:row.pid),
                      !app.isTerminated, !app.isHidden, (value(node,kAXMinimizedAttribute) as? Bool) != true else { continue }
            } else if still ? row.id == lead && !isFocused(row) : actions.count != 1 || !isFocused(row) {
                if let error = bringForward(row, delay: !focusOnly) { report.errors.append(label+error); continue }
            }
            guard !focusOnly else { continue }
            if (value(node, "AXFullScreen") as? Bool) == true {
                report.errors.append(label+"전체 화면을 먼저 종료하세요")
                continue
            }
            guard let before = frame(node) else { report.errors.append(label+"위치를 읽을 수 없습니다"); continue }
            if quiet && !close(before,row.bounds) { continue }
            let target = action.target
            guard !close(before, target) else { report.landed[row.id] = before; continue }
            report.previous.insert(Placement(window: row, target: before), at: 0)
            guard var after = setFrame(node, target: target) else { report.errors.append(label+"배치를 확인할 수 없습니다"); continue }
            if let basis = action.basis, !close(after,target) { after = keepAnchor(node,after:after,target:target,basis:basis) }
            else if action.centered, !close(after,target) { after = keepMiddle(node,after:after,target:target,screens:screens) }
            report.landed[row.id] = after
            if close(before, after) {
                report.errors.append(label+(action.basis != nil ? "이 창은 크기를 더 바꿀 수 없습니다"
                                           : action.centered ? "이 창은 크기를 바꿀 수 없습니다" : "이 창은 배치를 변경할 수 없습니다"))
                report.previous.removeFirst()
            }
            else if !close(after, target) {
                // Fixed minimum window sizes can otherwise push a right or bottom tile off screen.
                if let screen = Display.best(for: target, in: screens), screen.work.contains(target),
                   !screen.work.contains(after) {
                    let fixed = Display.fit(after.size, around: CGPoint(x:target.midX,y:target.midY), in: screen.work)
                    report.landed[row.id] = setFrame(node, target: fixed) ?? after
                }
                report.adjusted += 1
            }
        }
        if exchange && (!report.errors.isEmpty || report.adjusted != 0) {
            // A fixed-size or closed window must not leave the other window stranded.
            report.previous = report.previous.filter { prior in
                guard let node = prior.window.ax, let restored = setFrame(node,target:prior.target) else { return true }
                return !close(restored,prior.target)
            }
            let message = report.previous.isEmpty ? "맞바꾸기 실패 · 배치 취소" : "일부 창 복원 실패 · 창 목록에서 ⌘Z로 다시 시도하세요"
            report.errors.insert(message,at:0)
        }
        return report
    }
}
