import SwiftUI

struct WindowLine: View {
    @ObservedObject var model: DeckModel
    let row: WindowItem
    @LocalState private var hovered = false
    var selected: Bool { model.selected == row.id }
    var markedIndex: Int? { model.marked.firstIndex(of: row.id) }
    var statusSymbol: String {
        if row.minimized { return "minus.circle" }
        if row.hidden { return "eye.slash" }
        if row.lost(model.screens) { return "display.trianglebadge.exclamationmark" }
        if row.remembered { return "clock" }
        return "arrow.up.left.and.arrow.down.right"
    }
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 11) {
                ItemIcon(row: row)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(selected ? Color.white : Color(hex:0xE4E9EF))
                    HStack(spacing: 6) {
                        Text(row.app).lineLimit(1).layoutPriority(1)
                        Circle().frame(width: 2.5,height: 2.5)
                        Text(row.screen(model.screens)?.name ?? (row.bounds.isEmpty ? "위치 미확인" : "디스플레이 미확인")).lineLimit(1)
                    }.font(.system(size: 11.5)).foregroundStyle(selected ? Color(hex:0xBDDBFF) : Color.muted)
                }
                Spacer(minLength: 1)
                if let badge = row.status(model.screens) {
                    HStack(spacing:4) { Image(systemName:statusSymbol); Text(badge) }
                        .font(.system(size:11.5)).foregroundStyle(row.lost(model.screens) ? Color.warm : selected ? .white : Color.muted).fixedSize()
                }
            }.frame(maxHeight:.infinity).contentShape(Rectangle())
                .onTapGesture(count: 2) { model.clearGroup(); model.choose(row); model.activate() }
                .onTapGesture {
                    if !model.marked.isEmpty || NSEvent.modifierFlags.contains(.command) { model.mark(row) }
                    else if model.prefs.singleClick { model.choose(row); model.activate() }
                    else { model.choose(row) }
                }.accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.clearGroup(); model.choose(row); model.activate() }
            if (hovered || selected) && model.marked.isEmpty {
                GlyphButton(name:"arrow.up.forward.square",title:"이 창 바로 열기",size:24,action:{ model.choose(row); model.activate() })
            }
            Button { model.mark(row) } label: {
                ZStack {
                    if let index = markedIndex {
                        Circle().fill(Color.accent).frame(width: 19,height:19)
                        Text("\(index+1)").font(.system(size:11,weight:.bold,design:.rounded)).foregroundStyle(Color.paper)
                    } else {
                        Image(systemName: "plus.circle").font(.system(size:16,weight:.regular))
                            .foregroundStyle(selected || hovered || !model.marked.isEmpty ? Color.accent : Color.faint.opacity(0.72))
                    }
                }.frame(width:26,height:30).contentShape(Rectangle())
            }.buttonStyle(.plain).focusable(false)
                .help(markedIndex != nil ? "함께 배치할 창에서 빼기" : "함께 배치할 창에 추가  ⇧↩")
                .accessibilityLabel(markedIndex != nil ? "선택 해제" : "여러 창 선택")
        }
        .padding(.horizontal,11).frame(height:56)
        .background(RoundedRectangle(cornerRadius:7,style:.continuous)
            .fill(selected ? Color(hex:0x315780) : hovered ? Color.white.opacity(0.055) : .clear))
        .onHover { hovered = $0 }
        .contextMenu {
            Button("앞으로 꺼내기") { model.clearGroup(); model.choose(row); model.activate() }
            Button("이 화면 가운데로 가져오기") { model.bringHere(row) }.disabled(row.full)
            Divider()
            ForEach([Tile.left,.right,.fill]) { tile in
                Button(tile.rawValue) { model.clearGroup(); model.choose(row); model.arrange(tile) }.disabled(row.full)
            }
            if model.screens.count > 1 {
                Menu("모니터로 이동") {
                    ForEach(model.screens) { s in
                        Button(s.name) { model.clearGroup(); model.choose(row); model.destination = s.id; model.transfer() }
                    }
                }.disabled(row.full)
            }
        }
    }
}

