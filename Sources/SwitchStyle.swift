import AppKit
import Carbon.HIToolbox

enum SwitchStyle:String, Codable, CaseIterable {
    case overview = "한눈에", aero = "에어로", strip = "필름", single = "한 창", icons = "아이콘", list = "목록", classic = "배치 패널"
    // Keep the Codable names stable for saved preferences and settings files.
    var label:String {
        switch self {
        case .overview: return "격자"
        case .aero: return "겹쳐 보기"
        case .strip: return "가로 배열"
        case .single: return "한 창씩"
        case .classic: return "목록과 배치"
        default: return rawValue
        }
    }
    var symbol:String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .aero: return "square.stack.3d.up"
        case .strip: return "rectangle.split.3x1"
        case .single: return "macwindow"
        case .icons: return "app.dashed"
        case .list: return "list.bullet"
        case .classic: return "sidebar.right"
        }
    }
    var showsImages:Bool { self != .icons && self != .list && self != .classic }
    var fillsScreen:Bool { self == .aero || self == .single }
    static let cell = CGSize(width:232,height:182)
    static let margin = CGSize(width:30,height:68)
    func size(in area:CGSize,count:Int) -> CGSize {
        let n = CGFloat(max(count,1))
        switch self {
        case .overview:
            let columns = max(1,((area.width*0.94-Self.margin.width)/Self.cell.width).rounded(.down))
            let lines = max(1,((area.height*0.92-Self.margin.height)/Self.cell.height).rounded(.down))
            var across = min(columns,max(2,(n*1.5).squareRoot().rounded(.up)))
            while across < columns && (n/across).rounded(.up) > lines { across += 1 }
            let down = min(lines,(n/across).rounded(.up))
            return CGSize(width:across*Self.cell.width+Self.margin.width,height:down*Self.cell.height+Self.margin.height)
        case .list: return CGSize(width:min(570,area.width),height:min(area.height,min(11,n)*49 + 72))
        case .icons: return CGSize(width:min(max(1,area.width-20),max(470,min(n,13)*89+48)),height:min(158,area.height))
        case .strip: return CGSize(width:min(max(1,area.width-20),max(510,min(n,7)*235+42)),height:min(area.height,280))
        case .classic: return CGSize(width:RootView.width,height:RootView.height)
        default: return area
        }
    }
}

enum GroupMode:String, Codable, CaseIterable {
    case windows = "모두 펼치기", apps = "앱별로 묶기"
}

extension DeckModel {
    var style:SwitchStyle { options.style ?? .overview }
    var useStage:Bool { page == .deck && hold && style != .classic }
    var groupMode:GroupMode { options.grouping ?? .windows }
    var capturesEnabled:Bool { options.previews ?? true }

    func selectStyle(_ style:SwitchStyle) {
        configure(\.style,style)
        syncPanel()
    }
    func changeStyle() {
        let all = SwitchStyle.allCases
        let i = all.firstIndex(of:style) ?? 0
        selectStyle(all[(i+1) % all.count])
    }
    func setGrouping(_ mode:GroupMode) {
        let row = current
        expandedApps = []
        configure(\.grouping,mode)
        if let row, !filtered.contains(where:{ $0.id == row.id }) {
            selected = filtered.first(where:{ $0.pid == row.pid })?.id ?? filtered.first?.id
        }
        syncPanel()
    }
    func groupRows(_ items:[WindowItem]) -> [WindowItem] {
        guard hold, groupMode == .apps, quick?.scope != .same else { return items }
        var visible = [pid_t:WindowItem]()
        for row in items where visible[row.pid] == nil && !row.recoverable(screens) {
            visible[row.pid] = row
        }
        // Preserve the highlighted member when sorting or collapsing a stack.
        if let current, items.contains(where:{ $0.id == current.id }) { visible[current.pid] = current }
        var seen = Set<pid_t>()
        return items.compactMap { row in
            if expandedApps.contains(row.pid) { return row }
            return seen.insert(row.pid).inserted ? visible[row.pid] ?? row : nil
        }
    }
    func switchGroup(_ row:WindowItem) -> [WindowItem] {
        guard groupMode == .apps, quick?.scope != .same else { return [] }
        return switchCandidates(rows).filter { $0.pid == row.pid }
    }
    func toggleGroup(_ row:WindowItem) {
        let members = switchGroup(row)
        guard members.count > 1 else { return }
        expandedApps.formSymmetricDifference([row.pid])
        selected = row.id
        syncPanel()
    }
    func clickSwitch(_ row:WindowItem) {
        guard hold, filtered.contains(where:{ $0.id == row.id }) else { return }
        if !expandedApps.contains(row.pid) && switchGroup(row).count > 1 {
            toggleGroup(row)
        } else {
            selected = row.id
            release()
        }
    }
    func focusSwitchWindow() {
        guard hold, let row = current else { return }
        hold = false
        toggleFocus([row],windows:rows)
    }
    func openSwitcherSettings() {
        selectSettings(.switcher)
    }
    func enableCapture() {
        guard !testing, !demo else { return }
        configure(\.previews,true)
        if CGPreflightScreenCaptureAccess() { captureAllowed = true; return }
        cancel()
        if !CGRequestScreenCaptureAccess(),
           let link = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(link)
        }
        captureAllowed = CGPreflightScreenCaptureAccess()
    }
    func openDesktopSettings() {
        guard !testing, !demo else { return }
        cancel()
        if let url = URL(string:"x-apple.systempreferences:com.apple.Desktop-Settings.extension") { NSWorkspace.shared.open(url) }
    }

    // Apply to the selected window group, or to one application's windows on this desktop.
    func manageGroup(_ row:WindowItem, collapse:Bool, appOnly:Bool = false) {
        guard !busy, access || demo else { return }
        let items = (!appOnly && multiple) ? group : rows.filter { $0.pid == row.pid }
        let targets = items.filter { !$0.full && !$0.remembered && !$0.hidden && $0.minimized != collapse }
        guard !targets.isEmpty else { feedback(collapse ? "접을 창 없음" : "펼칠 창 없음"); return }
        hold = false
        if demo {
            for i in rows.indices where targets.contains(where:{ $0.id == rows[i].id }) { rows[i].minimized = collapse }
            return
        }
        busy = true
        close()
        worker.async { [weak self] in
            let total = targets.filter { WindowBridge.minimize($0,to:collapse) }.count
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                if total != targets.count { self.toast("\(total)/\(targets.count)개 창 변경") }
                self.refresh(background:!self.panelVisible())
            }
        }
    }
}
