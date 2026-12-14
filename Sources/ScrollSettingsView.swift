import SwiftUI

struct ScrollSettingsView: View {
    @ObservedObject var model: DeckModel
    private var options:ScrollSettings { model.scroll }
    private func binding(_ key:WritableKeyPath<ScrollSettings,Bool>) -> Binding<Bool> {
        Binding(get:{ options[keyPath:key] },set:{ value in model.changeInputs { $0.scroll[keyPath:key] = value } })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:16) {
                device(.wheel,icon:"computermouse",vertical:\.wheel.vertical,horizontal:\.wheel.horizontal)
                device(.touch,icon:"rectangle.and.hand.point.up.left",vertical:\.touch.vertical,horizontal:\.touch.horizontal)
            }
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("고해상도 휠도 마우스로 처리").fontWeight(.medium)
                    Text("휠이 트랙패드로 표시될 때 켜세요. 손가락 동작과 관성 정보가 없는 연속 입력에 적용합니다.")
                        .font(.system(size:12)).foregroundStyle(Color.muted)
                }
                Spacer()
                Toggle("고해상도 휠",isOn:binding(\.smoothWheel)).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.padding(.horizontal,16).frame(height:62)
                .background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:10))
            HStack(spacing:12) {
                Image(systemName:"arrow.up.arrow.down").foregroundStyle(Color.accent)
                VStack(alignment:.leading,spacing:4) {
                    Text(model.lastScroll.map { "최근 입력  ·  " + $0.rawValue } ?? "입력 확인")
                        .fontWeight(.semibold)
                    Text(help).foregroundStyle(Color.muted).font(.system(size:12))
                }
                Spacer()
                if !model.access && !model.demo {
                    PadButton("손쉬운 사용 권한",solid:true,action:model.request) {
                        Text("권한 설정 열기").padding(.horizontal,14).frame(height:30)
                    }
                } else if !model.demo && options.enabled && !model.scrollActive && !model.paused {
                    PadButton("다시 연결",solid:true,action:model.syncScroll) {
                        Text("다시 연결").padding(.horizontal,14).frame(height:30)
                    }
                }
            }.padding(.horizontal,14).frame(height:57)
        }.padding(.horizontal,26).frame(maxHeight:.infinity)
    }
    private var help:String {
        if model.demo { return "체험용 설정입니다. Mac의 스크롤은 바뀌지 않습니다." }
        if !options.enabled { return "오른쪽 위에서 방향 분리를 켜면 위에서 선택한 설정을 적용합니다. 처음에는 마우스 세로 휠만 반전됩니다." }
        if model.paused { return "일시 중지 상태입니다. 메뉴 막대에서 다시 켜세요." }
        if !model.access { return "손쉬운 사용을 허용하면 스크롤 방향 분리가 시작됩니다." }
        if !model.scrollActive { return "스크롤을 연결하지 못했습니다. 현재 macOS 방향 그대로 동작합니다." }
        return "휠을 굴리거나 두 손가락으로 스크롤해 보세요. Magic Mouse는 트랙패드 계열로 표시될 수 있습니다."
    }
    private func device(_ device:ScrollDevice, icon:String,
                        vertical:WritableKeyPath<ScrollSettings,Bool>,horizontal:WritableKeyPath<ScrollSettings,Bool>) -> some View {
        VStack(spacing:12) {
            HStack(spacing:9) {
                Image(systemName:icon).foregroundStyle(Color.accent)
                Text(device.rawValue).font(.system(size:16,weight:.semibold))
                Spacer()
                if model.lastScroll == device { Text("최근 입력").foregroundStyle(Color.accent).font(.system(size:12)) }
            }
            Color.line.frame(height:1)
            axis("세로 방향",vertical)
            axis("가로 방향",horizontal)
        }.padding(18).frame(maxWidth:.infinity).frame(height:177)
            .background(Color.white.opacity(0.05),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(model.lastScroll == device ? Color.accent : Color.line))
    }
    private func axis(_ title:String, _ key:WritableKeyPath<ScrollSettings,Bool>) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.muted)
            Spacer()
            Picker(title,selection:binding(key)) {
                Text("Mac과 동일").tag(false)
                Text("반대로").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width:224)
        }.frame(height:30)
    }
}

struct NativeKeysView: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text("macOS가 직접 처리하는 입력").font(.system(size:15,weight:.semibold)).foregroundStyle(Color.accent)
            HStack(alignment:.top,spacing:28) {
                VStack(spacing:8) {
                    shortcut("좌우 절반","fn ⌃ ← →")
                    shortcut("위아래 절반","fn ⌃ ↑ ↓")
                    shortcut("화면 채우기 / 가운데","fn ⌃ F / C")
                    shortcut("현재 창과 다음 창 나란히","fn ⌃ ⇧ 방향키")
                    shortcut("타일 정렬 전 크기로","fn ⌃ R")
                }
                VStack(spacing:8) {
                    shortcut("앱 전환",model.inputs.cycle == .command ? "⌘ Tab · 닥스덱 선택됨" : "⌘ Tab")
                    shortcut("같은 앱의 다음 창","⌘  `")
                    shortcut("Mission Control","세 손가락 또는 네 손가락 ↑")
                    shortcut("앱의 모든 창 보기","세 손가락 또는 네 손가락 ↓")
                    shortcut("데스크탑 전환","세 손가락 또는 네 손가락 ← →")
                }
            }
            Text("macOS 15 이상에서 기본 윈도우 타일 단축키를 지원합니다. 트랙패드 동작은 시스템 설정에 따릅니다.")
                .font(.system(size:12.5)).foregroundStyle(Color.muted)
            Text("닥스덱은 선택한 창의 세부 비율, 모니터 이동, 조합 복원에 사용하세요. ⌘Tab 대체는 단축키 탭에서 선택합니다.")
                .font(.system(size:12.5)).foregroundStyle(Color.muted)
        }.padding(.horizontal,26).frame(maxHeight:.infinity)
    }
    private func shortcut(_ title:String,_ key:String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(key).fontWeight(.medium).foregroundStyle(Color.muted)
        }.padding(.horizontal,12).frame(height:36)
            .background(Color.white.opacity(0.045),in:RoundedRectangle(cornerRadius:6))
    }
}
