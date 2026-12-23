import AppKit
import Carbon.HIToolbox
import ApplicationServices

final class TestWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Announces itself the way a browser announces a tab.
final class TestTab: NSView {
    let name: String
    init(_ name: String) { self.name = name; super.init(frame:NSRect(x:0,y:0,width:80,height:20)) }
    required init?(coder: NSCoder) { nil }
    private var strip: TestGroup? { superview as? TestGroup }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .radioButton }
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { NSAccessibility.Subrole(rawValue:"AXTabButton") }
    override func accessibilityTitle() -> String? { name }
    override func accessibilityValue() -> Any? { strip?.shown === self ? 1 : 0 }
    override func accessibilityPerformPress() -> Bool { strip?.shown = self; return true }
}
final class TestGroup: NSView {
    let role: NSAccessibility.Role
    weak var shown: TestTab?
    init(_ role: NSAccessibility.Role, _ parts: [NSView]) {
        self.role = role
        super.init(frame:NSRect(x:0,y:0,width:300,height:40))
        for part in parts { addSubview(part) }
    }
    required init?(coder: NSCoder) { nil }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { role }
    /// Parts of another group, listed here a second time.
    var repeated = [NSView]()
    override func accessibilityChildren() -> [Any]? { subviews + repeated }
}

