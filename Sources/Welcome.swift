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
            .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(.primary.opacity(0.14)))
    }
}

extension DeckModel {
    /// Only what works with the current settings. This page also returns when the permission is withdrawn later.
    var introHints: [(String,String)] {
        var hints = [(searchName + " 찾기",prefs.searchHint)]
        if prefs.cycle != .off { hints.append(("최근 창으로 전환",prefs.cycle.label)) }
        if commands.enabled, let left = commands.keys[.tile(.left)], let right = commands.keys[.tile(.right)] {
            hints.append(("왼쪽, 오른쪽에 배치",left.label + "   " + right.label))
        }
        if options.grab { hints.append(("창 옮기기","⌃⌥ 누른 채 드래그")) }
        if prefs.guideEnabled { hints.append(("앱 단축키 보기","왼쪽 ⌘ 길게 누르기")) }
        return hints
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
            BannerIcon(size:88)
            Text("DachsDeck").font(.system(size:22,weight:.semibold))
            Text("다른 앱의 창을 옮기려면 ‘\(model.permission.name)’ 권한이 필요합니다.")
                .font(.system(size:13)).foregroundStyle(Color.muted).padding(.top,6)
            VStack(alignment:.leading,spacing:0) {
                if model.permission.perApp {
                    ForEach(Array(model.permission.steps.enumerated()),id:\.offset) { index,step in
                        if index > 0 { Color.line.frame(height:1) }
                        HStack(spacing:10) {
                            Image(systemName:"\(index+1).circle.fill").foregroundStyle(Color.accent)
                            Text(step)
                        }.frame(height:37)
                    }
                } else {
                    ForEach(Array(model.introHints.enumerated()),id:\.offset) { index,hint in
                        if index > 0 { Color.line.frame(height:1) }
                        line(hint.0,hint.1)
                    }
                }
            }.frame(width:model.permission.perApp ? 420 : 374).padding(.horizontal,14).padding(.vertical,3)
                .background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Color.line))
                .padding(.top,22).padding(.bottom,model.permission.perApp ? 14 : 22)
            if model.permission.perApp {
                Text(["macOS는 이 권한으로 할 수 있는 모든 일을 경고로 보여 줍니다.",
                      "DachsDeck은 창과 탭 전환, 창 배치, 앱 메뉴와 단축키 실행, 키·드래그·스크롤 처리에만 씁니다.",
                      "창과 탭의 제목은 저장하거나 밖으로 보내지 않습니다.",
                      "‘앱 선택’을 누르면 고른 앱의 창만 다루며, 각 앱을 ‘항상’으로 두어야 합니다.",
                      "이때 " + ControlPermission.stopped + "."].joined(separator:"\n"))
                    .font(.system(size:12)).foregroundStyle(Color.muted).multilineTextAlignment(.center).lineSpacing(2)
                    .frame(width:560).padding(.bottom,20)
            }
            HStack(spacing:10) {
                PadButton("예시 창으로 연습",solid:true,action:{ model.show(preview:true) }) {
                    Text("예시 창으로 연습").frame(width:124,height:33)
                }
                PadButton("시스템 설정 열기",primary:true,action:model.request) {
                    Text("시스템 설정 열기…").fontWeight(.medium).frame(width:146,height:33)
                }
            }
            Spacer()
            Text("메뉴 막대 아이콘을 클릭해도 열립니다.")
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
    private func key(_ command: DeckCommand) -> String {
        model.commands.enabled ? model.commands.keys[command]?.label ?? "미지정" : "꺼짐"
    }
    /// Two keys in one line. Both off or both without a key say so once.
    private func pair(_ first: DeckCommand, _ second: DeckCommand) -> String {
        let a = key(first), b = key(second)
        return a == b ? a : a + " " + b
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("사용법").font(.system(size:16,weight:.semibold))
                Spacer()
                Button("단축키 바꾸기…",action:model.openCommands)
            }
            HStack(alignment:.top,spacing:34) {
                column("어디서나",[
                    (model.searchName + " 찾기",model.prefs.searchHint),("최근 창으로 전환",model.switchCycle.label),
                    ("왼쪽, 오른쪽 절반",pair(.tile(.left),.tile(.right))),("한 번 더 누르면","⅔, ⅓"),
                    ("화면 채우기, 되돌리기",key(.tile(.fill))),("가운데, 한 번 더 누르면 크게",key(.tile(.center))),
                    ("화면의 창 나란히 정리",key(.spread)),
                    ("키우기, 줄이기",pair(.grow,.shrink)),
                    ("다음 모니터",key(.nextDisplay)),("배치 취소",key(.undo)),
                    ("번호 지정한 앱",model.commands.enabled ? "⌃⌥1–9" : "꺼짐"),("창 옮기기",model.options.grab ? "⌃⌥ 드래그" : "꺼짐"),
                    ("창 크기 조절",model.options.grab ? "⌃⌥ 우클릭 드래그" : "꺼짐")])
                column("창 목록",[
                    ("전환 또는 앱 열기","↩"),("좌우 배치","⌘← ⌘→"),("채우기, 가운데","⌘↑ ⌘↓"),("이 화면으로 가져오기","⌘↩"),
                    ("다음 모니터","⌘M"),("여러 창 선택","⇧↩"),("배치 저장, 열기","⌘S ⌘B"),("되돌리기, 기록","⌘Z ⌘Y"),
                    ("전체, 숨은 창, 같은 앱, 탭","⌘0–3"),("창 닫고 계속 정리","⌘⇧W"),("이 화면의 창 나란히 정리","⌘T"),
                    ("별명과 크기","⌘I"),("닫기","esc")])
                column("\(model.switchCycle.label) 누르는 동안",[
                    ("같은 앱의 창만 보기","`"),("선택한 창 배치","방향키"),("시작 창과 나란히","⇧ 방향키"),("시작 창과 맞바꾸기","X"),("다음 모니터","M"),
                    ("이 창만 남기기","I"),("최소화, 숨기기, 닫기","N H W"),("앱 종료","Q"),("표시 범위","F"),("앱별로 묶기","G"),
                    ("보기 방식","V"),("검색으로 이동","Space"),("취소","esc")])
            }.padding(.top,20)
            Spacer(minLength:0)
            if !model.failedKeys.isEmpty {
                Text("다른 앱이 쓰고 있어 등록하지 못함: " + model.failedKeys.joined(separator:"  ")).foregroundStyle(Color.warm)
            }
        }.padding(.horizontal,30).padding(.vertical,22)
    }
    private func column(_ title: String,_ items: [(String,String)]) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Text(title).font(.system(size:13,weight:.semibold)).padding(.bottom,8)
            ForEach(items,id:\.0) { name,keys in
                HStack {
                    Text(name)
                    Spacer(minLength:4)
                    KeyCap(text:keys)
                }.font(.system(size:12.5)).frame(height:32)
                Color.line.frame(height:1)
            }
        }.frame(maxWidth:.infinity)
    }
}
