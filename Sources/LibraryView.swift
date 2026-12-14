import SwiftUI

struct LibraryView: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:11) {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("저장한 조합").font(.system(size:20,weight:.bold))
                Text("\(model.library.count) / \(Shelf.capacity)").font(.system(size:12,design:.rounded)).foregroundStyle(Color.muted)
                Spacer()
                if model.demo { Text("체험 모드").foregroundStyle(Color.accent) }
                if model.loading { ProgressView().controlSize(.small) }
                else if !model.demo { GlyphButton(name:"arrow.clockwise",title:"다시 찾기  ⌘R",action:{ model.refresh() }) }
                BannerIcon(size:38)
            }.padding(.horizontal,23).frame(height:67)
            Color.line.frame(height:1)
            HStack(spacing:0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing:5) {
                            ForEach(Array(model.library.enumerated()),id:\.element.id) { i,set in
                                let active = model.setID == set.id
                                PadButton(set.name,active:active,action:{ model.openLibrary(i) }) {
                                    HStack(spacing:12) {
                                        KeyCap(text:"\(i+1)")
                                        VStack(alignment:.leading,spacing:4) {
                                            Text(set.name).font(.system(size:15,weight:.semibold)).lineLimit(1)
                                            Text(set.slots.map(\.app).joined(separator:" · ")).font(.system(size:11.5))
                                                .foregroundStyle(Color.muted).lineLimit(1)
                                        }
                                        Spacer()
                                        if set.frames != nil { Image(systemName:"display.2") }
                                        else { TileIcon(tiles:set.layout.tiles) }
                                    }.frame(height:60).padding(.horizontal,13)
                                }.id(set.id)
                            }
                        }.padding(14)
                    }.onChange(of:model.setID) { _,id in if let id { proxy.scrollTo(id) } }
                }.frame(width:322)
                Color.line.frame(width:1)
                if let item = model.chosenSet { details(item) } else { Spacer() }
            }
            Color.line.frame(height:1)
            HStack(spacing:14) {
                if !model.message.isEmpty {
                    Text(model.message).foregroundStyle(Color.accent).lineLimit(1)
                } else if model.deleting {
                    Text("다시 누르면 저장된 조합만 삭제됩니다. 창은 닫히지 않아요.").foregroundStyle(Color.warm)
                } else {
                    KeyHint(key:"↑ ↓",name:"조합 선택")
                    KeyHint(key:"1–9",name:"번호로 선택")
                    KeyHint(key:"esc",name:"목록으로")
                }
                Spacer()
                if let item = model.chosenSet {
                    PadButton(item.frames == nil ? "배치 미리보기" : "작업 공간 열기",primary:true,action:model.recall) {
                        HStack { Text(item.frames == nil ? "배치 미리보기" : "작업 공간 열기"); Image(systemName:"return") }.fontWeight(.semibold)
                            .padding(.horizontal,19).frame(height:34)
                    }.disabled((item.launch != true && item.resolve(model.rows).contains(where: { $0 == nil })) || model.deleting || model.busy)
                }
            }.frame(height:59).padding(.horizontal,22)
        }
    }
    func details(_ item: Workset) -> some View {
        let match = item.resolve(model.rows)
        let ready = match.compactMap { $0 }.count
        return VStack(alignment:.leading,spacing:11) {
            HStack {
                Text(item.name).font(.system(size:19,weight:.bold)).lineLimit(1)
                Spacer()
                GlyphButton(name:"pencil",title:"이름 수정",action:{ model.beginSave(rename:true) })
                if model.deleting {
                    PadButton("취소",solid:true,action:{ model.deleting = false }) {
                        Text("취소").frame(width:46,height:28)
                    }
                }
                PadButton("조합 삭제",solid:model.deleting,action:model.deleteSet) {
                    Label(model.deleting ? "삭제 확정" : "삭제",systemImage:"trash").font(.system(size:12))
                        .foregroundStyle(model.deleting ? Color.warm : .muted).padding(.horizontal,7).frame(height:28)
                }
            }
            HStack(spacing:8) {
                if item.frames != nil { Image(systemName:"display.2") }
                else { TileIcon(tiles:item.layout.tiles) }
                Text(item.layoutName)
                Text("·")
                Text(item.frames == nil ? item.target(model.screens)?.name ?? "현재 모니터로 대체" : item.launch == true ? "필요한 앱 실행" : "열린 창만 사용").lineLimit(1)
                Spacer()
                if item.frames == nil { Text("간격 \(item.gap) pt") }
            }.foregroundStyle(Color.muted)
            Color.line.frame(height:1)
            ForEach(item.slots.indices,id:\.self) { i in
                let slot = item.slots[i]
                let current = match[i]
                let candidates = model.rows.filter { slot.accepts($0) }
                HStack(spacing:12) {
                    Text("\(i+1)").fontWeight(.semibold).foregroundStyle(Color.accent)
                    if let row = current { ItemIcon(row:row,size:32) }
                    else { Image(systemName:"macwindow.badge.plus").frame(width:32).foregroundStyle(Color.warm) }
                    VStack(alignment:.leading,spacing:3) {
                        Text(slot.app + (item.frames.map { "  →  " + $0[i].name } ?? "")).fontWeight(.semibold).lineLimit(1)
                        Text(current.map { model.name($0) } ?? (candidates.isEmpty ? "앱에서 창을 연 뒤 새로고침하세요" : "연결할 창을 골라 주세요"))
                            .lineLimit(1).truncationMode(.middle).font(.system(size:12)).foregroundStyle(current == nil ? Color.warm : Color.muted)
                    }
                    Spacer()
                    if !candidates.isEmpty {
                        Menu {
                            ForEach(Array(candidates.enumerated()),id:\.element.id) { index,row in
                                let occupied = match.enumerated().contains { j,r in j != i && r?.id == row.id }
                                Button("\(index+1)   \(row.title)   ·   \(row.screen(model.screens)?.name ?? "위치 미확인")") {
                                    model.assign(row,to:i)
                                }.disabled(occupied)
                            }
                        } label: { Text(current == nil ? "창 선택" : "변경") }
                            .menuStyle(.borderlessButton).fixedSize()
                    }
                }.padding(.horizontal,3).frame(height:51)
                    .overlay(alignment:.bottom) { Color.line.frame(height:1) }
            }
            Spacer(minLength:0)
            Label(item.frames != nil ? "저장한 모니터에서 창마다 원래 위치와 크기를 복원합니다." : ready == match.count ? "연결된 창을 미리 본 다음 Return으로 배치하세요." : "창 \(ready)/\(match.count)개 연결됨 · 제목이 달라지면 직접 선택할 수 있습니다.",
                  systemImage:ready == match.count ? "checkmark.circle" : "exclamationmark.circle")
                .font(.system(size:12)).foregroundStyle(ready == match.count ? Color.accent : Color.warm)
        }.padding(.horizontal,26).padding(.vertical,21).frame(maxWidth:.infinity).background(Color.primary.opacity(0.02))
    }
}