struct WindowList: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach(Scope.allCases, id: \.self) { scope in
                    PadButton(scope.rawValue, active:model.scope == scope, action: { model.filter(scope) }) {
                        HStack(spacing: 6) {
                            Text(scope.rawValue).font(.system(size:12.5,weight:model.scope == scope ? .semibold : .regular))
                            Text("\(model.candidates(scope).count)").font(.system(size:11.5,weight:.medium,design:.rounded)).opacity(0.87)
                        }.padding(.horizontal,10).frame(height:28)
                    }
                }
                Spacer()
                if model.loading { ProgressView().controlSize(.small).scaleEffect(0.72) }
                if !model.marked.isEmpty {
                    PadButton("선택 해제", action:model.clearGroup) {
                        HStack(spacing: 5) { Text("\(model.marked.count)개 선택"); Image(systemName:"xmark.circle.fill") }
                            .font(.system(size:12)).padding(.horizontal,7).frame(height:28)
                    }
                }
                if !model.demo {
                    GlyphButton(name:"arrow.clockwise",title:"새로고침  ⌘R",action: { model.refresh() })
                }
            }.frame(height:52).padding(.horizontal,16)
            let results = model.filtered
            if results.isEmpty {
                VStack(spacing:12) {
                    Image(systemName: model.loading ? "hourglass" : "rectangle.on.rectangle.slash").font(.system(size:31,weight:.light))
                    Text(model.loading ? "창을 찾고 있어요" : model.scope == .recovery && model.query.isEmpty ? "숨겨지거나 화면을 벗어난 창이 없어요" : "조건에 맞는 창이 없어요")
                        .font(.system(size:15,weight:.medium))
                    if !model.loading {
                        PadButton("모든 창 보기",solid:true,action:{ model.search(""); model.filter(.all); model.refresh() }) {
                            Text("모든 창 보기").padding(.horizontal,13).frame(height:31)
                        }
                    }
                }.foregroundStyle(Color.muted).frame(maxWidth:.infinity,maxHeight:.infinity).padding(.bottom,50)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(results) { row in WindowLine(model:model, row:row).id(row.id) }
                        }.padding(.horizontal,12).padding(.bottom,10)
                    }.scrollIndicators(.automatic)
                        .onChange(of:model.selected) { _,new in
                            guard let new else { return }
                            scroll.scrollTo(new)
                        }
                }
            }
        }
    }
}

