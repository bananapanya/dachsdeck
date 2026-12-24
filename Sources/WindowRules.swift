import AppKit
import ApplicationServices

struct AppRule: Codable, Equatable, Identifiable {
    let id: String
    var name: String
    var excluded = false
    var tile: Tile?
    var displayKey: String?
    var displayName: String?

    var configured: Bool { excluded || tile != nil }
    func destination(for row: WindowItem, screens: [Display]) -> Display? {
        if let displayKey {
            let matches = screens.filter { $0.key == displayKey }
            return matches.count == 1 ? matches[0] : nil
        }
        return row.screen(screens) ?? screens.first
    }
}

struct WindowRules: Equatable, Codable {
    var reconnect = false
    var apps = [String:AppRule]()
    mutating func save(_ rule: AppRule) {
        apps[rule.id] = rule.configured ? rule : nil
    }
}
extension AppRule {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(id:try c.decode(String.self,forKey:.id),name:try c.decode(String.self,forKey:.name))
        excluded = c.value(.excluded,or:false)
        tile = c.optional(.tile)
        displayKey = c.optional(.displayKey)
        displayName = c.optional(.displayName)
    }
}
extension WindowRules {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        reconnect = c.value(.reconnect,or:reconnect)
        // Drop only the rules that cannot be read.
        if let raw = c.optional(.apps) as [String:Lenient<AppRule>]? {
            apps = raw.compactMapValues(\.value)
        }
    }
}

// Tracks live windows only. Reconnection positions and launch PIDs are never persisted.
struct WindowAutomation {
    private struct Position {
        var screen: Display
        var frame: CGRect
        var pid: pid_t
        var ax: AXUIElement?
        var deadline: Date?
    }
    private struct Launch {
        let bundle: String
        let deadline: Date
        /// Set when the user opened the app straight into a position.
        var rule: AppRule?
    }
    private var positions = [UUID:Position]()
    private var away = [UUID:Position]()
    private var launches = [pid_t:Launch]()
    private var settleUntil = Date.distantPast
    private var lastSample = Date.distantPast

    mutating func launched(_ pid: pid_t, bundle: String, rules:WindowRules, now:Date = Date()) {
        guard rules.apps[bundle]?.tile != nil, launches[pid]?.rule == nil else { return }
        launches[pid] = Launch(bundle:bundle,deadline:now.addingTimeInterval(30))
    }
    mutating func expect(_ pid: pid_t, rule:AppRule, now:Date = Date()) {
        launches[pid] = Launch(bundle:rule.id,deadline:now.addingTimeInterval(20),rule:rule)
    }
    func awaiting(_ pid: pid_t) -> Bool { launches[pid] != nil }
    mutating func terminated(_ pid: pid_t) {
        launches[pid] = nil
        positions = positions.filter { $0.value.pid != pid }
        away = away.filter { $0.value.pid != pid }
    }
    mutating func rulesChanged(_ rules:WindowRules) {
        if !rules.reconnect { positions.removeAll(); away.removeAll() }
        launches = launches.filter { $0.value.rule != nil || rules.apps[$0.value.bundle]?.tile != nil }
        lastSample = .distantPast
    }
    mutating func displaysChanged(_ screens:[Display], now:Date = Date()) {
        let present = Set(screens.map(\.key))
        for (id,position) in positions where !present.contains(position.screen.key) {
            away[id] = position
            positions[id] = nil
        }
        // Let the window server finish relocating windows after the display change.
        settleUntil = now.addingTimeInterval(1.2)
        for (id,position) in away {
            away[id]?.deadline = present.contains(position.screen.key) ? now.addingTimeInterval(20) : nil
        }
    }
    /// `idle` is how long ago the Mac was last touched. Windows stay where they are while nobody moves them,
    /// so the places taken after the last touch still hold and the apps are left to rest.
    func needsScan(rules:WindowRules, now:Date = Date(), idle:TimeInterval = 0) -> Bool {
        if !launches.isEmpty || away.values.contains(where:{ $0.deadline != nil }) { return true }
        let age = now.timeIntervalSince(lastSample)
        return rules.reconnect && age >= 4 && idle < age
    }
    private func parkedID(_ row:WindowItem) -> UUID? {
        if away[row.id] != nil { return row.id }
        // A transiently omitted window can receive a fresh list ID after reconnection.
        guard !away.isEmpty, let node = row.ax else { return nil }
        return away.first { _, position in
            guard row.pid == position.pid, let saved = position.ax else { return false }
            return CFEqual(node,saved)
        }?.key
    }

    mutating func plan(rows:[WindowItem], screens:[Display], rules:WindowRules, gap:CGFloat,
                       background:Bool, now:Date = Date()) -> [Placement] {
        guard !screens.isEmpty, now >= settleUntil else { return [] }
        lastSample = now
        var result = [Placement]()
        var handled = Set<pid_t>()
        launches = launches.filter { $0.value.deadline >= now }
        if rules.reconnect {
            away = away.filter { ($0.value.deadline ?? .distantFuture) >= now }
            var next = [UUID:Position]()
            for row in rows where row.canAutoPlace {
                if let id = parkedID(row), let old = away[id] {
                    guard background, old.pid == row.pid, old.deadline != nil else { continue }
                    let matches = screens.filter { $0.key == old.screen.key }
                    guard matches.count == 1 else { continue }
                    let target = matches[0].transfer(old.frame,from:old.screen)
                    away[id] = nil
                    handled.insert(row.pid)
                    if target != row.bounds { result.append(Placement(window:row,target:target)) }
                    continue
                }
                guard let screen = row.screen(screens) else { continue }
                next[row.id] = Position(screen:screen,frame:row.bounds,pid:row.pid,ax:row.ax)
            }
            positions = next
        }
        if background {
            for (pid,launch) in launches {
                if handled.contains(pid) { launches[pid] = nil; continue }
                guard let rule = launch.rule ?? rules.apps[launch.bundle], let tile = rule.tile else { launches[pid] = nil; continue }
                let candidates = rows.filter { $0.pid == pid && $0.bundleID == launch.bundle && $0.canAutoPlace }
                guard let row = candidates.first(where:{ $0.main }) ?? candidates.first,
                      let screen = rule.destination(for:row,screens:screens) else { continue }
                let frame = tile.frame(in:screen.work,current:row.bounds,gap:gap)
                launches[pid] = nil
                if frame != row.bounds { result.append(Placement(window:row,target:frame)) }
            }
        }
        return result
    }
}
