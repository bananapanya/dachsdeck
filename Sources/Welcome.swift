import SwiftUI

struct RootView: View {
    @ObservedObject var model: DeckModel
    static let width: CGFloat = 880
    static let height: CGFloat = 556
    var body: some View {
        Group {
            if model.useStage { SwitchStage(model:model) }
            else { pages }
        }
    }
    private var pages:some View {
        ZStack {
            Color.paper
            switch model.page {
            case .welcome: Intro(model:model)
            case .deck: DeckView(model:model)
            case .guide: Guide(model:model)
            case .settings, .rules, .commands, .advanced: SettingsView(model:model)
            case .library: LibraryView(model:model)
            case .nameSet: NameSetView(model:model)
            case .timeline: TimelineView(model:model)
            case .inspector: WindowInspector(model:model)
            }
        }.frame(width:Self.width,height:Self.height)
            .font(.system(size:13)).foregroundStyle(.primary)
            .tint(.accent).transformEnvironment(\.colorScheme) { scheme in
                if model.options.theme != .system { scheme = model.options.theme == .dark ? .dark : .light }
            }
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(.primary.opacity(0.14)))
    }
}

private struct Intro: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(spacing:0) {
            HStack {
                GlyphButton(name:"xmark",title:"닫기",action:model.cancel)
                Spacer()
                GlyphButton(name:"gearshape",title:"설정",action:model.openSettings)
            }.padding(.horizontal,14).padding(.top,10)
            Spacer()
            BannerIcon(size:113)
            Text("DachsDeck").font(.system(size:27,weight:.bold)).tracking(-0.6)
            Text("창 검색과 배치에 손쉬운 사용 권한이 필요합니다.")
                .font(.system(size:15)).padding(.top,10)
            VStack(alignment:.leading,spacing:0) {
                line("창 검색",model.prefs.searchHint)
                Color.line.frame(height:1)
                line("최근 창 전환",model.prefs.cycle.rawValue)
                if model.prefs.rescue {
                    Color.line.frame(height:1)
                    line("숨은 창 찾기","⌃⌥R")
                }
                if model.prefs.guideEnabled {
                    Color.line.frame(height:1)
                    line("단축키 보기","⌘ 길게 누르기")
                }
            }.frame(width:374).padding(.horizontal,14).padding(.vertical,3)
                .background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Color.line)).padding(.vertical,22)
            HStack(spacing:10) {
                PadButton("예시 창으로 연습",solid:true,action:{ model.show(preview:true) }) {
                    Text("예시 창으로 연습").frame(width:124,height:33)
                }
                PadButton("손쉬운 사용 설정 열기",primary:true,action:model.request) {
                    Text("손쉬운 사용 설정 열기…").fontWeight(.medium).frame(width:175,height:33)
                }
            }
            Spacer()
            Label("메뉴 막대 아이콘 클릭으로 열기 · 우클릭으로 메뉴 보기",systemImage:"rectangle.stack")
                .font(.system(size:12)).foregroundStyle(Color.muted).padding(.bottom,23)
        }
    }
    func line(_ name:String,_ shortcut:String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(shortcut).foregroundStyle(Color.muted).fontWeight(.medium)
        }.frame(height:37)
    }
}

private struct Guide: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("DachsDeck 사용법").font(.system(size:20,weight:.bold))
                PadButton("단축키 설정",solid:true,action:model.openCommands) {
                    Label("단축키 설정",systemImage:"hand.draw").padding(.horizontal,12).frame(height:30)
                }
                Spacer()
                BannerIcon(size:45)
            }
            if !model.failedKeys.isEmpty {
                Text("등록하지 못한 단축키  " + model.failedKeys.joined(separator:"  ") + "")
                    .font(.system(size:12)).foregroundStyle(Color.warm)
            }
            HStack(alignment:.top,spacing:22) {
                VStack(alignment:.leading,spacing:11) {
                    heading("창 검색")
                    item("창 목록 열기", model.prefs.searchHint)
                    if model.prefs.rescue { item("숨은 창 찾기","⌃⌥R") }
                    item("전체 / 숨은 창 / 같은 앱", "⌘ 0 / 1 / 2")
                    item("창 선택", "↑ ↓")
                    item("선택한 창으로 전환", "↩")
                    item("창 정보", "⌘ I")
                    item("정렬 순서 변경", "⌘ O")
                    item("검색 지우기 / 닫기", "Esc")
                    if model.prefs.guideEnabled { item("단축키 보기","⌘ 길게 누르기") }
                }.frame(maxWidth:.infinity)
                Color.line.frame(width:1)
                VStack(alignment:.leading,spacing:11) {
                    heading("창 배치")
                    item("여러 창 선택","⇧ ↩")
                    item("좌우 절반","⌘ ← →")
                    item("화면 채우기","⌘ ↑")
                    item("가운데 정렬","⌘ ↓")
                    item("이 화면으로 이동","⌘ ↩")
                    item("다음 모니터","⌘ M")
                    item("저장 / 불러오기","⌘ S / ⌘ B")
                    item("배치 되돌리기","⌘ Z")
                    item("배치 기록","⌘ Y")
                }.frame(maxWidth:.infinity)
                Color.line.frame(width:1)
                VStack(alignment:.leading,spacing:11) {
                    heading("창 전환 중 · " + model.switchCycle.rawValue)
                    item("보기 방식 변경","V")
                    item("앱별로 묶기","G")
                    item("묶음 펼치기 / 접기","E")
                    item("다른 창 최소화 / 복원","I")
                    item("두 창 나란히 배치","⇧ 방향키")
                    item("두 창 맞바꾸기","X")
                    item("최소화 / 앱 숨기기","N / H")
                    item("창 닫기","W")
                    item("창 검색으로 이동","Space")
                }.frame(maxWidth:.infinity)
            }.padding(.vertical,20)
            Color.line.frame(height:1)
            HStack(spacing:11) {
                Circle().fill(model.access ? Color.accent : Color.warm).frame(width:7,height:7)
                Text(model.access ? "손쉬운 사용 허용됨" : "손쉬운 사용 권한 필요").foregroundStyle(Color.muted)
                Spacer()
                PadButton("DachsDeck 종료",solid:true,action:{ NSApp.terminate(nil) }) {
                    Text("앱 종료").padding(.horizontal,15).frame(height:34)
                }
                if !model.access {
                    PadButton("권한 설정 열기",primary:true,action:model.request) {
                        Text("권한 설정 열기").fontWeight(.semibold).padding(.horizontal,15).frame(height:34)
                    }
                }
                PadButton("창 목록으로 돌아가기",solid:true,action:model.goBack) {
                    Text("돌아가기").padding(.horizontal,15).frame(height:34)
                }
            }.padding(.top,19)
        }.padding(.horizontal,35).padding(.vertical,24)
    }
    func heading(_ title: String) -> some View { Text(title).font(.system(size:15,weight:.semibold)).foregroundStyle(Color.accent) }
    func item(_ name: String, _ keys: String) -> some View {
        HStack {
            Text(name).font(.system(size:13.5,weight:.medium))
            Spacer()
            KeyCap(text:keys)
        }.frame(height:24)
    }
}