struct LayoutPanel: View {
    @ObservedObject var model: DeckModel
    @LocalState private var hover: Tile?
    var body: some View {
        VStack(alignment:.leading, spacing:0) {
            HStack(spacing: 5) {
                Image(systemName:"display").font(.system(size:14)).foregroundStyle(Color.muted)
                Menu {
                    ForEach(model.screens) { s in
                        Button { model.destination = s.id; model.hold = false } label: {
                            if model.targetDisplay?.id == s.id { Label(s.name,systemImage:"checkmark") }
                            else { Text(s.name) }
                        }
                    }
                } label: {
                    HStack(spacing:7) {
                        Text(model.targetDisplay?.name ?? "디스플레이").lineLimit(1).font(.system(size:13.5,weight:.semibold))
                        Image(systemName:"chevron.down").font(.system(size:10,weight:.bold)).foregroundStyle(Color.faint)
                    }.fixedSize(horizontal:false,vertical:true).padding(.vertical, 6)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(maxWidth:220,alignment:.leading).help("배치할 디스플레이 선택")
                Spacer()
                GlyphButton(name:"arrow.uturn.backward",title:"마지막 배치 되돌리기  ⌘Z",enabled: !model.undoStack.isEmpty,action:model.undo)
            }.frame(height:51)
            DesktopPreview(model:model,hover:hover).frame(maxWidth:.infinity).frame(height:160)
            HStack {
                Text(model.multiple ? "창 \(model.marked.count)개" : hover?.rawValue ?? "창 배치")
                    .font(.system(size:13,weight:.semibold)).lineLimit(1)
                if !model.multiple {
                    tileButton(.fill)
                    tileButton(.center)
                }
                Spacer()
                if model.multiple {
                    PadButton("현재 조합 저장",action:{ model.beginSave() }) {
                        Label("조합 저장",systemImage:"bookmark").font(.system(size:12,weight:.medium)).frame(height:26).padding(.horizontal,5)
                    }
                } else {
                    PadButton("창 사이 간격 바꾸기",active:model.gap>0,action:model.toggleGap) {
                        HStack(spacing:5) {
                            Image(systemName:"inset.filled.rectangle")
                            Text(model.gap > 0 ? "간격 \(Int(model.gap))" : "간격 없음")
                        }.font(.system(size:11.5,weight:.medium)).padding(.horizontal,6).frame(height:24)
                    }
                }
            }.frame(height:40)
            if model.multiple { groupOptions.frame(height:108) }
            else { grid.frame(height:108) }
            Spacer(minLength: 7)
            Color.line.frame(height:1)
            HStack(spacing: 4) {
                Text("데스크탑").font(.system(size:13,weight:.semibold))
                Spacer()
                GlyphButton(name:"chevron.left",title:"이전 데스크탑",action: { model.changeSpace(-1) })
                PadButton("Mission Control에서 창을 다른 데스크탑으로 드래그",solid:true,action: { model.changeSpace(0) }) {
                    HStack(spacing:5) {
                        Image(systemName:"rectangle.3.group")
                        Text("Mission Control")
                    }.font(.system(size:12,weight:.medium)).padding(.horizontal,9).frame(height:29)
                }
                GlyphButton(name:"chevron.right",title:"다음 데스크탑",action: { model.changeSpace(1) })
            }.frame(height:55)
        }.padding(.horizontal,18).background(.black.opacity(0.115))
    }
    private func tileButton(_ tile:Tile) -> some View {
        PadButton(tile.rawValue,active:hover == tile,action:{ model.arrange(tile) }) {
            TileIcon(tiles:[tile]).frame(width:37,height:29)
        }.onHover { on in
            if on { hover = tile } else if hover == tile { hover = nil }
        }.disabled(model.current == nil)
    }
    private func tileRow(_ name:String,_ tiles:[Tile]) -> some View {
        HStack(spacing:0) {
            Text(name).font(.system(size:12)).foregroundStyle(Color.muted).frame(width:54,alignment:.leading)
            ForEach(tiles) { tile in tileButton(tile).frame(maxWidth:.infinity) }
        }.frame(height:35)
    }
    private var grid: some View {
        VStack(spacing:0) {
            tileRow("절반",[.left,.right,.top,.bottom])
            Color.line.frame(height:1)
            tileRow("모서리",[.topLeft,.topRight,.bottomLeft,.bottomRight])
            Color.line.frame(height:1)
            tileRow("3분할",[.one,.two,.three,.wide,.wideRight])
        }.onDisappear { hover = nil }
    }
    private var groupOptions: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6), count:model.group.count == 4 ? 1 : 2), spacing:5) {
                ForEach(GroupLayout.allCases.filter { $0.tiles.count == model.marked.count }) { layout in
                    PadButton(layout.rawValue,active:model.groupLayout == layout,solid:true,action: { model.groupLayout = layout }) {
                        HStack(spacing: 7) { TileIcon(tiles:layout.tiles); Text(layout.rawValue).font(.system(size:12.5,weight:.medium)) }
                            .frame(maxWidth:.infinity).frame(height:30)
                    }
                }
            }
            HStack(spacing: 3) {
                ForEach(model.group) { item in ItemIcon(row:item,size:28) }
                Spacer()
                PadButton("선택 순서 반대로",action:{ model.marked.reverse() }) {
                    Label("순서 반전",systemImage:"arrow.left.arrow.right").font(.system(size:12)).frame(height:27).padding(.horizontal,7)
                }
            }
        }
    }
}

