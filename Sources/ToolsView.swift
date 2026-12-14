import SwiftUI

struct WindowToolsMenu:View {
    @ObservedObject var model:DeckModel
    var body:some View {
        Menu {
            if let row = model.current {
                Button("별명과 창 크기…  ⌘I") { model.inspect(row) }
                Button("확대 / 원래 크기  ⌘E") { model.executeDirect(.zoom) }
                Menu("방향으로 전환  ⌘⇧") {
                    ForEach(Compass.allCases,id:\.self) { side in
                        Button(side.rawValue) { model.executeDirect(.neighbor(side)) }
                    }
                }
            }
            if let row = model.current {
                Divider()
                let target = model.multiple ? "선택한 그룹" : row.app
                Button(target + " 창 접기") { model.manageGroup(row,collapse:true) }
                Button(target + " 창 펼치기") { model.manageGroup(row,collapse:false) }
            }
            Menu("즐겨찾기  ⌥1–9") {
                ForEach(1...9,id:\.self) { number in
                    let row = model.rows.first { $0.id == model.session.favorites[number] }
                    Button("\(number)   " + (row.map { model.name($0) } ?? "비어 있음")) {
                        model.executeDirect(.favorite(number))
                    }.disabled(row == nil)
                }
            }
            Divider()
            Button(model.session.minimized.isEmpty ? (model.multiple ? "선택한 그룹만 사용  ⌘F" : "이 창만 사용  ⌘F") : "집중 모드 종료  ⌘F") {
                model.executeDirect(.concentrate)
            }
            Button("모든 창을 포인터 화면으로 모으기") { model.executeDirect(.gather) }
            Button("배치 이력 보기  ⌘Y") { model.hold = false; model.page = .timeline }
            Divider()
            Button("현재 작업 공간 저장…") { model.beginSave(profile:true) }.disabled(!model.multiple)
            Button("저장한 조합과 작업 공간…  ⌘B") { model.openLibrary() }
        } label: {
            Label(model.session.minimized.isEmpty ? "창 도구" : "집중 중",systemImage:"rectangle.3.group")
        }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(Color.accent)
    }
}

struct WindowInspector:View {
    @ObservedObject var model:DeckModel
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("별명과 창 크기").font(.system(size:20,weight:.bold))
                Spacer()
                BannerIcon(size:36)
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
                    TextField("원래 제목으로 표시",text:$model.aliasText).textFieldStyle(.roundedBorder)
                        .onSubmit { model.saveAlias() }
                    Button("별명 저장",action:model.saveAlias)
                }
                HStack {
                    Text("즐겨찾기")
                    ForEach(1...9,id:\.self) { n in
                        let used = model.favorite(row) == n
                        PadButton("즐겨찾기 \(n)",active:used,solid:true,action:{ model.bookmark(row,number:used ? nil : n) }) {
                            Text(String(n)).frame(width:36,height:28)
                        }.help(model.rows.first(where:{ $0.id == model.session.favorites[n] }).map { model.name($0) } ?? "비어 있음")
                    }
                }
                Text("별명과 즐겨찾기는 이 창이 열려 있는 동안 유지됩니다. 번호를 다시 누르면 해제합니다.")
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
                }.textFieldStyle(.roundedBorder)
                Text(model.message).foregroundStyle(Color.accent).frame(height:32)
            } else { Text("이 창을 다시 찾을 수 없어요") }
        }.frame(width:540).padding(28).background(Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:15))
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
                Text("배치 이력").font(.system(size:20,weight:.bold))
                Spacer()
                Text("최근 \(model.undoStack.count)회  ·  이번 실행 동안만 보관").foregroundStyle(Color.muted)
            }.padding(.horizontal,24).frame(height:65)
            Color.line.frame(height:1)
            if model.undoStack.isEmpty {
                ContentUnavailableView("아직 배치 이력이 없어요",systemImage:"clock.arrow.circlepath",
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
                    Text("닫힌 창과 분리된 화면은 건너뜁니다. 복원한 배치도 ⌘Z로 되돌릴 수 있습니다.").foregroundStyle(Color.muted)
                    Spacer()
                    PadButton("이 시점으로 복원",primary:true,action:{ model.restore(at:position) }) {
                        Text("이 시점으로 복원").fontWeight(.semibold).padding(.horizontal,18).frame(height:34)
                    }.disabled(moves.isEmpty)
                }.padding(.horizontal,24).frame(height:60)
            }
        }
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
