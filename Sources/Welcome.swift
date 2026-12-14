import SwiftUI

struct RootView: View {
    @ObservedObject var model: DeckModel
    static let width: CGFloat = 880
    static let height: CGFloat = 556
    var body: some View {
        ZStack {
            Color.paper
            switch model.page {
            case .welcome: Intro(model:model)
            case .deck: DeckView(model:model)
            case .guide: Guide(model:model)
            case .settings: SettingsView(model:model)
            case .library: LibraryView(model:model)
            case .nameSet: NameSetView(model:model)
            }
        }.frame(width:Self.width,height:Self.height)
            .font(.system(size:13)).foregroundStyle(.white)
            .tint(.accent).environment(\.colorScheme,.dark)
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(.white.opacity(0.14)))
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
            Text("창을 찾고 정렬하려면 손쉬운 사용을 허용해 주세요.")
                .font(.system(size:15)).padding(.top,10)
            VStack(alignment:.leading,spacing:0) {
                line("창 검색",model.prefs.searchHint)
                Color.line.frame(height:1)
                line("최근 창 전환",model.prefs.cycle.rawValue)
                if model.prefs.rescue {
                    Color.line.frame(height:1)
                    line("최소화되거나 숨은 창 찾기","⌃⌥R")
                }
            }.frame(width:374).padding(.horizontal,14).padding(.vertical,3)
                .background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Color.line)).padding(.vertical,22)
            HStack(spacing:10) {
                PadButton("먼저 체험하기",solid:true,action:{ model.show(preview:true) }) {
                    Text("먼저 체험하기").frame(width:124,height:33)
                }
                PadButton("손쉬운 사용 설정 열기",primary:true,action:model.request) {
                    Text("손쉬운 사용 설정 열기…").fontWeight(.medium).frame(width:175,height:33)
                }
            }
            Spacer()
            Label("메뉴 막대의 겹친 창 아이콘을 클릭하면 다시 열립니다.",systemImage:"rectangle.stack")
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
                Spacer()
                BannerIcon(size:45)
            }
            if !model.failedKeys.isEmpty {
                Text("등록하지 못한 단축키  " + model.failedKeys.joined(separator:"  ") + "   ·   메뉴 막대 아이콘으로 열 수 있습니다.")
                    .font(.system(size:12)).foregroundStyle(Color.warm)
            }
            HStack(alignment:.top,spacing:35) {
                VStack(alignment:.leading,spacing:12) {
                    heading("창 찾기")
                    item("빠르게 전환", model.prefs.cycle.rawValue)
                    item("이 화면 가운데로 가져오기", "⌘ ↩")
                    item("검색 패널 열기", model.prefs.searchHint)
                    item("다시 찾기 / 같은 앱 / 전체", "⌘ 1 / 2 / 0")
                    item("선택한 창 꺼내기", "↩  또는 더블 클릭")
                    item("검색 지우기 · 닫기", "esc")
                    note("창 제목과 앱 이름을 함께 입력하거나 한글 초성으로 찾아보세요. ‘최근 공간’은 이전에 확인한 창입니다. 일부 앱은 다른 공간의 창을 알려주지 않습니다.")
                }
                VStack(alignment:.leading,spacing:12) {
                    heading("정렬과 이동")
                    item("함께 배치할 창 선택", "⇧ ↩  또는 ⊕")
                    item("좌우 배치 / 채우기 / 가운데", "⌘ ← → / ↑ / ↓")
                    item("다음 모니터로 이동", "⌘ M")
                    item("배치 되돌리기", "⌘ Z")
                    item("선택한 조합 저장 / 불러오기", "⌘ S / ⌘ B")
                    item("데스크탑 전환", "⌃ ← →")
                    note("모니터 이름을 눌러 배치할 화면을 고르세요. ‘한눈에 보기’는 Mission Control을 엽니다. 창을 위쪽의 다른 데스크탑으로 드래그하세요.")
                }
            }.padding(.top,22)
            Spacer()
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
    func note(_ text: String) -> some View {
        Text(text).font(.system(size:12.5)).foregroundStyle(Color.muted).lineSpacing(4)
            .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(.top,10)
    }
    func item(_ name: String, _ keys: String) -> some View {
        HStack {
            Text(name).font(.system(size:13.5,weight:.medium))
            Spacer()
            KeyCap(text:keys)
        }.frame(height:24)
    }
}
