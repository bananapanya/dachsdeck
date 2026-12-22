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
                    Text("휠이 트랙패드로 인식될 때 사용하세요.")
                        .font(.system(size:12)).foregroundStyle(Color.muted)
                }
                Spacer()
                Toggle("고해상도 휠",isOn:binding(\.smoothWheel)).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.padding(.horizontal,16).frame(height:62)
                .background(Color.surface,in:RoundedRectangle(cornerRadius:10))
            HStack(spacing:12) {
                Image(systemName:"arrow.up.arrow.down").foregroundStyle(Color.accent)
                VStack(alignment:.leading,spacing:4) {
                    Text(model.lastScroll.map { "최근 입력  ·  " + $0.rawValue } ?? "입력 확인")
                        .fontWeight(.semibold)
                    Text(help).foregroundStyle(Color.muted).font(.system(size:12))
                }
                Spacer()
                if !model.access && !model.demo {
                    PadButton("권한 설정 열기",solid:true,action:model.request) {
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
        if model.demo { return "예시 모드에서는 스크롤 방향이 바뀌지 않습니다." }
        if !options.enabled { return "기기별 설정을 켜면 선택한 방향이 적용됩니다." }
        if model.paused { return "일시 중지 상태입니다. 메뉴 막대에서 다시 켜세요." }
        if !model.access { return "권한을 허용하면 스크롤 방향 분리가 시작됩니다." }
        // Scrolling that arrives here proves that it works after all.
        if model.reach.limited && model.lastScroll == nil { return "일부 앱만 허용되어 스크롤 방향이 바뀌지 않을 수 있습니다." }
        if !model.scrollActive { return "스크롤을 연결하지 못했습니다. 현재 macOS 방향 그대로 동작합니다." }
        return "스크롤하면 인식된 기기가 표시됩니다."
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
            .background(Color.surface,in:RoundedRectangle(cornerRadius:12))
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
            HStack(alignment:.top,spacing:28) {
                VStack(spacing:8) {
                    shortcut("좌우 절반","fn ⌃ ← →")
                    shortcut("위아래 절반","fn ⌃ ↑ ↓")
                    shortcut("화면 채우기 / 가운데","fn ⌃ F / C")
                    shortcut("현재 창과 다음 창 나란히","fn ⌃ ⇧ 방향키")
                    shortcut("타일 정렬 전 크기로","fn ⌃ R")
                }
                VStack(spacing:8) {
                    shortcut("앱 전환",model.inputs.cycle == .command ? "⌘ Tab · 창 전환으로 변경됨" : "⌘ Tab")
                    shortcut("같은 앱의 다음 창","⌘  `")
                    shortcut("Mission Control","세 손가락 또는 네 손가락 ↑")
                    shortcut("앱의 모든 창 보기","세 손가락 또는 네 손가락 ↓")
                    shortcut("데스크탑 전환","세 손가락 또는 네 손가락 ← →")
                }
            }
            Text("창 배치 단축키는 macOS 15 이상에서 사용할 수 있습니다.")
                .font(.system(size:12.5)).foregroundStyle(Color.muted)
        }.padding(.horizontal,26).frame(maxHeight:.infinity)
    }
    private func shortcut(_ title:String,_ key:String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(key).fontWeight(.medium).foregroundStyle(Color.muted)
        }.padding(.horizontal,12).frame(height:36)
            .background(Color.surface,in:RoundedRectangle(cornerRadius:6))
    }
}
