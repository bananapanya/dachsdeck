import AppKit
import SwiftUI

private final class ShortcutHost: NSHostingView<ShortcutSheet> {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
}

// A new session belongs to each panel. Updating the menus preserves the query
// and input method, closing the panel discards them.
final class ShortcutSearchState: ObservableObject {
    enum Mode { case preview, typing, recording }
    @Published var query = ""
    @Published var mode: Mode = .preview
    var active: Bool { mode != .preview }
    weak var panel: ShortcutPanel?
    var close: () -> Void = {}

    func begin(_ mode:Mode) {
        self.mode = mode
        panel?.makeKeyAndOrderFront(nil)
        if mode == .recording { panel?.makeFirstResponder(nil) }
    }

    func capture(_ event:NSEvent) -> Bool {
        guard mode == .recording else { return false }
        if let keys = MenuShortcuts.recordedKeys(event) {
            query = keys
            mode = .typing
        }
        return true
    }
}

// The front app keeps keyboard focus until the user explicitly chooses search.
final class ShortcutPanel: NSPanel {
    let search: ShortcutSearchState
    override var canBecomeKey: Bool { search.active }
    override var canBecomeMain: Bool { false }
    private let host: NSHostingView<ShortcutSheet>

    init(area:CGRect, sheet:ShortcutSheet, theme:DeckTheme) {
        search = sheet.search
        host = ShortcutHost(rootView:sheet)
        host.sizingOptions = []
        let w = min(1680,round(area.width * 0.94)), h = min(1040,round(area.height * 0.92))
        let frame = CGRect(x:round(area.midX-w/2),y:round(area.midY-h/2),width:w,height:h)
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        search.panel = self
        title = "단축키 보기"
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        acceptsMouseMovedEvents = true
        hidesOnDeactivate = false
        level = .popUpMenu
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        appearance = theme.appearance
        contentView = host
        setFrame(frame,display:false)
    }

    func update(_ groups:[ShortcutGroup]) {
        host.rootView.groups = groups
    }
}

struct ShortcutSheet: View {
    let name: String
    let icon: NSImage?
    var groups: [ShortcutGroup]?
    @ObservedObject var search = ShortcutSearchState()
    var perform: (ShortcutItem) -> Void = { _ in }

    @LocalState private var selectedMenu:String?

    static func menuNames(_ groups:[ShortcutGroup]) -> [String] {
        var seen = Set<String>()
        return groups.map(\.menu).filter { seen.insert($0).inserted }
    }
    static func inMenu(_ menu:String?, _ groups:[ShortcutGroup]) -> [ShortcutGroup] {
        guard let menu else { return groups }
        return groups.filter { $0.menu == menu }
    }

    // Balance contiguous runs, keeping each top-level menu with its submenus.
    static func columns(_ groups:[ShortcutGroup], count:Int) -> [[ShortcutGroup]] {
        var menus = [[ShortcutGroup]]()
        for group in groups {
            if menus.last?.first?.menu != group.menu { menus.append([]) }
            menus[menus.count-1].append(group)
        }
        guard !menus.isEmpty else { return [] }
        let n = max(1,min(count,menus.count))
        let heights = menus.map { $0.reduce(0) { $0 + $1.items.count + 2 } }
        var remaining = heights.reduce(0,+)
        var result = [[ShortcutGroup]]()
        var index = 0
        for columnsLeft in (1...n).reversed() {
            var column = [ShortcutGroup]()
            var used = 0
            let goal = Double(remaining) / Double(columnsLeft)
            while index <= menus.count - columnsLeft {
                let next = used + heights[index]
                if used > 0 && columnsLeft > 1 && abs(Double(next)-goal) > abs(Double(used)-goal) { break }
                column += menus[index]
                used = next
                index += 1
            }
            remaining -= used
            result.append(column)
        }
        return result
    }

