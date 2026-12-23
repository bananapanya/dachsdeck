import SwiftUI

struct WindowLine: View {
    @ObservedObject var model: DeckModel
    let row: WindowItem
    @LocalState private var hovered = false
    private var selected: Bool { model.selected == row.id }
    private var markedIndex: Int? { model.marked.firstIndex(of: row.id) }
    private var markable: Bool { row.launch == nil && row.tab == nil }
    private var tint: Color { selected ? .white : .primary }
    private var quiet: Color { selected ? .white.opacity(0.82) : Color.muted }
    private var detail: String {
        if row.launch != nil { return row.bundleID.flatMap { model.reach.blocked[$0] } == nil ? "열린 창 없음" : "허용되지 않아 창을 볼 수 없음" }
        let screen = row.screen(model.screens)?.name
        let place = model.screens.count > 1 ? row.app + (screen.map { " — " + $0 } ?? "") : row.app
        // Among all tabs, the window tells apart two that share a name.
        if model.scope == .tabs, let tab = row.tab, !tab.current, let window = model.rows.first(where:{ $0.id == tab.window }) {
            return place + " · " + model.name(window)
        }
        return place
    }
    private var note: String? {
        if row.launch != nil { return "앱 열기" }
        if let tab = row.tab { return model.scope != .tabs ? "탭" : tab.current ? "보는 중" : nil }
        if model.quick?.origin == row.id { return "시작 창" }
        return row.status(model.screens)
    }
    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 10) {
                ItemIcon(row: row,size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    found(model.name(row),size:13.5).font(.system(size:13.5)).foregroundStyle(tint).lineLimit(1).truncationMode(.middle)
                    found(detail,size:11.5).font(.system(size:11.5)).foregroundStyle(quiet).lineLimit(1)
                }
                Spacer(minLength: 4)
                if !model.hold && model.excludedFromSwitch(row) {
                    Image(systemName:"eye.slash").font(.system(size:11)).foregroundStyle(quiet).help("창 전환에서 제외됨")
                }
                if let note {
                    Text(note).font(.system(size:11.5)).fixedSize()
                        .foregroundStyle(!selected && row.lost(model.screens) ? Color.warm : quiet)
                }
                // The number opens the app, not this tab.
                if row.tab == nil, let number = model.favorite(row) {
                    Text(String(number)).font(.system(size:11.5)).monospacedDigit().foregroundStyle(quiet).frame(width:12)
                        .help("앱 \(number)번")
                }
            }
                // Rows without the buttons keep their space, still as part of the row.
                .padding(.trailing,markable ? 0 : 56).frame(maxHeight:.infinity).contentShape(Rectangle())
                .onTapGesture {
                    model.clicked = row.id
                    if !model.marked.isEmpty || NSEvent.modifierFlags.contains(.command) { model.mark(row) }
                    else if model.prefs.singleClick { open() }
                    else { model.choose(row) }
                }
                // Alongside the single click, which would otherwise wait to see whether a second one follows.
                .simultaneousGesture(TapGesture(count:2).onEnded { open() })
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { open() }
            if markable {
                // Only under the pointer, so a row is never closed by a click meant to choose it.
                Button { model.dismiss([row]) } label: {
                    Image(systemName:"xmark").font(.system(size:10.5,weight:.semibold))
                        .foregroundStyle(selected ? Color.white.opacity(0.9) : Color.muted)
                        .frame(width:20,height:30).contentShape(Rectangle())
                }.buttonStyle(.plain).focusable(false)
                    .opacity(hovered && !model.hold ? 1 : 0).allowsHitTesting(hovered && !model.hold)
                    .help("창 닫기  ⌘⇧W").accessibilityLabel("창 닫기")
                Button { model.mark(row) } label: {
                    Group {
                        if let index = markedIndex { Image(systemName:"\(index+1).circle.fill") }
                        else { Image(systemName:"circle") }
                    }.font(.system(size:15)).foregroundStyle(selected ? .white : markedIndex == nil ? Color.faint : Color.accent)
                        .frame(width:24,height:30).contentShape(Rectangle())
                }.buttonStyle(.plain).focusable(false)
                    .opacity(hovered || !model.marked.isEmpty ? 1 : 0)
                    .help(markedIndex != nil ? "선택에서 빼기" : "함께 배치할 창으로 선택  ⇧↩")
                    .accessibilityLabel(markedIndex != nil ? "선택 해제" : "여러 창 선택")
            }
        }
        .padding(.leading,10).padding(.trailing,6).frame(height:44)
        .background(RoundedRectangle(cornerRadius:5)
            .fill(selected ? Color.selection : hovered ? Color.primary.opacity(0.05) : .clear))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
        .contextMenu { if row.launch != nil { appMenu } else if row.tab != nil { tabMenu } else { windowMenu } }
    }
    private func open() { model.clearGroup(); model.choose(row); model.activate() }
    /// The letters that the search words named stand out, so it shows why a row is listed.
    private func found(_ text: String, size: CGFloat) -> Text {
        let ranges = model.hold || model.query.isEmpty ? [] : Search.marks(model.query,in:text)
        var styled = AttributedString(text)
        guard !ranges.isEmpty, styled.characters.count == text.count else { return Text(text) }
        for range in ranges {
            let low = styled.index(styled.startIndex,offsetByCharacters:range.lowerBound)
            let high = styled.index(styled.startIndex,offsetByCharacters:range.upperBound)
            styled[low..<high].font = .system(size:size,weight:.bold)
        }
        return Text(styled)
    }

    @ViewBuilder private var slotMenu: some View {
        Menu("앱 번호 지정") {
            ForEach(1...9,id:\.self) { number in
                Button("\(number)  " + (model.slots[number]?.name ?? "비어 있음")) { model.bookmark(row,number:number) }
            }
            Divider()
            Button("번호 해제") { model.bookmark(row,number:nil) }.disabled(model.favorite(row) == nil)
        }
    }
    @ViewBuilder private var appMenu: some View {
        Button("열기") { open() }
        Menu("열고 배치") {
            ForEach([Tile.left,.right,.fill,.center]) { tile in Button(tile.rawValue) { model.openApp(row,tile:tile) } }
        }
        slotMenu
    }
    @ViewBuilder private var tabMenu: some View {
        Button("탭으로 전환") { open() }
        Menu("전환하고 배치") {
            ForEach([Tile.left,.right,.fill,.center]) { tile in
                Button(tile.rawValue) { model.clearGroup(); model.choose(row); model.arrange(tile) }
            }
        }.disabled(row.full)
        slotMenu
    }
    @ViewBuilder private var windowMenu: some View {
        Button("창으로 전환") { open() }
        Menu("배치") {
            ForEach([Tile.left,.right,.top,.bottom,.fill,.center]) { tile in
                Button(tile.rawValue) { model.clearGroup(); model.choose(row); model.arrange(tile) }
            }
        }.disabled(row.full)
        if model.screens.count > 1 {
            Menu("모니터로 이동") {
                ForEach(model.screens) { s in
                    Button(s.name) { model.clearGroup(); model.choose(row); model.destination = s.id; model.transfer() }
                }
            }.disabled(row.full)
        }
        Button("이 화면 가운데로 가져오기") { model.bringHere(row) }.disabled(row.full)
        Divider()
        slotMenu
        Button("별명과 크기…") { model.inspect(row) }
        Divider()
        Button("최소화") { model.manage(row,.minimize) }.disabled(row.minimized || row.full)
        Button("앱 숨기기") { model.manage(row,.hide) }.disabled(row.hidden)
        Button("창 닫기") { model.dismiss([row]) }
        Menu("이 앱의 모든 창") {
            Button("최소화") { model.manageGroup(row,collapse:true,appOnly:true) }
            Button("복원") { model.manageGroup(row,collapse:false,appOnly:true) }
        }
        Button(model.session.minimized.isEmpty ? "다른 창 최소화" : "다른 창 복원") {
            model.clearGroup(); model.choose(row); model.executeDirect(.concentrate)
        }
        Button("‘\(row.app)’ 종료") { model.dismiss([row],quit:true) }
        Divider()
        Button(model.windowExcluded(row) ? "창 전환에 다시 표시" : "창 전환에서 이 창 제외") {
            model.toggleWindowExclusion(row)
        }.disabled(model.appExcluded(row))
        if model.ruleKey(row) != nil { Button("앱별 규칙…") { model.openRules(for:row) } }
    }
}