struct DeckView: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(spacing:0) {
            header.frame(height:58)
            Color.line.frame(height:1)
            HStack(spacing:0) {
                WindowList(model:model).frame(maxWidth:.infinity)
                Color.line.frame(width:1)
                LayoutPanel(model:model).frame(width:338)
            }
            Color.line.frame(height:1)
            footer.frame(height:50)
        }
    }
    var header: some View {
        HStack(spacing: 13) {
            Image(systemName:"magnifyingglass").font(.system(size:17,weight:.medium)).foregroundStyle(Color.muted)
            SearchBar(model:model).frame(height:25)
            if !model.query.isEmpty {
                GlyphButton(name:"xmark.circle.fill",title:"검색 지우기",action:{ model.search(""); model.focus() })
            }
            if model.demo {
                PadButton("실제 창으로 전환",active:true,action: { model.show() }) {
                    HStack(spacing: 4) { Text("체험"); Image(systemName:"arrow.up.right") }
                        .font(.system(size:11.5,weight:.medium)).padding(.horizontal,9).frame(height:25)
                }.fixedSize()
            }
            BannerIcon(size:30).help("DachsDeck")
            Color.line.frame(width:1,height:21)
            HStack(spacing: 2) {
                GlyphButton(name:"gearshape",title:"설정  ⌘,",action:model.openSettings)
                GlyphButton(name:"questionmark.circle",title:"사용법",action:{ model.hold = false; model.page = .guide })
                GlyphButton(name:"xmark",title:"닫기  Esc",action:model.cancel)
            }
        }.padding(.leading,24).padding(.trailing,15)
    }
    private var actionTitle: String {
        if model.multiple { return "\(model.marked.count)개 배치" }
        if model.destination != nil && model.destination != model.current?.screen(model.screens)?.id { return "여기로 이동" }
        if model.current?.recoverable(model.screens) == true { return "꺼내기" }
        return "창 전환"
    }
    private var footer: some View {
        HStack(spacing: 15) {
            if !model.message.isEmpty {
                Text(model.message).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color.accent).lineLimit(1)
            } else if model.hold {
                KeyHint(key:"⇥",name:"다음 창")
                KeyHint(key:"⇧ ⇥",name:"이전 창")
                KeyHint(key:"⌥",name:"놓으면 전환")
                KeyHint(key:"Space",name:"계속 열기")
            } else if model.marked.count == 1 {
                Text("함께 배치할 창을 하나 더 고르세요").font(.system(size:13)).foregroundStyle(Color.accent)
            } else {
                KeyHint(key:"↑ ↓",name:"선택")
                KeyHint(key:"⇧ ↩",name:"여러 창 선택")
                if model.multiple { KeyHint(key:"esc",name:"선택 해제") }
                else { KeyHint(key:"⌘ ← →",name:"반반 배치") }
            }
            Spacer(minLength:0)
            if !model.library.isEmpty && model.message.isEmpty && !model.hold {
                PadButton("저장한 조합 불러오기",action:{ model.openLibrary() }) {
                    Label("저장한 조합",systemImage:"bookmark.fill").font(.system(size:12)).frame(height:30).padding(.horizontal,6)
                }
            }
            PadButton(actionTitle,primary:true,action:model.activate) {
                HStack(spacing:16) { Text(actionTitle); Image(systemName:"return").font(.system(size:12,weight:.semibold)) }
                    .font(.system(size:13,weight:.bold)).frame(minWidth:87).frame(height:33).padding(.horizontal,12)
            }.disabled(model.current == nil && !model.multiple)
        }.padding(.horizontal,20).background(Color.black.opacity(0.1))
    }
}
