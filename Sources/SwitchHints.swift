import SwiftUI

struct OrderOptions:View {
    @ObservedObject var model:DeckModel
    var body:some View {
        ForEach(WindowOrder.allCases,id:\.self) { order in
            Button { model.sortWindows(order) } label: {
                if model.order == order { Label(order.rawValue,systemImage:"checkmark") }
                else { Text(order.rawValue) }
            }
        }
    }
}

struct WindowOrderMenu: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        Menu {
            OrderOptions(model:model)
        } label: {
            HStack(spacing:5) {
                Image(systemName:"arrow.up.arrow.down")
                if model.marked.isEmpty { Text(model.order.rawValue) }
            }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted).padding(.vertical,6)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("창 정렬").help("창 정렬 순서 변경  ⌘O")
    }
}

struct SwitchHints: View {
    @ObservedObject var model: DeckModel
    let state: QuickSwitch
    private var title: String {
        if state.waiting { return "창 목록 확인 중…" }
        if let error = model.switchError { return error }
        if state.swapping { return "두 창의 위치와 크기 맞바꾸기" }
        if let tile = state.tile { return (state.paired ? "두 창 함께 배치 · " : "선택한 창 · ") + tile.rawValue }
        return state.monitor == nil ? "선택한 창으로 전환" : "선택한 모니터로 이동"
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Image(systemName:model.switchError == nil ? model.switchCycle.symbol : "exclamationmark.circle")
                Text(title).lineLimit(1)
            }.font(.system(size:14,weight:.semibold))
                .foregroundStyle(model.switchError == nil ? Color.accent : Color.warm)
                .frame(height:42)
            Color.line.frame(height:1)
            hint("←  →","절반 · 다시 누르면 ⅔, ⅓")
            hint("↑  ↓","화면 채우기 · 가운데")
            hint("⇧ 방향키","시작 창과 나란히")
            hint("X","시작 창과 맞바꾸기")
            hint("M","다음 모니터")
            hint("⌫","배치 취소")
            hint("N  H  W","최소화 · 앱 숨기기 · 창 닫기")
        }.padding(.bottom,12)
    }
    private func hint(_ key: String, _ text: String) -> some View {
        HStack {
            Text(text).font(.system(size:12.5)).foregroundStyle(Color.muted)
            Spacer()
            KeyCap(text:key)
        }.frame(maxHeight:.infinity)
    }
}

struct SwapPreview: View {
    @ObservedObject var model: DeckModel
    var body: some View {
        VStack(spacing:6) {
            ForEach(model.switchMoves,id:\.window.id) { move in
                HStack(spacing:10) {
                    ItemIcon(row:move.window,size:32)
                    VStack(alignment:.leading,spacing:5) {
                        Text(move.window.title).lineLimit(1).truncationMode(.middle)
                        HStack(spacing:4) {
                            Image(systemName:"arrow.right")
                            Text(Display.best(for:move.target,in:model.screens)?.name ?? "").lineLimit(1)
                            Text("· \(Int(move.target.width)) × \(Int(move.target.height))").fixedSize()
                        }.foregroundStyle(Color.accent).font(.system(size:11.5))
                    }
                    Spacer(minLength:0)
                }.padding(.horizontal,12).frame(maxHeight:.infinity)
                    .background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:8))
            }
        }
    }
}