struct WindowList: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        let results = model.filtered
        VStack(spacing: 0) {
            HStack(spacing: 14) { bar(results.count) }.font(.system(size:12)).frame(height:36).padding(.horizontal,18)
            if results.isEmpty { empty }
            else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(results) { row in WindowLine(model:model, row:row).id(row.id) }
                        }.padding(.horizontal,8).padding(.bottom,8)
                    }
                    .onChange(of:model.order) { if let id = model.selected { scroll.scrollTo(id) } }
                    .onChange(of:model.quick?.scope) { if let id = model.selected { scroll.scrollTo(id) } }
                    .onChange(of:model.selected,initial:true) { _,new in
                        // A clicked row is in view. Moving it would slip another row under a double click.
                        if let new, new != model.clicked { scroll.scrollTo(new) }
                        model.clicked = nil
                    }
                }
            }
            if !model.hold && model.filling == nil {
                Color.line.frame(height:1)
                SlotBar(model:model)
            }
        }
    }
    @ViewBuilder private func bar(_ count: Int) -> some View {
        if let filling = model.filling {
            Text(filling.other.rawValue + "에 놓을 창")
            Spacer()
            Button("건너뛰기") { model.filling = nil; model.destination = nil; if !model.demo { model.cancel() } }
        } else if let quick = model.quick {
            Text("\(quick.scope.rawValue) \(count)")
            Text(model.order.rawValue).foregroundStyle(Color.muted)
            Spacer()
            if model.loading { ProgressView().controlSize(.small) }
        } else {
            ForEach(Scope.allCases.filter { $0 != .tabs || model.options.tabs }, id: \.self) { scope in
                let active = model.scope == scope
                Button { model.filter(scope) } label: {
                    HStack(spacing:4) {
                        Text(scope.rawValue).fontWeight(active ? .semibold : .regular)
                        // Tabs are not read until someone asks, so there is no number to show before.
                        if scope != .tabs { Text("\(model.candidates(scope).count)").monospacedDigit().foregroundStyle(Color.faint) }
                        else if active && !model.tabsLoading { Text("\(model.tabHits.count)").monospacedDigit().foregroundStyle(Color.faint) }
                    }.foregroundStyle(active ? Color.primary : Color.muted).frame(height:30).contentShape(Rectangle())
                }.buttonStyle(.plain).focusable(false).accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer()
            if model.loading { ProgressView().controlSize(.mini) }
            // Tabs keep the order of their windows.
            if model.scope == .tabs { EmptyView() }
            else if model.marked.isEmpty { WindowOrderMenu(model:model) }
            else { Button("\(model.marked.count)개 선택 해제",action:model.clearGroup).controlSize(.small) }
        }
    }
    private var empty: some View {
        VStack(spacing:10) {
            Image(systemName:model.loading || model.tabsLoading ? "hourglass" : model.query.isEmpty ? "macwindow" : "magnifyingglass")
                .font(.system(size:24,weight:.light)).foregroundStyle(Color.faint).accessibilityHidden(true)
            Text(model.loading ? "창을 읽는 중" : model.tabsLoading && (model.scope == .all || model.scope == .tabs) ? "탭을 읽는 중"
                 : model.scope == .tabs ? (model.query.isEmpty ? "열린 브라우저 탭이 없습니다" : "일치하는 탭 없음")
                 : model.scope == .recovery && model.query.isEmpty ? "숨거나 최소화된 창이 없습니다" : "일치하는 \(model.searchName) 없음")
                .font(.system(size:13)).foregroundStyle(Color.muted)
            if !model.loading && (model.scope != .all || !model.query.isEmpty) {
                Button("모든 창 보기") { model.search(""); model.filter(.all); model.refresh() }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

/// Apps pinned to numbers. An empty number takes the selected app.
struct SlotBar: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        HStack(spacing:4) {
            ForEach(model.slots.keys.sorted(),id:\.self) { number in
                if let slot = model.slots[number] {
                    Button { model.openSlot(number) } label: {
                        VStack(spacing:2) {
                            icon(slot).frame(width:26,height:26)
                            Text(String(number)).font(.system(size:10)).monospacedDigit().foregroundStyle(Color.faint)
                        }.frame(width:42,height:52).contentShape(Rectangle())
                    }.buttonStyle(.plain).focusable(false).help(help(number,slot))
                        .accessibilityLabel("\(number)번 \(slot.name)")
                        .contextMenu {
                            if let row = model.current { Button("‘\(row.app)’ 앱으로 바꾸기") { model.bookmark(row,number:number) } }
                            Button("비우기") { model.clearSlot(number) }
                        }
                }
            }
            Spacer(minLength:0)
            if let row = model.current, model.favorite(row) == nil, let free = (1...9).first(where:{ model.slots[$0] == nil }) {
                Button("\(row.app) 앱을 \(free)번에 지정") { model.bookmark(row,number:free) }
                    .controlSize(.small).lineLimit(1)
            } else if model.slots.isEmpty { Text("자주 쓰는 앱에 번호를 지정하면 ⌃⌥숫자로 바로 엽니다.").foregroundStyle(Color.muted) }
        }.font(.system(size:12)).padding(.horizontal,14).frame(height:52)
    }
    // This bar redraws with every keystroke, and finding an app on disk each time adds up.
    private static let icons = NSCache<NSString,NSImage>()
    private static func icon(_ bundle: String) -> NSImage? {
        if let known = icons.object(forKey:bundle as NSString) { return known }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle) else { return nil }
        let image = NSWorkspace.shared.icon(forFile:url.path)
        icons.setObject(image,forKey:bundle as NSString)
        return image
    }
    private func help(_ number: Int, _ slot: AppSlot) -> String {
        let key = model.commands.enabled ? model.commands.keys[.favorite(number)]?.label : nil
        return slot.name + (key.map { "  " + $0 } ?? "")
    }
    @ViewBuilder private func icon(_ slot: AppSlot) -> some View {
        if let image = model.rows.first(where:{ model.ruleKey($0) == slot.bundle })?.icon { Image(nsImage:image).resizable() }
        else if let image = Self.icon(slot.bundle) { Image(nsImage:image).resizable().opacity(0.6) }
        else { Image(systemName:"questionmark.app").resizable().scaledToFit().padding(3).foregroundStyle(Color.faint) }
    }
}

struct LayoutPanel: View {
    @ObservedObject var model: DeckModel
    @LocalState private var hover: Tile?
    @LocalState private var region: CGRect?
    private var spreading: Bool { model.spreadPreview }
    private var canDraw: Bool {
        !model.hold && !model.multiple && model.filling == nil && model.current != nil && model.current?.launch == nil
    }
    var body: some View {
        VStack(alignment:.leading, spacing:0) {
            HStack(spacing: 2) {
                if model.screens.count > 1 {
                    Menu(model.targetDisplay?.name ?? "디스플레이") {
                        ForEach(model.screens) { s in
                            Button { model.destination = s.id; model.hold = false } label: {
                                if model.targetDisplay?.id == s.id { Label(s.name,systemImage:"checkmark") } else { Text(s.name) }
                            }
                        }
                    }.menuStyle(.borderlessButton).fixedSize().disabled(model.filling != nil).help("배치할 모니터")
                } else { Text(model.targetDisplay?.name ?? "").lineLimit(1) }
                Spacer()
                GlyphButton(name:"arrow.uturn.backward",title:"배치 되돌리기  ⌘Z",enabled: !model.undoStack.isEmpty,action:model.undo)
            }.font(.system(size:12)).frame(height:36)
            Group {
                if model.quick?.swapping == true && model.switchMoves.count == 2 { SwapPreview(model:model) }
                else {
                    DesktopPreview(model:model,hover:model.hold ? nil : hover,region:region,draw:canDraw ? draw : nil,
                                   plan:spreading && !model.multiple ? model.listSpread : nil)
                }
            }.frame(maxWidth:.infinity).frame(height:172)
            if let quick = model.quick { SwitchHints(model:model,state:quick) }
            else if let fill = model.filling {
                Text("‘\(model.name(fill.anchor))’ 옆에 놓을 창을 고르고 ↩를 누르세요.").foregroundStyle(Color.muted).padding(.top,14)
                Spacer()
            } else if model.multiple { groupOptions.padding(.top,12); Spacer(minLength:0) }
            else { single.padding(.top,10); Spacer(minLength:0) }
        }.padding(.horizontal,16)
    }
    private func draw(_ rect: CGRect, _ done: Bool) {
        region = done ? nil : rect
        if done { model.arrange(unit:rect) }
    }
    // Naming the shortcut here is how people learn to skip this panel.
    private var caption: String {
        if let region {
            let work = model.targetDisplay?.work.size ?? .zero
            return "\(Int(region.width*work.width)) × \(Int(region.height*work.height))"
        }
        if spreading {
            let key = model.commands.enabled && !model.withheld(.spread) ? model.commands.keys[.spread]?.label : nil
            return "이 화면의 창을 나란히" + (key.map { "   어디서나 " + $0 } ?? "")
        }
        guard let hover else { return "위 화면을 드래그해 원하는 크기로 배치" }
        let key = model.commands.enabled && !model.withheld(.tile(hover)) ? model.commands.keys[.tile(hover)]?.label : nil
        return hover.rawValue + (key.map { "   " + $0 } ?? "")
    }
    private var single: some View {
        VStack(alignment:.leading,spacing:6) {
            Text(caption).font(.system(size:12)).foregroundStyle(hover == nil && region == nil && !spreading ? Color.muted : Color.primary)
                .lineLimit(1).frame(height:18)
            tiles([.left,.right,.top,.bottom])
            tiles([.topLeft,.topRight,.bottomLeft,.bottomRight])
            tiles([.one,.two,.three,.fill])
            tiles([.wide,.wideRight,.center])
            // Every window of the screen at once. The picture above shows where each would go.
            PadButton("이 화면의 창 나란히 정리",solid:true,action:{ model.executeDirect(.spread) }) {
                HStack(spacing:7) {
                    Image(systemName:"rectangle.split.2x2").font(.system(size:12.5))
                    Text("이 화면의 창 나란히 정리").font(.system(size:12))
                    Spacer(minLength:4)
                    Text("⌘T").font(.system(size:11.5)).foregroundStyle(Color.faint)
                }.padding(.horizontal,10).frame(height:30)
            }.onHover { model.spreadPreview = $0 }.disabled(model.listSpread == nil).padding(.top,4)
        }.onDisappear { hover = nil; region = nil; model.spreadPreview = false }
    }
    private func tiles(_ list:[Tile]) -> some View {
        HStack(spacing:6) {
            ForEach(list) { tile in
                PadButton(tile.rawValue,solid:true,action:{ model.arrange(tile) }) {
                    TileIcon(tiles:[tile]).frame(maxWidth:.infinity).frame(height:32)
                }.onHover { on in if on { hover = tile } else if hover == tile { hover = nil } }
                    .disabled(model.current == nil)
            }
            if list.count < 4 {
                Menu {
                    Picker("창 사이 간격",selection:Binding(get:{ Int(model.gap) },set:model.setGap)) {
                        ForEach([0,4,8,12,16],id:\.self) { Text($0 == 0 ? "간격 없음" : "간격 \($0) pt").tag($0) }
                    }.pickerStyle(.inline).labelsHidden()
                } label: { Text(model.gap > 0 ? "\(Int(model.gap)) pt" : "간격").font(.system(size:11.5)) }
                    .menuStyle(.borderlessButton).frame(maxWidth:.infinity).frame(height:32).help("창 사이 간격")
            }
        }
    }
    private var groupOptions: some View {
        VStack(alignment:.leading,spacing: 10) {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:2),spacing:6) {
                ForEach(GroupLayout.allCases.filter { $0.tiles.count == model.marked.count }) { layout in
                    PadButton(layout.rawValue,active:model.groupLayout == layout,solid:true,action: { model.groupLayout = layout; model.ratio = nil }) {
                        HStack(spacing: 7) { TileIcon(tiles:layout.tiles); Text(layout.rawValue).font(.system(size:12)) }
                            .frame(maxWidth:.infinity).frame(height:30)
                    }
                }
            }
            if model.group.count == 2 && (model.groupLayout == .pair || model.groupLayout == .split) {
                HStack {
                    Slider(value:Binding(get:{ Double(model.ratio ?? 50) },set:{ model.ratio = Int($0) }),in:10...90)
                        .controlSize(.small).accessibilityLabel("첫 번째 창 비율")
                    Text("\(model.ratio ?? 50) : \(100-(model.ratio ?? 50))").monospacedDigit().font(.system(size:11.5)).frame(width:50,alignment:.trailing)
                }
            }
            HStack(spacing:8) {
                Button("순서 반전") { model.marked.reverse() }
                if model.group.count == 2 { Button("맞바꾸기",action:model.swapGroup).help("위치와 크기 맞바꾸기  ⌘⇧X") }
                Spacer()
                Menu("저장") {
                    Button("이 배치…") { model.beginSave() }.keyboardShortcut("s")
                    Button("현재 위치 그대로…") { model.beginSave(profile:true) }
                }.fixedSize()
            }.controlSize(.small)
        }
    }
}