struct NameSetView: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Image(systemName:"bookmark.fill").foregroundStyle(Color.accent).font(.system(size:18))
                Text(model.renaming ? "조합 이름 수정" : model.savingProfile ? "현재 작업 공간 저장" : "새 조합 저장").font(.system(size:21,weight:.bold))
                Spacer()
                GlyphButton(name:"xmark",title:"취소",action:model.goBack)
            }
            Text((model.renaming ? model.chosenSet?.slots.map(\.app) ?? [] : model.group.map(\.app)).joined(separator:"   ·   "))
                .foregroundStyle(Color.muted).lineLimit(1)
            if model.savingProfile {
                Text("선택한 창의 현재 위치와 크기를 모니터별로 저장합니다.").foregroundStyle(Color.muted)
                Toggle("불러올 때 실행 중이지 않은 앱 열기",isOn:$model.launchProfile)
                Text("문서나 탭은 열지 않습니다. 창이 여러 개면 직접 연결하세요.").foregroundStyle(Color.muted)
            }
            SearchBar(model:model,naming:true).frame(height:25).padding(13)
                .background(.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.accent.opacity(0.55)))
            Text(model.message.isEmpty ? (model.demo ? "체험 모드에서 만든 조합은 Mac에 저장되지 않습니다." : "이 Mac에서만 기억합니다. 창 제목 원문은 저장하지 않습니다.") : model.message)
                .foregroundStyle(model.message.isEmpty ? Color.muted : Color.warm)
            HStack {
                Spacer()
                PadButton("취소",solid:true,action:model.goBack) { Text("취소").frame(width:76,height:35) }
                PadButton("저장",primary:true,action:model.save) {
                    HStack { Text("저장"); Image(systemName:"return") }.fontWeight(.bold).frame(width:102,height:35)
                }.disabled(model.draftName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.frame(width:450).padding(31).background(.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:17))
    }
}
