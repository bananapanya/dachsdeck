import AppKit
import ApplicationServices

struct BrowserTab {
    var id = UUID()
    let window: UUID
    let node: AXUIElement?
    let title: String
    /// The tab its window shows now. The window's own row already covers it.
    let current: Bool

    /// Everything but the name and the tab itself comes from the window that holds it.
    func row(in window: WindowItem) -> WindowItem {
        var row = window
        row.id = id
        row.title = title
        row.untitled = false
        row.tab = self
        return row
    }
}

/// Finds the tab strip in a window. Browsers nest it differently but all mark each tab the same way.
enum TabStrip {
    struct Element<Node> {
        var isTab = false
        var title = ""
        var current = false
        var children = [Node]()
    }
    /// Goes level by level until tabs turn up, then stays inside their strip, where groups may hold more of them.
    /// `read` gives nothing for an element that did not answer. The result is then incomplete.
    static func tabs<Node>(in window: Node, limit: Int = 1500, expired: () -> Bool = { false },
                           read: (Node) -> Element<Node>?) -> (tabs:[(node:Node,title:String,current:Bool)],complete:Bool) {
        // Each entry holds the children of one parent, so a strip is known by the tabs in it.
        var level = [[window]], inside = false, complete = true, seen = 0
        var found = [(node:Node,title:String,current:Bool)]()
        while !level.isEmpty {
            var strips = [[Node]](), others = [[Node]]()
            for family in level {
                var below = [[Node]](), strip = inside
                for node in family {
                    seen += 1
                    guard seen <= limit else { return (found,complete) }
                    guard !expired() else { return (found,false) }
                    guard let element = read(node) else { complete = false; continue }
                    guard element.isTab else { if !element.children.isEmpty { below.append(element.children) }; continue }
                    strip = true
                    let title = name(element.title)
                    if !title.isEmpty { found.append((node,title,element.current)) }
                }
                if strip { strips += below } else { others += below }
            }
            inside = inside || !found.isEmpty || !strips.isEmpty
            level = inside ? strips : others
        }
        return (found,complete)
    }
    /// Chromium adds notes to a tab's name. Those on memory and unnamed groups would make a word such as "사용" match nearly every tab.
    static func name(_ title: String) -> String {
        let size = #"[\d.,]+\s?[KMGT]?B"#
        let notes = "(메모리 사용량( 많음)?|(High m|M)emory usage) - \(size)|\(size) (확보됨|freed up)|비활성 탭|Inactive tab|이름이 지정되지 않은 그룹에 속함|Part of unnamed group"
        return title.replacingOccurrences(of:"( - (\(notes)))+$",with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

extension WindowBridge {
    /// Apps that can open web links, instead of a fixed list of browsers.
    static func browsers() -> Set<String> {
        guard let link = URL(string:"https://example.com") else { return [] }
        return Set(NSWorkspace.shared.urlsForApplications(toOpen:link).compactMap { Bundle(url:$0)?.bundleIdentifier })
    }
    /// A tab keeps its ID while the same element is found again, so the selection survives a refresh.
    static func tabs(_ windows: [WindowItem], known: [BrowserTab]) -> (tabs:[BrowserTab],complete:Bool) {
        let names = browsers()
        let apps = Array(Dictionary(grouping:windows.filter { $0.bundleID.map(names.contains) == true },by:\.pid).values)
        let lock = NSLock()
        var found = [UUID:[BrowserTab]](), complete = true
        // One browser that does not answer must not hold back the others.
        DispatchQueue.concurrentPerform(iterations:apps.count) { i in
            let end = ProcessInfo.processInfo.systemUptime + 1
            for window in apps[i] {
                let read = tabs(in:window,known:known,expired:{ ProcessInfo.processInfo.systemUptime > end })
                lock.lock()
                found[window.id] = read.tabs
                complete = complete && read.complete
                lock.unlock()
            }
        }
        return (windows.flatMap { found[$0.id] ?? [] },complete)
    }
    static func tabs(in window: WindowItem, known: [BrowserTab] = [], expired: () -> Bool = { false }) -> (tabs:[BrowserTab],complete:Bool) {
        guard let node = window.ax else { return ([],true) }
        let past = known.filter { $0.window == window.id }
        let ids = Dictionary(past.compactMap { tab in tab.node.map { ($0,tab.id) } },uniquingKeysWith:{ first,_ in first })
        // Two parents may list the same tab.
        var seen = Set<AXUIElement>()
        let read = TabStrip.tabs(in:node,expired:expired,read:element)
        var tabs = read.tabs.filter { seen.insert($0.node).inserted }.map {
            BrowserTab(id:ids[$0.node] ?? UUID(),window:window.id,node:$0.node,title:$0.title,current:$0.current)
        }
        // A busy browser may answer only in part. Keep what was listed instead of pulling it from under the selection.
        if !read.complete { tabs += past.filter { $0.node.map(seen.contains) == false } }
        return (tabs,read.complete)
    }
    /// Never holds a tab strip. A web page above all: it may have thousands of elements, and its own tabs look the same.
    private static let leaves: Set<String> = ["AXWebArea",kAXOutlineRole,kAXTableRole,kAXButtonRole,kAXPopUpButtonRole,kAXMenuButtonRole,
                                              kAXCheckBoxRole,kAXStaticTextRole,kAXTextFieldRole,kAXTextAreaRole,kAXImageRole]
    /// Nothing when the browser did not answer in time. Any other failure only means that there is no tab here.
    private static func element(_ node: AXUIElement) -> TabStrip.Element<AXUIElement>? {
        AXUIElementSetMessagingTimeout(node,0.2)
        var status = AXError.success
        let none = { status == .cannotComplete ? nil : TabStrip.Element<AXUIElement>() }
        guard let kind = props(node,[kAXRoleAttribute,kAXSubroleAttribute],&status), let role = kind[0] as? String else { return none() }
        if kind[1] as? String == "AXTabButton" {
            guard let a = props(node,[kAXTitleAttribute,kAXDescriptionAttribute,kAXValueAttribute,kAXSelectedAttribute],&status) else { return none() }
            let title = a[0] as? String ?? ""
            return .init(isTab:true,title:title.isEmpty ? a[1] as? String ?? "" : title,
                         current:a[2...].contains { ($0 as? NSNumber)?.boolValue == true })
        }
        guard !leaves.contains(role), let children = props(node,[kAXChildrenAttribute],&status)?[0] as? [AXUIElement] else { return none() }
        return .init(children:children)
    }
    /// Works on a window behind others too, so it can come forward already showing the tab.
    static func press(_ tab: AXUIElement) -> AXError {
        AXUIElementSetMessagingTimeout(tab,0.55)
        return AXUIElementPerformAction(tab,kAXPressAction as CFString)
    }
}
