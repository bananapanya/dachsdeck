import SwiftUI

struct CommandsView: View {
    @ObservedObject var model: DeckModel
    @LocalState private var highlight: PointerDirection?
    @LocalState private var resetting: InputReset?
    @LocalState private var query = ""
    private var map: CommandMap { model.commands }
    private var tab: InputTab { model.inputTab }
    private var isScroll: Bool { tab == .scroll }
    private var isRemap: Bool { tab == .remap }
    private var heading: String {
        switch tab {
        case .gestures: return "방향별 동작"
        case .scroll: return "기기별 스크롤 방향"
        case .remap: return "키보드의 키 바꾸기"
        default: return "macOS 기본 단축키와 제스처"
        }
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                if tab == .shortcuts {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                        LiveField(text:$query,prompt:"기능 또는 키 검색",command:{ model.processKey($0,composing:false) })
                            .disabled(model.capturingKey)
                        if !query.isEmpty {
                            GlyphButton(name:"xmark.circle",title:"검색 지우기",size:20,action:{ query = "" })
                        }
                    }.padding(.horizontal,10).frame(width:285,height:31)
                        .background(Color.surface,in:RoundedRectangle(cornerRadius:7))
                } else {
                    Text(heading)
                        .font(.system(size:15,weight:.semibold))
                }
                Spacer()
                if tab != .mac {
                    let title = isScroll ? "기기별 설정 사용" : isRemap ? "키 바꾸기 사용" : "배치 단축키와 제스처"
                    Toggle(title,isOn:Binding(get:{ isScroll ? model.scroll.enabled : isRemap ? model.inputs.remap.enabled : map.enabled },set:{ on in
                        resetting = nil
                        if isScroll { model.changeInputs { $0.scroll.enabled = on } }
                        else if isRemap { model.changeInputs { $0.remap.enabled = on } }
                        else { model.changeCommands { $0.enabled = on } }
                    })).toggleStyle(.switch).controlSize(.small)
                }
            }.padding(.horizontal,26).frame(height:58)
            switch tab {
            case .shortcuts: keyboard
            case .gestures: gestures
            case .scroll: ScrollSettingsView(model:model)
            case .remap: RemapSettingsView(model:model)
            case .mac: NativeKeysView(model:model)
            }
            Color.line.frame(height:1)
            footer
        }.onChange(of:model.capturingKey) { _,capturing in if capturing { resetting = nil } }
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
                    .foregroundStyle(!model.message.isEmpty || (!isScroll && !isRemap && !model.failedKeys.isEmpty) ? Color.warm : Color.muted)
                Spacer(minLength:4)
                if !model.access && !model.demo && tab == .shortcuts {
                    small("권한 설정") { model.request() }
                }
                if tab != .mac, model.previousInput != nil {
                    small("변경 취소") { model.undoInputChange() }
                }
                if tab != .mac {
                    Menu {
                        Button(InputReset.tab.rawValue) { confirm(.tab) }
                        Button(InputReset.all.rawValue) { confirm(.all) }
                        Divider()
                        Button(InputReset.system.rawValue) { confirm(.system) }
                    } label: { Text("기본값 복원") }.fixedSize()
                }
                PadButton("완료",primary:true,action:{ model.recording = nil; model.goBack() }) {
                    Text("완료").fontWeight(.semibold).frame(width:68,height:31)
                }
            }
        }.padding(.horizontal,24).frame(height:58).background(Color.chrome)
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
        if let slot = model.basicRecording { return slot.rule + " · Esc 취소" }
        if model.recording != nil { return "⌃ ⌥ ⇧ ⌘ 중 두 개 이상과 다른 키 입력 · Esc 취소" }
        if model.demo { return "예시 모드 · 변경 사항은 저장되지 않습니다" }
        if tab == .mac { return "트랙패드 동작은 시스템 설정에 따라 다릅니다." }
        if isRemap { return "끄면 바로 원래 키로 돌아갑니다." }
        if model.paused { return "단축키와 스크롤 일시 중지됨" }
        if isScroll { return "끄면 macOS 스크롤 설정으로 돌아갑니다." }
        if !model.failedKeys.isEmpty { return "등록 실패  " + model.failedKeys.joined(separator:"  ") }
        if !model.access { return "권한 필요" }
        if !map.enabled { return "배치 단축키와 제스처 꺼짐" }
        return ""
    }

    private var keyboard: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                let all = [DeckCommand.gesture] + DeckCommand.all(model.library)
                let matches = all.filter { model.bindingMatches(query,title:$0.title(model.library),key:map.keys[$0]?.label) }
                if let rival = model.rival, !model.demo { sharing(rival) }
                if !basicMatches.isEmpty { basics }
                if guideMatches { shortcutGuide }
                if !query.isEmpty {
                    grid("검색 결과",matches)
                    if matches.isEmpty && basicMatches.isEmpty && !guideMatches {
                        Text("일치하는 기능이나 단축키가 없습니다.").foregroundStyle(Color.muted).frame(maxWidth:.infinity).padding(.top,60)
                    }
                } else {
                    let active = all.filter { map.keys[$0] != nil }
                    grid("지정한 단축키",active)
                    grid("창 이동과 전환",([DeckCommand.gesture] + DeckCommand.movement).filter { map.keys[$0] == nil })
                    grid("앱 번호",DeckCommand.favorites.filter { map.keys[$0] == nil })
                    grid("창 배치",DeckCommand.tiling.filter { map.keys[$0] == nil })
                    grid("패널과 설정",DeckCommand.general.filter { map.keys[$0] == nil })
                    grid("저장한 배치 실행",model.library.map { DeckCommand.workset($0.id) }.filter { map.keys[$0] == nil })
                }
            }.padding(.horizontal,26).padding(.bottom,18)
        }
    }
    private var basicMatches:[BasicSlot] {
        BasicSlot.allCases.filter { model.bindingMatches(query,title:$0.title,key:model.inputs.label($0)) }
    }
    private func input<T>(_ field:WritableKeyPath<InputSettings,T>) -> Binding<T> {
        Binding(get:{ model.inputs[keyPath:field] },set:{ value in model.changeInputs { $0[keyPath:field] = value } })
    }
    private var guideMatches: Bool {
        model.bindingMatches(query,title:"왼쪽 ⌘ 길게 눌러 단축키 보기 현재 앱과 Mac 기본 단축키 검색 실행 커맨드",key:"⌘")
    }
    private var shortcutGuide: some View {
        HStack(spacing:12) {
            Toggle("왼쪽 ⌘ 길게 눌러 단축키 보기",isOn:input(\.guideEnabled)).toggleStyle(.switch).controlSize(.small)
            Text("앱 메뉴와 macOS 단축키 검색 및 실행")
                .font(.system(size:12)).foregroundStyle(Color.muted)
            Spacer(minLength:0)
            if model.inputs.guideEnabled && !model.access && !model.demo {
                Text("권한 필요").font(.system(size:12)).foregroundStyle(Color.warm)
            }
        }.padding(.horizontal,14).frame(height:42).background(Color.surface,in:RoundedRectangle(cornerRadius:6))
    }
    private func sharing(_ rival:String) -> some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:3) {
                Text("\(rival) 앱이 실행 중입니다").fontWeight(.medium)
                Text(model.keysShared ? "같은 키를 두 앱이 함께 받으면 창이 두 번 움직일 수 있습니다." :
                     "겹치지 않도록 ⌃⌥ 방향키 같은 기본 배치 키를 쉬고 있습니다. \(rival) 앱을 종료하면 바로 켜집니다.")
                    .font(.system(size:12)).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            Toggle("그래도 사용",isOn:Binding(get:{ model.keysShared },set:{ model.configure(\.shareKeys,$0) })).toggleStyle(.switch).controlSize(.small)
        }.padding(14).background(Color.surface,in:RoundedRectangle(cornerRadius:6))
    }
    private var basics: some View {
        VStack(alignment:.leading,spacing:7) {
            Text("기본 단축키")
                .font(.system(size:12.5,weight:.semibold))
            HStack(spacing:4) {
                ForEach(basicMatches,id:\.self) { slot in
                    HStack(spacing:8) {
                        Text(slot.title).lineLimit(1)
                        Spacer(minLength:4)
                        basicRecorder(slot)
                    }.padding(.horizontal,12).frame(maxWidth:.infinity).frame(height:42)
                        .background(Color.surface,in:RoundedRectangle(cornerRadius:6))
                }
            }
        }
    }
    @ViewBuilder
    private func grid(_ title:String,_ commands:[DeckCommand]) -> some View {
        if !commands.isEmpty {
            VStack(alignment:.leading,spacing:7) {
                Text(title).font(.system(size:12.5,weight:.semibold))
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
        return keyButton(cmd.title(model.library),key?.label,capturing:capturing,changed:key != CommandMap().keys[cmd],
                         tint:conflict ? .warm : model.withheld(cmd) ? .faint : nil,
                         record:{ model.recording = capturing ? nil : cmd },
                         restore:{ model.restoreKey(cmd) },
                         clear:{ model.changeCommands { $0.keys[cmd] = nil } })
    }
    private func basicRecorder(_ slot:BasicSlot) -> some View {
        let key = model.inputs.chord(slot), label = model.inputs.label(slot)
        let capturing = model.basicRecording == slot
        return keyButton(slot.title,key == nil ? nil : label,capturing:capturing,changed:key != InputSettings().chord(slot),
                         tint:model.failedKeys.contains(label) ? .warm : nil,
                         record:{ if capturing { model.recording = nil } else { model.beginRecording(slot) } },
                         restore:{ model.changeInputs { $0.restore(slot) } },
                         clear:{ model.changeInputs { $0.set(slot,nil) } })
    }
    private func keyButton(_ title:String,_ label:String?,capturing:Bool,changed:Bool,tint:Color?,
                           record:@escaping () -> Void,restore:@escaping () -> Void,clear:@escaping () -> Void) -> some View {
        HStack(spacing:3) {
            PadButton("단축키 지정 · " + title,active:capturing,solid:true,action:{
                resetting = nil
                model.message = ""
                record()
            }) {
                Text(capturing ? "키 입력…" : label ?? "지정")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(tint ?? (capturing ? .accent : label == nil ? .muted : .primary))
                    .padding(.horizontal,11).frame(minWidth:84,minHeight:27)
            }
            if changed {
                GlyphButton(name:"arrow.counterclockwise",title:"이 기능의 기본값 복원",size:23,action:restore)
            }
            if label != nil {
                GlyphButton(name:"xmark.circle",title:"단축키 해제",size:23,action:clear)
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
                                model.feedback("연습 취소")
                                return
                            }
                            let title = map.directions[direction]?.title(model.library) ?? "미지정"
                            model.feedback("연습  \(direction.arrow)  \(title)")
                        })
                Text("시작 키를 누른 채 이동한 뒤 놓으면 실행됩니다. 중앙으로 돌아오면 취소됩니다.")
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
                            group("앱 번호",DeckCommand.favorites,direction)
                            group("창 배치",DeckCommand.tiling,direction)
                            group("창 이동과 전환",DeckCommand.movement,direction)
                            group("패널과 설정",DeckCommand.general,direction)
                            if !model.library.isEmpty {
                                group("저장한 배치 실행",model.library.map { .workset($0.id) },direction)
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
