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
            }
        }.frame(width:Self.width,height:Self.height)
            .font(.system(size:13)).foregroundStyle(.white)
            .tint(.accent).environment(\.colorScheme,.dark)
            .clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:22,style:.continuous).strokeBorder(.white.opacity(0.14)))
    }
}

private struct Intro: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        HStack(spacing:0) {
            ZStack {
                Landscape()
                LinearGradient(colors:[Color(hex:0x0B1F2F).opacity(0.08),Color(hex:0x05161F).opacity(0.12),Color(hex:0x071A22).opacity(0.84)],startPoint:.top,endPoint:.bottom)
                VStack(spacing:8) {
                    Spacer()
                    BannerIcon(size:180).shadow(color:.black.opacity(0.23),radius:22,y:10)
                    Text("DachsDeck").font(.system(size:36,weight:.bold,design:.rounded)).tracking(-0.7)
                    Text("창을 찾고, 꺼내고, 나란히.").font(.system(size:16,weight:.medium)).foregroundStyle(.white.opacity(0.88))
                    Spacer()
                    HStack(spacing:6) {
                        Image(systemName:"rectangle.stack")
                        Text("메뉴 막대에서 다시 열 수 있어요")
                    }.font(.system(size:12.5,weight:.medium)).foregroundStyle(.white.opacity(0.82))
                }.padding(.bottom,32)
            }.frame(width:337)
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Text("시작하기").font(.system(size:14,weight:.semibold)).foregroundStyle(Color.accent)
                    Spacer()
                    GlyphButton(name:"xmark",title:"닫기", action:model.cancel)
                }
                Text("찾던 창을 바로 앞으로").font(.system(size:27,weight:.bold)).padding(.top,13)
                VStack(spacing:20) {
                    feature("rectangle.on.rectangle","창마다 따로 전환","⌥ Tab으로 돌려 보고, ⌥ 키를 놓아 전환하세요.")
                    feature("magnifyingglass","보이지 않는 창 찾기","⌃ ⌥ Space로 열고 앱 이름이나 제목을 입력하세요.")
                    feature("rectangle.split.2x1","여러 창을 한 번에 배치","창 옆의 ⊕로 최대 네 개를 골라 함께 정렬하세요.")
                }.padding(.vertical,28)
                Color.line.frame(height:1)
                Spacer(minLength:12)
                Text("다른 앱의 창을 읽고 움직이려면").font(.system(size:15,weight:.semibold))
                Text("시스템 설정의 손쉬운 사용에서 DachsDeck을 켜 주세요.\n화면 녹화 없이 작동하며 창 제목을 파일에 저장하지 않아요.")
                    .foregroundStyle(Color.muted).font(.system(size:13)).lineSpacing(3).padding(.top,7)
                HStack(spacing:10) {
                    PadButton("예시 창으로 체험하기",solid:true,action:{ model.show(preview:true) }) {
                        Text("먼저 체험하기").font(.system(size:14,weight:.semibold)).frame(width:138,height:42)
                    }
                    PadButton("손쉬운 사용 설정 열기",primary:true,action:model.request) {
                        HStack(spacing:9) {
                            Image(systemName:"accessibility")
                            Text("손쉬운 사용 설정 열기")
                            Image(systemName:"arrow.up.right").font(.system(size:11,weight:.bold))
                        }.font(.system(size:14,weight:.bold)).frame(maxWidth:.infinity).frame(height:42)
                    }
                }.padding(.top,22)
            }.padding(.horizontal,40).padding(.top,24).padding(.bottom,36)
        }
    }
    func feature(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing:16) {
            Image(systemName:icon).font(.system(size:18,weight:.medium)).foregroundStyle(Color.accent).frame(width:42,height:42)
                .background(Color.accent.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.system(size:15,weight:.semibold))
                Text(detail).font(.system(size:13)).foregroundStyle(Color.muted)
            }
            Spacer()
        }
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
                    item("빠르게 전환", "⌥ Tab")
                    item("반대 방향으로 전환", "⇧ ⌥ Tab")
                    item("검색 패널 열기", "⌃ ⌥ Space")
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
