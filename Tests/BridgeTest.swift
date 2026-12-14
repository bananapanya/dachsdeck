import AppKit
import ApplicationServices

// Test real AX calls on this test program's own windows. No third-party windows or TCC changes.
@main
struct LocalAX {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let target = NSWindow(contentRect:NSRect(x:120,y:120,width:480,height:275),
                              styleMask:[.titled,.resizable,.miniaturizable],backing:.buffered,defer:false)
        target.title = "DachsDeck AX 테스트"
        target.alphaValue = 0
        target.animationBehavior = .none
        target.orderBack(nil)
        let info = AppInfo(pid:getpid(),name:"LocalAX",icon:nil,hidden:false)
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
            _ = WindowBridge.setFrame(node,target:goal)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.35) {
                let after = WindowBridge.frame(node)
                guard let after, abs(after.width-goal.width) < 3, abs(after.height-goal.height) < 3,
                      abs(after.minX-goal.minX) < 3, abs(after.minY-goal.minY) < 3 else {
                    print("FAIL: move/resize",before,goal,after as Any); exit(2)
                }
                print("AX position + size: OK")
                guard WindowBridge.flag(node,kAXMinimizedAttribute,true) else { print("FAIL: minimize");exit(3) }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.55) {
                    let mini = WindowBridge.windows(info,old:next)
                    guard mini.first?.minimized == true, WindowBridge.flag(node,kAXMinimizedAttribute,false) else {
                        print("FAIL: minimized window lookup"); exit(4)
                    }
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
                        guard !target.isMiniaturized, WindowBridge.windows(info,old:mini).first?.minimized == false else {
                            print("FAIL: restore"); exit(5)
                        }
                        print("AX minimized window lookup + restore: OK")
                        target.orderOut(nil)
                        exit(0)
                    }
                }
            }
        }
        app.run()
    }
}
