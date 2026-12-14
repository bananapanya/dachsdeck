import AppKit
import Carbon.HIToolbox

enum SwitchScope: String, CaseIterable {
    case all = "전체", visible = "보이는 창", same = "시작 앱", display = "현재 모니터"
}

// All intent stays local to this key hold. Only release() may run the preview.
struct QuickSwitch {
    var origin: UUID?
    var scope = SwitchScope.all
    var tile: Tile?
    var paired = false
    var swapping = false
    var hasLayout: Bool { swapping || tile != nil || monitor != nil }

    mutating func resetLayout() {
        tile = nil
        paired = false
        monitor = nil
        swapping = false
    }
    mutating func toggleSwap() {
        let next = !swapping
        resetLayout()
        swapping = next
    }
    var monitor: UInt32?
    var waiting = false

    mutating func arrow(_ key: Int, paired: Bool) {
        swapping = false
        let previous = self.paired == paired ? tile : nil
        self.paired = paired
        switch key {
        case kVK_LeftArrow: tile = previous == .left ? .wide : previous == .wide ? .one : .left
        case kVK_RightArrow: tile = previous == .right ? .wideRight : previous == .wideRight ? .three : .right
        case kVK_UpArrow: tile = paired ? .top : .fill
        case kVK_DownArrow: tile = paired ? .bottom : .center
        default: break
        }
    }

    var opposite: Tile? { paired ? tile?.opposite : nil }

    func placements(_ row: WindowItem, partner: WindowItem?, screen: Display, screens: [Display], gap: CGFloat) -> [Placement] {
        if swapping {
            guard let partner, partner.id == origin else { return [] }
            return Placement.exchange(row, partner, screens:screens)
        }
        guard tile != nil || monitor != nil else { return [] }
        func move(_ window: WindowItem, _ position: Tile?) -> Placement {
            let bounds = window.bounds.isEmpty ? screen.defaultRect : window.bounds
            let rect = position?.frame(in:screen.work,current:bounds,gap:gap)
                ?? screen.transfer(bounds,from:window.screen(screens))
            return Placement(window:window,target:rect)
        }
        let selected = move(row,tile)
        guard paired else { return [selected] }
        guard let partner, partner.id == origin, partner.id != row.id, let opposite else { return [] }
        return [selected,move(partner,opposite)]
    }
}

extension Placement {
    static func exchange(_ first: WindowItem, _ second: WindowItem, screens:[Display]) -> [Placement] {
        guard first.id != second.id, !first.full, !second.full,
              first.screen(screens) != nil, second.screen(screens) != nil,
              first.bounds != second.bounds else { return [] }
        return [Placement(window:first,target:second.bounds), Placement(window:second,target:first.bounds)]
    }
}

extension Tile {
    var opposite: Tile? {
        switch self {
        case .left: return .right
        case .right: return .left
        case .wide: return .three
        case .wideRight: return .one
        case .one: return .wideRight
        case .three: return .wide
        case .top: return .bottom
        case .bottom: return .top
        default: return nil
        }
    }

}