struct DeckView: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(spacing:0) {
            header.frame(height:54)
            Color.line.frame(height:1)
            HStack(spacing:0) {
                WindowList(model:model).frame(maxWidth:.infinity)
                Color.line.frame(width:1)
                LayoutPanel(model:model).frame(width:300)
            }
            Color.line.frame(height:1)
            footer.frame(height:42)
        }
    }
    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName:"magnifyingglass").font(.system(size:17)).foregroundStyle(Color.muted)
            SearchBar(model:model).frame(height:26)
            if !model.query.isEmpty {
                GlyphButton(name:"xmark.circle.fill",title:"검색 지우기",size:22,action:{ model.search(""); model.focus() })
            }
            if model.demo { Button("예시 모드 종료") { model.show() }.controlSize(.small) }
            UpdateBadge(updater:model.updater,action:{ model.selectSettings(.files) })
            PanelMenu(model:model)
        }.padding(.leading,18).padding(.trailing,12).contentShape(Rectangle()).onTapGesture { model.focus() }
    }
    private var actionTitle: String {
        if model.filling != nil { return "배치" }
        if model.multiple { return "\(model.marked.count)개 배치" }
        if model.current?.launch != nil { return "열기" }
        if model.destination != nil && model.destination != model.current?.screen(model.screens)?.id { return "여기로 이동" }
        if let row = model.current, row.tab == nil {
            if row.lost(model.screens) { return "화면으로 가져오기" }
            if row.minimized || row.hidden { return "복원" }
        }
        return "전환"
    }
    @ViewBuilder private var status: some View {
        if !model.message.isEmpty { Text(model.message).foregroundStyle(Color.primary) }
        else if model.hold { hints([("⇥","다음 창"),("⇧⇥","이전 창"),("Space","검색"),("esc","취소")]) }
        else if model.filling != nil { hints([("↩","옆에 배치"),("esc","건너뛰기")]) }
        else if model.marked.count == 1 { Text("함께 배치할 창을 하나 더 고르세요") }
        else if let notice = model.reach.notice, !model.demo { Button(notice,action:model.request).buttonStyle(.plain) }
        else if let rival = model.rival, !model.demo, !model.keysShared {
            Button("\(rival) 실행 중 · 배치 단축키는 \(rival)에 맡겨 둠") { model.selectSettings(.input(.shortcuts)) }.buttonStyle(.plain)
        } else if model.current?.tab != nil { hints([("↩","탭으로 전환"),("⌘←→","전환하고 좌우 배치")]) }
        else if model.multiple { hints([("↩","함께 배치"),("⌘⇧W","선택한 창 닫기")]) }
        else if model.current?.launch != nil { hints([("↩","열기"),("⌘←→","열고 좌우 배치")]) }
        else { hints([("⇧↩","여러 창 선택"),("⌘←→","좌우 배치"),("⌘T","나란히 정리"),("⌘⇧W","닫기"),("⌘/","사용법")]) }
    }
    /// Keys stand out from what they do, so the line can be scanned for one.
    private func hints(_ items: [(String,String)]) -> some View {
        HStack(spacing:14) { ForEach(items,id:\.0) { KeyHint(key:$0.0,name:$0.1).fixedSize() } }
    }
    private var footer: some View {
        HStack(spacing: 14) {
            status.lineLimit(1)
            Spacer(minLength:0)
            if !model.library.isEmpty && !model.hold && model.marked.isEmpty {
                Button("저장한 배치") { model.openLibrary() }.buttonStyle(.plain).help("⌘B")
            }
            if model.hold {
                Text(model.quick?.waiting == true ? "확인 중" : model.switchError != nil ? "놓으면 목록으로" : model.switchMoves.isEmpty ? "놓으면 전환" : "놓으면 배치")
                    .foregroundStyle(Color.primary)
            } else {
                PadButton(actionTitle,primary:true,action:model.activate) {
                    Text(actionTitle + "  ↩").font(.system(size:12.5,weight:.medium)).padding(.horizontal,12).frame(height:26)
                }.disabled(model.current == nil && !model.multiple)
            }
        }.font(.system(size:12)).foregroundStyle(Color.muted).padding(.leading,18).padding(.trailing,10)
    }
}