// Test real AX calls on this test program's own windows. No third-party windows or TCC changes.
@main
struct LocalAX {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let target = TestWindow(contentRect:NSRect(x:120,y:120,width:480,height:275),
                              styleMask:[.titled,.resizable,.miniaturizable],backing:.buffered,defer:false)
        target.title = "DachsDeck AX 테스트"
        target.ignoresMouseEvents = true
        target.alphaValue = 0
        target.animationBehavior = .none
        target.orderBack(nil)
        let info = AppInfo(pid:getpid(),name:"LocalAX",icon:nil,hidden:false,bundleID:"test.LocalAX")
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) {
            let rows = WindowBridge.windows(info,old:[])
            guard let row = rows.first(where:{ $0.title == target.title }), let node = row.ax else {
                print("FAIL: could not read local AX window. Count = \(rows.count)"); exit(1)
            }
            let before = row.bounds
            let goal = CGRect(x:before.minX+10, y:before.minY-28, width:before.width+20, height:before.height+16)
            let next = WindowBridge.windows(info,old:rows)
            precondition(next.first?.id == row.id)
            print("AX window read, stable ID: OK")
            checkTabs(target,row)
            _ = WindowBridge.setFrame(node,target:goal)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.35) {
                let after = WindowBridge.frame(node)
                guard let after, abs(after.width-goal.width) < 3, abs(after.height-goal.height) < 3,
                      abs(after.minX-goal.minX) < 3, abs(after.minY-goal.minY) < 3 else {
                    print("FAIL: move/resize",before,goal,after as Any); exit(2)
                }
                print("AX position + size: OK")
                let dragged = after.offsetBy(dx:-6,dy:9)
                WindowBridge.nudge(node,to:dragged,resize:false)
                guard let now = WindowBridge.frame(node), WindowBridge.close(now,dragged) else { print("FAIL: drag step"); exit(2) }
                print("AX drag step: OK")
                guard WindowBridge.minimize(row,to:true) else { print("FAIL: minimize");exit(3) }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.55) {
                    let mini = WindowBridge.windows(info,old:next)
                    guard mini.first?.minimized == true, WindowBridge.minimize(row,to:false) else {
                        print("FAIL: minimized window lookup"); exit(4)
                    }
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
                        guard !target.isMiniaturized, WindowBridge.windows(info,old:mini).first?.minimized == false else {
                            print("FAIL: restore"); exit(5)
                        }
                        print("AX minimized window lookup + restore: OK")
                        checkPair(info,target)
                    }
                }
            }
        }
        app.run()
    }

    static func checkTabs(_ window: NSWindow, _ row: WindowItem) {
        let tabs = ["첫 탭","둘째 탭 - 메모리 사용량 - 16.0MB","셋째 탭"].map(TestTab.init)
        let strip = TestGroup(.tabGroup,tabs), page = TestGroup(NSAccessibility.Role(rawValue:"AXWebArea"),[TestTab("웹 페이지의 단추")])
        strip.shown = tabs[0]
        let plain = window.contentView
        let toolbar = TestGroup(.toolbar,[]), deeper = TestGroup(.group,[TestGroup(.group,[TestTab("페이지 안의 탭")])])
        toolbar.repeated = [tabs[2],tabs[0]]
        window.contentView = TestGroup(.group,[strip,page,deeper,toolbar])
        func read(_ known: [BrowserTab] = []) -> [BrowserTab] {
            let result = WindowBridge.tabs(in:row,known:known)
            guard result.complete else { print("FAIL: tabs not read to the end"); exit(24) }
            return result.tabs
        }
        let first = read()
        // The toolbar lists two of them again. What lies deeper than the tabs belongs to the page.
        guard first.map(\.title) == ["첫 탭","둘째 탭","셋째 탭"], first.map(\.current) == [true,false,false],
              first.allSatisfy({ $0.window == row.id }) else { print("FAIL: tabs read as",first.map(\.title),first.map(\.current)); exit(20) }
        guard let node = first[1].node, WindowBridge.press(node) == .success, strip.shown === tabs[1] else { print("FAIL: press a tab"); exit(21) }
        let next = read(first)
        guard next.map(\.id) == first.map(\.id), next.map(\.current) == [false,true,false] else { print("FAIL: tabs after switching"); exit(22) }
        let unread = WindowBridge.tabs(in:row,known:next,expired:{ true })
        guard !unread.complete, unread.tabs.map(\.id) == next.map(\.id) else { print("FAIL: tabs of a slow browser"); exit(25) }
        window.contentView = plain
        guard read().isEmpty, WindowBridge.press(node) != .success else { print("FAIL: closed tabs"); exit(23) }
        print("AX tabs read, switch, stable ID, slow browser, closed tab: OK")
    }

    static func checkPair(_ info: AppInfo, _ first: NSWindow) {
        let second = TestWindow(contentRect:NSRect(x:160,y:180,width:420,height:240),
                              styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
        second.isReleasedWhenClosed = false
        second.title = "DachsDeck AX 두 번째 창"
        second.ignoresMouseEvents = true
        second.alphaValue = 0
        second.animationBehavior = .none
        second.orderBack(nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) {
            let windows = WindowBridge.windows(info,old:[])
            let screens = Display.connected
            guard let origin = windows.first(where:{ $0.title == first.title }),
                  let selected = windows.first(where:{ $0.title == second.title }),
                  let source = origin.screen(screens) else {
                print("FAIL: paired windows missing"); exit(6)
            }
            let destination = screens.first { $0.id != source.id } ?? source
            var plan = QuickSwitch(origin:origin.id,monitor:destination.id)
            plan.arrow(kVK_RightArrow,paired:true)
            plan.arrow(kVK_RightArrow,paired:true)
            let moves = plan.placements(selected,partner:origin,screen:destination,screens:screens,gap:8)
            guard moves.count == 2, moves[0].target.minX - moves[1].target.maxX == 8,
                  moves[0].target.width > moves[1].target.width else {
                print("FAIL: unexpected paired layout"); exit(7)
            }
            func apply(_ moves:[Placement], restore:Bool = false) {
                for move in moves {
                    let goal = restore ? move.window.bounds : move.target
                    guard let node = move.window.ax else { print("FAIL: no AX window"); exit(8) }
                    let measured = WindowBridge.setFrame(node,target:goal)
                    guard let actual = measured,
                          abs(actual.minX-goal.minX)<3, abs(actual.minY-goal.minY)<3,
                          abs(actual.width-goal.width)<3, abs(actual.height-goal.height)<3 else {
                        print("FAIL: AX placement", move.window.title, "from",move.window.bounds,"target",goal,"actual", measured as Any,"restoring",restore); exit(8)
                    }
                }
            }
            // The target app is this test process. Yield the main thread between live resizes.
            Task { @MainActor in
                func settle() async { try? await Task.sleep(nanoseconds:350_000_000) }
                if ProcessInfo.processInfo.environment["VERIFY_PREVIEW"] == "1" {
                    if CGPreflightScreenCaptureAccess() {
                        // Only the test process's own window, no authorization prompt or image file.
                        precondition(origin.pid == getpid())
                        first.alphaValue = 0.04
                        await settle()
                        let cache = WindowShots()
                        await cache.load([origin],enabled:true)
                        first.alphaValue = 0
                        guard let image = cache.images[origin.id], image.width > 1, image.height > 1,
                              max(image.width,image.height) <= 960 else { print("FAIL: test window snapshot"); exit(19) }
                        cache.reset()
                        precondition(cache.images.isEmpty)
                        print("ScreenCaptureKit own window and cleanup: OK")
                    } else { print("SKIP: test process has no existing screen capture permission") }
                }
                apply(moves)
                await settle()
                let laidOut = WindowBridge.windows(info,old:windows)
                guard let left = laidOut.first(where: { $0.id == origin.id }),
                      let right = laidOut.first(where: { $0.id == selected.id }),
                      let leftNode = left.ax, let rightNode = right.ax else { exit(9) }
                guard let linked = LinkedPair(moves) else { exit(14) }
                var dragged = left.bounds
                dragged.size.width += 45
                _ = WindowBridge.setFrame(leftNode,target:dragged)
                await settle()
                guard let liveLeft = WindowBridge.frame(leftNode),
                      let liveRight = WindowBridge.frame(rightNode),
                      let paired = linked.adjusted(liveLeft,liveRight) else { exit(15) }
                if WindowBridge.permitted {
                    guard let next = linked.sample(), next.second.target == paired.target else {
                        print("FAIL: real linked window sample"); exit(19)
                    }
                } else { apply([paired]) }
                await settle()
                guard let resized = WindowBridge.frame(rightNode),
                      abs(resized.minX - liveLeft.maxX - 8) < 3, abs(resized.maxX - right.bounds.maxX) < 3 else {
                    print("FAIL: linked edge adjustment"); exit(16)
                }
                print("AX linked resize, fixed outer edge and 8pt gap: OK")
                apply(moves)
                await settle()
                let swap = Placement.exchange(left,right,screens:screens)
                guard swap.count == 2 else { exit(10) }
                apply(swap)
                await settle()
                guard WindowBridge.frame(leftNode) == right.bounds, WindowBridge.frame(rightNode) == left.bounds else {
                    print("FAIL: swapped AX positions"); exit(11)
                }
                print("AX exchange positions and sizes: OK")
                apply(moves,restore:true)
                await settle()
                if destination.id != source.id {
                    var automation = WindowAutomation()
                    let config = WindowRules(reconnect:true), now = Date()
                    _ = automation.plan(rows:laidOut,screens:screens,rules:config,gap:8,background:true,now:now)
                    automation.displaysChanged([source],now:now)
                    automation.displaysChanged(screens,now:now.addingTimeInterval(2))
                    let current = WindowBridge.windows(info,old:laidOut)
                    let reconnect = automation.plan(rows:current,screens:screens,rules:config,gap:8,
                                                    background:true,now:now.addingTimeInterval(4))
                    guard reconnect.count == 2 else { print("FAIL: missing reconnect actions"); exit(12) }
                    apply(reconnect)
                    await settle()
                    apply(moves,restore:true)
                    await settle()
                    print("Simulated display reconnect, real AX restore: OK")
                }
                var launch = WindowAutomation()
                var rules = WindowRules()
                let bundle = "test.LocalAX"
                rules.save(AppRule(id:bundle,name:"LocalAX",tile:.right,displayKey:source.key))
                launch.launched(info.pid,bundle:bundle,rules:rules)
                let live = WindowBridge.windows(info,old:windows)
                let onLaunch = launch.plan(rows:live,screens:screens,rules:rules,gap:8,background:true)
                guard onLaunch.count == 1 else { print("FAIL: launch rule count"); exit(13) }
                apply(onLaunch)
                await settle()
                apply(onLaunch,restore:true)
                await settle()
                print("Simulated app launch, real AX placement: OK")
                print("AX two windows, 1:2 split, 8pt gap, restore: OK (cross-display: \(destination.id != source.id))")
                // A size step on a window that will not take the size: it stays instead of sliding along.
                let rigid = TestWindow(contentRect:NSRect(x:300,y:300,width:320,height:200),styleMask:[.titled],backing:.buffered,defer:false)
                rigid.title = "DachsDeck AX 고정 크기 창"
                rigid.ignoresMouseEvents = true
                rigid.alphaValue = 0
                rigid.animationBehavior = .none
                rigid.orderBack(nil)
                await settle()
                guard let fixed = WindowBridge.windows(info,old:[]).first(where:{ $0.title == rigid.title }), let fixedNode = fixed.ax,
                      let rest = WindowBridge.frame(fixedNode) else { print("FAIL: fixed-size window not read"); exit(26) }
                let larger = rest.insetBy(dx:-44,dy:-30)
                guard let moved = WindowBridge.setFrame(fixedNode,target:larger), moved.size == rest.size, moved.origin != rest.origin else {
                    print("FAIL: a fixed-size window was expected to move without resizing"); exit(27)
                }
                guard WindowBridge.keepAnchor(fixedNode,after:moved,target:larger,basis:rest) == rest, WindowBridge.frame(fixedNode) == rest else {
                    print("FAIL: fixed-size window did not return",rest,WindowBridge.frame(fixedNode) as Any); exit(28)
                }
                // Sent to the middle at a size it will not take, it rests in the middle at the size it has.
                if let work = Display.best(for:rest,in:screens)?.work {
                    let roomy = Tile.frame(Tile.center.unit,in:work,gap:0)
                    let middle = Display.fit(rest.size,around:CGPoint(x:work.midX,y:work.midY),in:work)
                    guard let off = WindowBridge.setFrame(fixedNode,target:roomy), off.size == rest.size, !WindowBridge.close(off,middle) else {
                        print("FAIL: a fixed-size window was expected to rest at the corner of the larger frame"); exit(31)
                    }
                    let landed = WindowBridge.keepMiddle(fixedNode,after:off,target:roomy,screens:screens)
                    guard WindowBridge.close(landed,middle), WindowBridge.frame(fixedNode).map({ WindowBridge.close($0,middle) }) == true else {
                        print("FAIL: fixed-size window not in the middle",middle,landed,WindowBridge.frame(fixedNode) as Any); exit(31)
                    }
                    print("AX centre at a size the window will not take, rests in the middle: OK")
                }
                rigid.orderOut(nil)
                // One that takes only part of the size keeps the side that rested on its place.
                second.maxSize = NSSize(width:second.frame.width+20,height:10000)
                guard let start = WindowBridge.frame(rightNode) else { exit(29) }
                let wider = CGRect(x:start.minX-60,y:start.minY,width:start.width+60,height:start.height)
                guard let partly = WindowBridge.setFrame(rightNode,target:wider), abs(partly.width-start.width-20) < 3 else {
                    print("FAIL: size limit not applied"); exit(29)
                }
                let held = WindowBridge.keepAnchor(rightNode,after:partly,target:wider,basis:start)
                guard abs(held.maxX-start.maxX) < 1, abs(held.width-start.width-20) < 3 else { print("FAIL: right side not kept",start,held); exit(30) }
                print("AX size step, fixed size stays and limited size keeps its side: OK")
                guard WindowBridge.requestClose(right) else { print("FAIL: AX close button"); exit(17) }
                await settle()
                guard !second.isVisible, first.isVisible else { print("FAIL: closed wrong window"); exit(18) }
                print("AX close only selected test window: OK")
                first.orderOut(nil)
                exit(0)
            }
        }
    }
}
