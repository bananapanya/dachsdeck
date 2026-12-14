import AppKit
import ApplicationServices

// Only watch two windows explicitly tiled together. Work in one axis, transposing vertical pairs.
struct LinkedPair {
    let id = UUID()
    var first:Placement
    var second:Placement
    let vertical:Bool
    let gap:CGFloat
    init?(_ moves:[Placement]) {
        guard moves.count == 2, moves[0].window.id != moves[1].window.id else { return nil }
        let a = moves[0].target, b = moves[1].target
        if a.minY == b.minY && a.height == b.height { vertical = false }
        else if a.minX == b.minX && a.width == b.width { vertical = true }
        else { return nil }
        let before = vertical ? a.minY < b.minY : a.minX < b.minX
        first = moves[before ? 0 : 1]
        second = moves[before ? 1 : 0]
        gap = vertical ? second.target.minY-first.target.maxY : second.target.minX-first.target.maxX
        guard (0...16).contains(gap) else { return nil }
    }
    func aligned(_ r:CGRect) -> CGRect {
        vertical ? CGRect(x:r.minY,y:r.minX,width:r.height,height:r.width) : r
    }
    func adjusted(_ one:CGRect, _ two:CGRect) -> Placement? {
        let a = aligned(first.target), b = aligned(second.target)
        let x = aligned(one), y = aligned(two)
        let minimum:CGFloat = vertical ? 45 : 70
        // Reject translations, corner resizes and updates that no longer have one shared edge.
        if WindowBridge.close(y,b), !WindowBridge.close(x,a),
           abs(x.minX-a.minX) < 3, abs(x.minY-a.minY) < 3, abs(x.height-a.height) < 3,
           b.maxX-x.maxX-gap >= minimum {
            let rect = CGRect(x:x.maxX+gap,y:b.minY,width:b.maxX-x.maxX-gap,height:b.height)
            return Placement(window:second.window,target:aligned(rect))
        }
        if WindowBridge.close(x,a), !WindowBridge.close(y,b),
           abs(y.maxX-b.maxX) < 3, abs(y.minY-b.minY) < 3, abs(y.height-b.height) < 3,
           y.minX-gap-a.minX >= minimum {
            let rect = CGRect(x:a.minX,y:a.minY,width:y.minX-gap-a.minX,height:a.height)
            return Placement(window:first.window,target:aligned(rect))
        }
        return nil
    }
    func sample() -> LinkedPair? {
        guard WindowBridge.permitted, let left = first.window.ax, let right = second.window.ax,
              let a = WindowBridge.frame(left), let b = WindowBridge.frame(right) else { return nil }
        if WindowBridge.close(a,first.target) && WindowBridge.close(b,second.target) { return self }
        guard let move = adjusted(a,b), let node = move.window.ax,
              WindowBridge.canLink(left), WindowBridge.canLink(right),
              let actual = WindowBridge.setFrame(node,target:move.target),
              WindowBridge.close(actual,move.target) else { return nil }
        var copy = self
        copy.first.target = move.window.id == first.window.id ? actual : a
        copy.second.target = move.window.id == second.window.id ? actual : b
        return copy
    }
}
