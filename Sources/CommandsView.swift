import SwiftUI

struct CommandsView: View {
    @ObservedObject var model: DeckModel
    @LocalState private var highlight: PointerDirection?
    @LocalState private var resetting: InputReset?
    @LocalState private var query = ""
    private var map: CommandMap { model.commands }
    private var tab: InputTab { model.inputTab }
    private var isScroll: Bool { tab == .scroll }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("단축키와 제스처").font(.system(size:20,weight:.bold))
                if model.demo { Text("체험").foregroundStyle(Color.accent) }
                Spacer()
                if tab != .mac {
                    let title = isScroll ? "스크롤 방향 분리" : "추가 단축키와 제스처"
                    Text(title).foregroundStyle(Color.muted)
                    Toggle(title,isOn:Binding(get:{ isScroll ? model.scroll.enabled : map.enabled },set:{ on in
                        resetting = nil
                        if isScroll { model.changeInputs { $0.scroll.enabled = on } }
                        else { model.changeCommands { $0.enabled = on } }
                    })).toggleStyle(.switch).labelsHidden().controlSize(.small)
                }
            }.padding(.horizontal,22).frame(height:62)
            Color.line.frame(height:1)
            HStack(spacing:12) {
                Picker("입력 방식",selection:$model.inputTab) {
                    ForEach(InputTab.allCases,id:\.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented).labelsHidden().frame(width:396)
                    .onChange(of:model.inputTab) { _,_ in
                        model.recording = nil; model.message = ""; resetting = nil; query = ""; model.lastScroll = nil
                    }
                Spacer()
                if tab == .shortcuts {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                        TextField("기능 또는 키 검색",text:$query).textFieldStyle(.plain).disabled(model.recording != nil)
                        if !query.isEmpty {
                            GlyphButton(name:"xmark.circle",title:"검색 지우기",size:20,action:{ query = "" })
                        }
                    }.padding(.horizontal,10).frame(width:245,height:31)
                        .background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                } else {
                    Text(tab == .gestures ? "왼쪽에서 드래그로 연습하고 오른쪽에서 기능을 고르세요." :
                            isScroll ? "Mac의 스크롤 방향을 기준으로 기기별로 설정하세요." : "시스템 단축키와 트랙패드 동작 안내")
                        .font(.system(size:12.5)).foregroundStyle(Color.muted)
                }
            }.padding(.horizontal,26).frame(height:53)
            switch tab {
            case .shortcuts: keyboard
            case .gestures: gestures
            case .scroll: ScrollSettingsView(model:model)
            case .mac: NativeKeysView(model:model)
            }
            Color.line.frame(height:1)
            footer
        }.onChange(of:model.recording) { _,value in if value != nil { resetting = nil } }
    }

    private var footer: some View {
        HStack(spacing:10) {
            if let move = model.transferKey {
                Text("\(move.key.label)  ‘\(move.source.title(model.library))’에서 ‘\(move.target.title(model.library))’로 옮길까요?")
                    .lineLimit(2).foregroundStyle(Color.warm)
                Spacer()
                small("취소") { model.goBack() }
                small("연결 옮기기") { model.confirmTransfer() }
            } else if let scope = resetting {
                Text(scope.rawValue + " · 현재 설정을 변경할까요?").foregroundStyle(Color.warm)
                Spacer()
                small("취소") { resetting = nil }
                small("확인") { model.resetInputs(scope); resetting = nil; query = "" }
            } else {
                Text(status).font(.system(size:12)).lineLimit(2)
                    .foregroundStyle(!model.message.isEmpty || (!isScroll && !model.failedKeys.isEmpty) ? Color.warm : Color.muted)
                Spacer(minLength:4)
                if !model.access && !model.demo && tab == .shortcuts {
                    small("권한 설정") { model.request() }
                }
                if model.previousInput != nil {
                    small("변경 취소") { model.undoInputChange() }
                }
                Menu {
                    if tab != .mac { Button(InputReset.tab.rawValue) { confirm(.tab) } }
                    Button(InputReset.all.rawValue) { confirm(.all) }
                    Divider()
                    Button(InputReset.system.rawValue) { confirm(.system) }
                } label: { Text("기본값 복원") }.fixedSize()
                PadButton("완료",primary:true,action:{ model.recording = nil; model.goBack() }) {
                    Text("완료").fontWeight(.semibold).frame(width:68,height:31)
                }
            }
        }.padding(.horizontal,24).frame(height:60)
    }
    private func confirm(_ scope:InputReset) {
        model.recording = nil
        resetting = scope
    }
    private func small(_ title:String, action:@escaping () -> Void) -> some View {
        PadButton(title,solid:true,action:action) { Text(title).padding(.horizontal,12).frame(height:31) }
    }

    private var status: String {
        if !model.message.isEmpty { return model.message }
        if model.recording != nil { return "보조 키(⌃ ⌥ ⇧ ⌘) 두 개 이상과 다른 키를 누르세요. Esc로 취소합니다." }
        if model.demo { return "체험에서는 예시 창에만 적용합니다. 변경한 연결은 저장되지 않습니다." }
        if isScroll { return "끄거나 앱을 종료하면 두 기기 모두 Mac의 원래 스크롤 방향으로 돌아갑니다." }
        if tab == .mac { return "macOS의 시스템 설정은 변경하지 않습니다." }
        if model.paused { return "일시 중지 상태입니다. 메뉴 막대에서 다시 켜세요." }
        if !model.failedKeys.isEmpty { return "단축키 충돌  " + model.failedKeys.joined(separator:"  ") }
        if !model.access { return "창 전환, 단축키 보기와 방향 제스처에는 손쉬운 사용 권한이 필요해요." }
        if !map.enabled { return "추가 단축키와 제스처는 꺼져 있습니다. 기본 단축키는 별도로 적용됩니다." }
        return "앱을 종료하면 연결이 해제됩니다. 다음 실행 때 자동으로 등록합니다."
    }

    private var keyboard: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                let all = [DeckCommand.gesture] + DeckCommand.all(model.library)
                let matches = all.filter { model.bindingMatches(query,title:$0.title(model.library),key:map.keys[$0]?.label) }
                if !basicMatches.isEmpty { basics }
                if guideMatches { shortcutGuide }
                if !query.isEmpty {
                    grid("검색 결과",matches)
                    if matches.isEmpty && basicMatches.isEmpty && !guideMatches {
                        Text("일치하는 기능이나 단축키가 없습니다.").foregroundStyle(Color.muted).frame(maxWidth:.infinity).padding(.top,60)
                    }
                } else {
                    let active = all.filter { map.keys[$0] != nil }
                    grid("추가 단축키  ·  \(active.count)",active)
                    grid("창 이동과 전환",([DeckCommand.gesture] + DeckCommand.movement).filter { map.keys[$0] == nil })
                    grid("즐겨찾기",DeckCommand.favorites.filter { map.keys[$0] == nil })
                    grid("창 배치",DeckCommand.tiling.filter { map.keys[$0] == nil })
                    grid("패널과 설정",DeckCommand.general.filter { map.keys[$0] == nil })
                    grid("저장한 조합 즉시 배치",model.library.map { DeckCommand.workset($0.id) }.filter { map.keys[$0] == nil })
                }
            }.padding(.horizontal,26).padding(.bottom,18)
        }
    }
    private var basicMatches:[String] {
        let inputs = model.inputs
        return [("창 검색",inputs.search.rawValue),("창 전환",inputs.cycle.rawValue),("다시 찾기",inputs.rescue ? "⌃⌥R" : "사용 안 함")]
            .filter { model.bindingMatches(query,title:$0.0,key:$0.1) }.map { $0.0 }
    }
    private func input<T>(_ field:WritableKeyPath<InputSettings,T>) -> Binding<T> {
        Binding(get:{ model.inputs[keyPath:field] },set:{ value in model.changeInputs { $0[keyPath:field] = value } })
    }
    private var guideMatches: Bool {
        model.bindingMatches(query,title:"⌘ 길게 눌러 단축키 보기 현재 앱과 Mac 기본 단축키 커맨드",key:"⌘")
    }
    private var shortcutGuide: some View {
        HStack(spacing:12) {
            Toggle("⌘ 길게 눌러 단축키 보기",isOn:input(\.guideEnabled)).toggleStyle(.switch).controlSize(.small)
            Text("현재 앱과 Mac 기본 단축키를 함께 표시합니다. ⌘를 놓으면 닫힙니다.")
                .font(.system(size:12)).foregroundStyle(Color.muted)
            Spacer(minLength:0)
            if model.inputs.guideEnabled && !model.access && !model.demo {
                Text("손쉬운 사용 필요").font(.system(size:12)).foregroundStyle(Color.warm)
            }
        }.padding(.horizontal,14).frame(height:42).background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:6))
    }
    private var basics: some View {
        VStack(alignment:.leading,spacing:7) {
            Text("기본 단축키  ·  ⌘Tab을 선택하면 Mac 앱 전환을 닥스덱 창 전환으로 대체합니다.")
                .font(.system(size:12.5,weight:.medium)).foregroundStyle(Color.accent)
            HStack(spacing:22) {
                if basicMatches.contains("창 검색") {
                    Picker("창 검색",selection:input(\.search)) {
                        ForEach(SearchKey.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.frame(width:206)
                }
                if basicMatches.contains("창 전환") {
                    Picker("창 전환",selection:input(\.cycle)) {
                        ForEach(CycleKey.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.frame(width:210)
                }
                if basicMatches.contains("다시 찾기") {
                    Toggle("다시 찾기  ⌃⌥R",isOn:input(\.rescue)).toggleStyle(.switch).controlSize(.small)
                }
                Spacer()
                if model.inputs.search != .space || model.inputs.cycle != .option || !model.inputs.rescue {
                    GlyphButton(name:"arrow.counterclockwise",title:"기본 단축키 3개 복원",size:23,action:{
                        model.changeInputs { $0.search = .space; $0.cycle = .option; $0.rescue = true }
                    })
                }
            }.padding(.horizontal,14).frame(height:42).background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:6))
        }
    }
    @ViewBuilder
    private func grid(_ title:String,_ commands:[DeckCommand]) -> some View {
        if !commands.isEmpty {
            VStack(alignment:.leading,spacing:7) {
                Text(title).foregroundStyle(Color.accent).font(.system(size:12.5,weight:.semibold))
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:4) {
                    ForEach(commands,id:\.self) { cmd in
                        HStack(spacing:8) {
                            if case .tile(let tile) = cmd { TileIcon(tiles:[tile]).foregroundStyle(Color.muted) }
                            if case .workset = cmd { Image(systemName:"bookmark").foregroundStyle(Color.accent) }
                            Text(cmd.title(model.library)).lineLimit(1)
                            Spacer(minLength:4)
                            recorder(cmd)
                        }.padding(.horizontal,12).frame(height:39)
                            .background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:6))
                    }
                }
            }
        }
    }
    private func recorder(_ cmd:DeckCommand) -> some View {
        let key = map.keys[cmd]
        let capturing = model.recording == cmd
        let conflict = key.map { model.failedKeys.contains($0.label) } ?? false
        return HStack(spacing:3) {
            PadButton("단축키 지정 · " + cmd.title(model.library),active:capturing,solid:true,action:{
                resetting = nil
                model.message = ""
                model.recording = capturing ? nil : cmd
            }) {
                Text(capturing ? "키 입력…" : key?.label ?? "지정")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(conflict ? Color.warm : capturing ? .accent : key == nil ? .muted : .primary)
                    .padding(.horizontal,11).frame(minWidth:84,minHeight:27)
            }
            if key != CommandMap().keys[cmd] {
                GlyphButton(name:"arrow.counterclockwise",title:"이 기능의 기본값 복원",size:23,action:{ model.restoreKey(cmd) })
            }
            if key != nil {
                GlyphButton(name:"xmark.circle",title:"단축키 해제",size:23,action:{ model.changeCommands { $0.keys[cmd] = nil } })
            } else { Color.clear.frame(width:23,height:23) }
        }
    }

    private var gestures: some View {
        HStack(spacing:28) {
            VStack(alignment:.leading,spacing:11) {
                HStack {
                    Text("제스처 시작 키").fontWeight(.medium)
                    Spacer()
                    recorder(.gesture)
                }
                DirectionPad(map:map,library:model.library,selected:highlight,practice:true)
                    .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Color.line))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0)
                        .onChanged { value in
                            highlight = PointerDirection.from(drag:value.translation)
                        }
                        .onEnded { value in
                            highlight = nil
                            guard let direction = PointerDirection.from(drag:value.translation) else {
                                model.feedback("연습 · 시작 지점에서 놓으면 취소됩니다.")
                                return
                            }
                            let title = map.directions[direction]?.title(model.library) ?? "미지정"
                            model.feedback("연습  \(direction.arrow)  \(title) · 실제 창은 그대로예요.")
                        })
                Text("시작 키를 누른 채 마우스나 트랙패드로 포인터를 움직이고, 키를 놓아 실행하세요. 시작 지점으로 돌아오면 취소됩니다.")
                    .font(.system(size:12.5)).foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            }.frame(width:405)
            VStack(spacing:0) {
                ForEach(PointerDirection.clockwise,id:\.self) { direction in
                    let command = map.directions[direction]
                    HStack(spacing:12) {
                        Text(direction.arrow).font(.system(size:17)).foregroundStyle(highlight == direction ? Color.accent : Color.muted)
                            .frame(width:23)
                        Menu {
                            Button("미지정") { assign(nil,to:direction) }
                            Divider()
                            group("즐겨찾기",DeckCommand.favorites,direction)
                            group("창 배치",DeckCommand.tiling,direction)
                            group("창 이동과 전환",DeckCommand.movement,direction)
                            group("패널과 설정",DeckCommand.general,direction)
                            if !model.library.isEmpty {
                                group("저장한 조합 즉시 배치",model.library.map { .workset($0.id) },direction)
                            }
                        } label: {
                            Text(command?.title(model.library) ?? "미지정").lineLimit(1)
                        }.menuStyle(.borderlessButton).frame(maxWidth:.infinity,alignment:.leading)
                        if let command, let key = map.keys[command] {
                            Text(key.label).font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted)
                        }
                    }.padding(.horizontal,10).frame(height:30)
                        .background(Color.primary.opacity(highlight == direction ? 0.13 : 0.045),in:RoundedRectangle(cornerRadius:6))
                        .frame(height:35).contentShape(Rectangle())
                        .onHover { hover in if hover { highlight = direction } else if highlight == direction { highlight = nil } }
                }
                Color.line.frame(height:1).padding(.vertical,9)
                HStack {
                    Text("메뉴 막대 아이콘에서 드래그")
                    Spacer()
                    Toggle("메뉴 막대에서 드래그",isOn:Binding(get:{ map.menuDrag },set:{ on in
                        model.changeCommands { $0.menuDrag = on }
                    })).toggleStyle(.switch).labelsHidden().controlSize(.small)
                }.disabled(model.demo)
            }
        }.padding(.horizontal,26).padding(.bottom,10).frame(maxHeight:.infinity)
    }
    private func group(_ title:String,_ list:[DeckCommand],_ direction:PointerDirection) -> some View {
        Menu(title) {
            ForEach(list,id:\.self) { cmd in
                Button { assign(cmd,to:direction) } label: {
                    if cmd == map.directions[direction] { Label(cmd.title(model.library),systemImage:"checkmark") }
                    else { Text(cmd.title(model.library)) }
                }
            }
        }
    }
    private func assign(_ cmd:DeckCommand?,to direction:PointerDirection) {
        model.changeCommands { $0.directions[direction] = cmd }
    }
}