    private func navigation(_ menus:[String]) -> some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:5) {
                menuButton(nil)
                ForEach(menus,id:\.self) { menu in menuButton(menu) }
            }.padding(.horizontal,16)
        }.frame(height:44).background(Color.chrome)
            .overlay(alignment:.bottom) { Color.line.frame(height:1) }
    }
    private func menuButton(_ menu:String?) -> some View {
        let active = menu == selectedMenu
        return PadButton(menu ?? "전체",active:active,action:{ selectedMenu = menu }) {
            Text(menu ?? "전체").font(.system(size:13,weight:active ? .semibold : .regular))
                .lineLimit(1).padding(.horizontal,11).frame(height:28)
        }.accessibilityAddTraits(active ? .isSelected : [])
    }

    var body: some View {
        let filter = ShortcutSearch(search.query)
        let menus = Self.menuNames(groups ?? [])
        let app = groups.map { filter.filter(Self.inMenu(selectedMenu,$0)) }
        let mac = filter.filter(MacShortcuts.groups)
        return GeometryReader { geo in
            let macWidth = min(318,max(264,round(geo.size.width * 0.24)))
            let appWidth = geo.size.width - macWidth - 1
            let narrow = geo.size.width < 590
            let inline = appWidth >= 560
            VStack(spacing:0) {
                if !inline {
                    searchBar.padding(.horizontal,18).padding(.top,12)
                }
                if narrow {
                    ScrollView {
                        VStack(spacing:0) {
                            appHeader(app,inline:false)
                            if menus.count > 1 { navigation(menus) }
                            appMenus(app,width:geo.size.width)
                            macHeader(mac)
                            macMenus(mac)
                        }
                    }.id(search.query)
                } else {
                    HStack(spacing:0) {
                        VStack(spacing:0) {
                            appHeader(app,inline:inline)
                            if menus.count > 1 { navigation(menus) }
                            ScrollView { appMenus(app,width:appWidth) }.id(search.query).id(selectedMenu)
                        }.frame(width:appWidth)
                        Color.line.frame(width:1)
                        VStack(spacing:0) {
                            macHeader(mac)
                            ScrollView { macMenus(mac) }.id(search.query)
                        }.frame(width:macWidth).background(Color.chrome)
                    }
                }
                Color.line.frame(height:1)
                HStack(spacing:7) {
                    Label("클릭하여 실행",systemImage:"cursorarrow.click")
                    if geo.size.width > 760 {
                        if search.mode == .recording { Text("·  시스템 예약 키는 검색창에 직접 입력하세요") }
                        else if search.active { Text("·  ‘복사’ 또는 ‘cmd+c’처럼 입력하세요") }
                        else { Text("·  검색창 클릭 후 ⌘를 놓고 입력") }
                    }
                    Spacer()
                    if search.active {
                        Button(action:search.close) {
                            HStack(spacing:6) { KeyCap(text:"Esc"); Text("닫기") }
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).focusable(false)
                    } else {
                        KeyCap(text:"⌘")
                        Text("놓으면 닫기").lineLimit(1)
                    }
                }.font(.system(size:12)).foregroundStyle(Color.muted)
                    .padding(.horizontal,20).frame(height:40)
            }
        }
        .background(Color.paper)
        .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(Color.line))
    }

    private var searchBar: some View {
        HStack(spacing:8) {
            Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                .onTapGesture { search.begin(.typing) }
            if search.mode == .typing {
                ShortcutQueryField(search:search)
                if !search.query.isEmpty {
                    Button { search.query = "" } label: { Image(systemName:"xmark.circle.fill") }
                        .accessibilityLabel("검색어 지우기")
                }
            } else {
                Button { search.begin(.typing) } label: {
                    Text(search.mode == .recording ? "키 조합을 누르세요" : ShortcutQueryField.prompt)
                        .frame(maxWidth:.infinity,minHeight:30,alignment:.leading).contentShape(Rectangle())
                }.accessibilityLabel("메뉴, 명령 또는 단축키 검색")
            }
            Color.line.frame(width:1,height:16)
            Button { search.begin(search.mode == .recording ? .typing : .recording) } label: {
                Image(systemName:"keyboard").font(.system(size:16))
                    .frame(width:28,height:30).contentShape(Rectangle())
                    .foregroundStyle(search.mode == .recording ? Color.accent : Color.muted)
            }.help("키 조합을 직접 눌러 검색").accessibilityLabel("키 조합을 직접 눌러 검색")
        }
        .buttonStyle(.plain).focusable(false)
        .font(.system(size:13)).foregroundStyle(Color.muted)
        .padding(.leading,10).padding(.trailing,6).frame(height:34)
        .background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
        .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(search.active ? Color.accent : Color.line))
    }

    private func count(_ groups:[ShortcutGroup]) -> some View {
        Text("\(groups.reduce(0) { $0 + $1.items.count })개")
            .font(.system(size:13,weight:.medium)).foregroundStyle(Color.muted).fixedSize()
    }

    private func appHeader(_ groups:[ShortcutGroup]?,inline:Bool) -> some View {
        HStack(spacing:10) {
            if let icon { Image(nsImage:icon).resizable().frame(width:32,height:32) }
            else { Image(systemName:"macwindow").font(.title2) }
            Text(name + " 단축키").font(.system(size:19,weight:.bold)).lineLimit(1)
            if let groups { count(groups) }
            Spacer(minLength:0)
            if inline { searchBar.frame(width:290) }
        }.padding(.horizontal,19).frame(height:62)
            .overlay(alignment:.bottom) { Color.line.frame(height:1) }
    }
    private func macHeader(_ groups:[ShortcutGroup]) -> some View {
        HStack(spacing:10) {
            Image(systemName:"desktopcomputer").foregroundStyle(Color.accent)
            Text("Mac 기본 단축키")
            Spacer()
            count(groups)
        }.font(.system(size:17,weight:.semibold))
            .padding(.horizontal,18).frame(height:62)
            .overlay(alignment:.bottom) { Color.line.frame(height:1) }
    }

    private var noResults: some View {
        Text("검색 결과 없음").font(.system(size:13)).foregroundStyle(Color.muted)
            .frame(maxWidth:.infinity).padding(.vertical,36)
    }

    @ViewBuilder private func macMenus(_ groups:[ShortcutGroup]) -> some View {
        if groups.isEmpty { noResults }
        else { column(groups).padding(18) }
    }

    @ViewBuilder private func appMenus(_ groups:[ShortcutGroup]?,width:CGFloat) -> some View {
        if let groups, !groups.isEmpty {
            let columns = Self.columns(groups,count:Int(width/260))
            HStack(alignment:.top,spacing:26) {
                ForEach(columns.indices,id:\.self) { i in column(columns[i]).frame(maxWidth:480) }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.vertical,18)
        } else if self.groups?.isEmpty == false {
            noResults
        } else {
            VStack(spacing:14) {
                if groups == nil {
                    ProgressView().controlSize(.small)
                    Text("앱 메뉴를 읽는 중…")
                } else {
                    Image(systemName:"menubar.rectangle").font(.system(size:28))
                    Text("앱 메뉴에서 확인한 단축키 없음").fontWeight(.medium)
                }
            }.multilineTextAlignment(.center).foregroundStyle(Color.muted)
                .padding(20).frame(maxWidth:.infinity,minHeight:260)
        }
    }

    private func column(_ groups:[ShortcutGroup]) -> some View {
        LazyVStack(alignment:.leading,spacing:0) {
            ForEach(groups.indices,id:\.self) { index in
                let group = groups[index]
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:6) {
                        if group.path.count > 1 {
                            Image(systemName:"arrow.turn.down.right").font(.system(size:11))
                        }
                        Text(group.title).lineLimit(2)
                    }.font(.system(size:13,weight:.semibold)).foregroundStyle(Color.accent)
                    Color.line.frame(height:1).padding(.vertical,6)
                    ForEach(group.items.indices,id:\.self) { i in
                        ShortcutRow(item:group.items[i],perform:perform)
                    }
                }.padding(.top,index == 0 ? 0 : 18)
            }
        }.frame(maxWidth:.infinity,alignment:.topLeading)
    }
}

