import SwiftUI

struct PanelMenu:View {
    @ObservedObject var model:DeckModel
    var body:some View {
        Menu {
            if let row = model.current, row.launch == nil {
                Button("별명과 크기…") { model.inspect(row) }.keyboardShortcut("i")
                Button("확대 / 원래 크기") { model.executeDirect(.zoom) }.keyboardShortcut("e")
                Button(model.session.minimized.isEmpty ? (model.multiple ? "선택 외 창 최소화" : "다른 창 최소화") : "다른 창 복원") {
                    model.executeDirect(.concentrate)
                }.keyboardShortcut("f")
            }
            Button("이 화면의 창 나란히 정리") { model.executeDirect(.spread) }.keyboardShortcut("t")
            Button("모든 창을 이 화면으로") { model.executeDirect(.gather) }
            Button("Mission Control",action:model.openMissionControl)
            Divider()
            Button("저장한 배치…") { model.openLibrary() }.keyboardShortcut("b").disabled(model.library.isEmpty)
            Button("선택한 창 배치 저장…") { model.beginSave() }.keyboardShortcut("s").disabled(!model.multiple)
            Button("배치 기록…") { model.hold = false; model.page = .timeline }.keyboardShortcut("y")
            Button("새로고침") { model.refresh() }.disabled(model.demo).keyboardShortcut("r")
            Divider()
            Button("설정…",action:model.openSettings).keyboardShortcut(",")
            Button("사용법") { model.hold = false; model.page = .guide }.keyboardShortcut("/")
            Button("업데이트 확인…",action:model.checkUpdates)
            Button("DachsDeck에 관하여") { model.cancel(); AboutPanel.show() }
            Divider()
            Button("DachsDeck 종료") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: { Image(systemName:"ellipsis").font(.system(size:15)).frame(width:28,height:28) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.primary).accessibilityLabel("메뉴")
    }
}

struct WindowInspector:View {
    @ObservedObject var model:DeckModel
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("별명과 크기").font(.system(size:16,weight:.semibold))
                Spacer()
            }
            if let row = model.rows.first(where:{ $0.id == model.aliasID }) {
                HStack {
                    ItemIcon(row:row)
                    VStack(alignment:.leading) {
                        Text(row.app).fontWeight(.semibold)
                        Text(row.title).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted)
                    }
                }
                Color.line.frame(height:1)
                HStack {
                    Text("별명").frame(width:53,alignment:.leading)
                    LiveField(text:$model.aliasText,prompt:"원래 제목으로 표시",label:"별명",bezel:true,focused:!model.testing,
                              submit:model.saveAlias,command:{ model.processKey($0,composing:false) })
                    Button("별명 저장",action:model.saveAlias)
                }
                HStack {
                    Text("앱 번호").frame(width:53,alignment:.leading)
                    ForEach(1...9,id:\.self) { n in
                        let used = model.favorite(row) == n
                        PadButton("앱 번호 \(n)",active:used,solid:true,action:{ model.bookmark(row,number:used ? nil : n) }) {
                            Text(String(n)).frame(width:36,height:28)
                        }.help(model.slots[n]?.name ?? "비어 있음")
                    }
                }
                Text("번호는 계속 저장됩니다. 별명은 창을 닫거나 DachsDeck을 종료하면 사라집니다.")
                    .font(.system(size:12)).foregroundStyle(Color.muted)
                Color.line.frame(height:1)
                HStack {
                    Text("크기").frame(width:53,alignment:.leading)
                    TextField("너비",text:$model.widthText).frame(width:83)
                    Text("×")
                    TextField("높이",text:$model.heightText).frame(width:83)
                    Text("pt")
                    Spacer()
                    Menu("자주 쓰는 크기") {
                        ForEach([CGSize(width:800,height:600),CGSize(width:1280,height:720),CGSize(width:1920,height:1080)],id:\.width) { size in
                            Button("\(Int(size.width)) × \(Int(size.height))") {
                                model.widthText = String(Int(size.width))
                                model.heightText = String(Int(size.height))
                            }
                        }
                    }.fixedSize()
                    Button("크기 적용",action:model.resizeWindow).disabled(row.full)
                }.textFieldStyle(.roundedBorder).onSubmit { if !row.full { model.resizeWindow() } }
                Text(model.message).foregroundStyle(Color.accent).frame(height:32)
            } else { Text("창을 찾을 수 없습니다") }
        }.frame(width:540).padding(28)
    }
}