private struct ShortcutQueryField: NSViewRepresentable {
    static let prompt = "메뉴, 명령 또는 단축키 검색"
    let search: ShortcutSearchState

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let search: ShortcutSearchState
        init(_ search:ShortcutSearchState) { self.search = search }
        func controlTextDidChange(_ notification:Notification) {
            if let field = notification.object as? NSTextField { search.query = field.stringValue }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(search) }
    func makeNSView(context:Context) -> FindField {
        let field = FindField()
        field.isBordered = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize:13)
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        field.placeholderString = Self.prompt
        field.setAccessibilityLabel(Self.prompt)
        field.delegate = context.coordinator
        DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        return field
    }
    func updateNSView(_ field:FindField, context:Context) {
        if field.stringValue != search.query, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = search.query
        }
    }
}

private struct ShortcutRow: View {
    let item: ShortcutItem
    let perform: (ShortcutItem) -> Void
    @LocalState private var hovered = false

    var body: some View {
        Button { perform(item) } label: {
            HStack(spacing:6) {
                Text(item.title).font(.system(size:13)).lineLimit(2)
                    .fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                Text(item.keys).font(.system(size:13,weight:.semibold,design:.rounded))
                    .padding(.horizontal,6).frame(minWidth:32,minHeight:21)
                    .background(Color.primary.opacity(0.065),in:RoundedRectangle(cornerRadius:5))
                    .fixedSize()
            }
            .frame(minHeight:27).padding(.horizontal,6)
            .contentShape(Rectangle())
            .background(hovered && item.canRun ? Color.accent.opacity(0.16) : .clear,
                        in:RoundedRectangle(cornerRadius:6))
        }
        .buttonStyle(.plain).focusable(false)
        .disabled(!item.canRun)
        .onHover { hovered = $0 }
        .padding(.horizontal,-6)
        .accessibilityLabel(item.title + " " + item.keys)
        .help(item.canRun ? item.title + " 실행" : "현재 앱에서 사용할 수 없는 메뉴입니다")
    }
}