struct TimelineView:View {
    @ObservedObject var model:DeckModel
    @LocalState private var index:Int?
    private var position:Int { index ?? max(0,model.undoStack.count-1) }
    var body:some View {
        VStack(spacing:0) {
            HStack {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("배치 기록").font(.system(size:16,weight:.semibold))
                Spacer()
                Text("최근 \(model.undoStack.count)회  ·  앱 종료 시 삭제").foregroundStyle(Color.muted)
            }.padding(.horizontal,24).frame(height:65)
            Color.line.frame(height:1)
            if model.undoStack.isEmpty {
                ContentUnavailableView("배치 기록 없음",systemImage:"clock.arrow.circlepath",
                                       description:Text("창을 배치하면 이전 위치가 여기에 표시됩니다."))
            } else {
                let moves = model.timeline(at:position)
                HStack(spacing:0) {
                    ScrollView {
                        VStack(spacing:4) {
                            ForEach(model.undoStack.indices.reversed(),id:\.self) { i in
                                let changes = model.undoStack[i]
                                PadButton("배치 \(i+1) 이전 보기",active:i == position,action:{ index = i }) {
                                    VStack(alignment:.leading,spacing:6) {
                                        HStack {
                                            Text("\(model.undoStack.count-i)단계 전").fontWeight(.semibold)
                                            Spacer()
                                            if let date = changes.first?.timestamp {
                                                Text(date,format:.dateTime.hour().minute().second()).monospacedDigit()
                                            }
                                        }
                                        Text(changes.map(\.window.app).joined(separator:" · ")).lineLimit(1).font(.system(size:12))
                                    }.padding(13)
                                }
                            }
                        }.padding(12)
                    }.frame(width:285)
                    Color.line.frame(width:1)
                    VStack(alignment:.leading,spacing:16) {
                        Text("복원할 창 \(moves.count)개").font(.system(size:16,weight:.semibold))
                        HStack(spacing:12) {
                            ForEach(model.screens.filter { screen in
                                moves.contains { Display.best(for:$0.target,in:model.screens)?.id == screen.id }
                            }) { screen in
                                VStack {
                                    Miniature(screen:screen,moves:moves,screens:model.screens)
                                    Text(screen.name).foregroundStyle(Color.muted).lineLimit(1)
                                }
                            }
                        }.frame(height:210)
                        ScrollView {
                            ForEach(moves,id:\.window.id) { move in
                                HStack {
                                    ItemIcon(row:move.window,size:21)
                                    Text(model.name(move.window)).lineLimit(1)
                                    Spacer()
                                    Text("\(Int(move.target.width)) × \(Int(move.target.height))").monospacedDigit().foregroundStyle(Color.muted)
                                }
                            }
                        }
                    }.padding(24).frame(maxWidth:.infinity)
                }
                Color.line.frame(height:1)
                HStack {
                    Text("닫힌 창과 연결이 끊긴 모니터는 제외됩니다.").foregroundStyle(Color.muted)
                    Spacer()
                    PadButton("이 시점으로 복원",primary:true,action:{ model.restore(at:position) }) {
                        Text("이 시점으로 복원").fontWeight(.semibold).padding(.horizontal,18).frame(height:34)
                    }.disabled(moves.isEmpty)
                }.padding(.horizontal,24).frame(height:60)
            }
        }
        // Trimming the oldest entry shifts every index. Fall back to the latest instead of another entry.
        .onChange(of:model.undoStack.first?.first?.timestamp) { index = nil }
    }
}

struct Miniature:View {
    var screen:Display
    var moves:[Placement]
    var screens:[Display]
    var body:some View {
        GeometryReader { geo in
            let x = geo.size.width / screen.work.width, y = geo.size.height / screen.work.height
            ZStack(alignment:.topLeading) {
                Color.primary.opacity(0.07)
                ForEach(moves.reversed(),id:\.window.id) { move in
                    if Display.best(for:move.target,in:screens)?.id == screen.id {
                        let rect = move.target
                        RoundedRectangle(cornerRadius:5).fill(Color.accent.opacity(0.22))
                            .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(Color.accent))
                            .overlay(ItemIcon(row:move.window,size:22))
                            .frame(width:rect.width*x,height:rect.height*y)
                            .offset(x:(rect.minX-screen.work.minX)*x,y:(rect.minY-screen.work.minY)*y)
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius:7))
        }.aspectRatio(screen.work.width/screen.work.height,contentMode:.fit)
    }
}
