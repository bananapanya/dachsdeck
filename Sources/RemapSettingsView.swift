import SwiftUI

struct RemapSettingsView: View {
    @ObservedObject var model: DeckModel
    private var options: RemapSettings { model.inputs.remap }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            VStack(alignment:.leading,spacing:11) {
                HStack {
                    Text("한영 전환 키").font(.system(size:15,weight:.semibold))
                    Spacer()
                    Picker("한영 전환 키",selection:Binding(get:{ options.hangul },set:{ key in
                        model.changeInputs { $0.remap.choose(key) }
                    })) {
                        ForEach(HangulKey.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                HStack(spacing:12) {
                    Text(hangulHelp).font(.system(size:12)).foregroundStyle(needsSetup ? Color.warm : Color.muted)
                        .fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    if needsSetup {
                        PadButton("키보드 설정 열기",solid:true,action:InputSourceKey.openSettings) {
                            Text("키보드 설정 열기").padding(.horizontal,14).frame(height:30)
                        }
                    }
                }.frame(minHeight:30)
            }.padding(16).background(Color.surface,in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Text("다른 키 바꾸기").font(.system(size:15,weight:.semibold))
                    Spacer()
                    PadButton("키 추가",solid:true,action:add) {
                        Label("키 추가",systemImage:"plus").padding(.horizontal,12).frame(height:28)
                    }.disabled(options.suggestion == nil)
                }
                if options.pairs.isEmpty {
                    Text("Caps Lock을 Esc로 쓰는 것처럼 키 하나를 다른 키로 바꿉니다.")
                        .font(.system(size:12)).foregroundStyle(Color.muted).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        VStack(spacing:6) {
                            ForEach(Array(options.pairs.enumerated()),id:\.element.from) { index,pair in row(index,pair) }
                        }
                    }
                }
            }.padding(16).frame(maxHeight:.infinity).background(Color.surface,in:RoundedRectangle(cornerRadius:12))
            HStack(spacing:10) {
                Image(systemName:warning ? "exclamationmark.triangle" : "keyboard").foregroundStyle(warning ? Color.warm : Color.accent)
                Text(state).font(.system(size:12)).foregroundStyle(warning ? Color.warm : Color.muted)
                Spacer(minLength:0)
            }.padding(.horizontal,4)
        }.padding(.horizontal,26).padding(.bottom,16).frame(maxHeight:.infinity)
    }

    private func row(_ index:Int,_ pair:KeyPair) -> some View {
        HStack(spacing:12) {
            keys("바꿀 키",pair.from,allowed:{ $0 == pair.from || options.free($0) }) { key in
                edit(index,pair) { $0.from = key }
            }
            Image(systemName:"arrow.right").foregroundStyle(Color.muted)
            keys("새 키",pair.to,allowed:{ _ in true }) { key in edit(index,pair) { $0.to = key } }
            Spacer(minLength:0)
            if options.hangul.key == pair.from {
                Text("한영 전환 키로 사용 중").font(.system(size:12)).foregroundStyle(Color.warm)
            } else if pair.from == pair.to {
                Text("새 키를 고르세요").font(.system(size:12)).foregroundStyle(Color.warm)
            }
            GlyphButton(name:"xmark",title:"\(pair.from.name) 되돌리기",size:22,action:{
                model.changeInputs { $0.remap.pairs.removeAll { $0.from == pair.from } }
            })
        }.frame(height:32)
    }
    private func keys(_ title:String,_ value:RemapKey,allowed:@escaping (RemapKey) -> Bool,
                      set:@escaping (RemapKey) -> Void) -> some View {
        Picker(title,selection:Binding(get:{ value },set:set)) {
            ForEach(RemapKey.groups,id:\.0) { group in
                Section(group.0) {
                    ForEach(group.1.map { RemapKey($0.0) }.filter(allowed),id:\.self) { Text($0.name).tag($0) }
                }
            }
        }.labelsHidden().fixedSize().frame(width:190,alignment:.leading)
    }
    private func edit(_ index:Int,_ pair:KeyPair,_ change:@escaping (inout KeyPair) -> Void) {
        model.changeInputs {
            guard $0.remap.pairs.indices.contains(index), $0.remap.pairs[index] == pair else { return }
            change(&$0.remap.pairs[index])
        }
    }
    private func add() {
        guard let pair = options.suggestion else { return }
        model.changeInputs { $0.remap.add(pair) }
    }

    private var needsSetup: Bool { options.enabled && options.hangul != .off && !model.demo && model.inputSourceKey == nil }
    private var hangulHelp: String {
        guard options.hangul != .off else { return "키 하나로 한글과 영문을 전환합니다." }
        if needsSetup {
            return "한 번만 설정하면 됩니다. 키보드 설정 → 키보드 단축키 → 입력 소스에서 ‘이전 입력 소스 선택’의 키를 두 번 클릭하고 \(options.hangul.rawValue) 키를 누르세요."
        }
        let key = model.demo ? RemapKey.f18 : model.inputSourceKey ?? .f18
        return "누르면 macOS의 입력 소스 단축키(\(key.name))로 전환합니다. 이 키의 원래 기능은 쓸 수 없습니다."
    }
    private var warning: Bool {
        !model.demo && (options.idle || options.enabled && (model.remapState == .karabiner || model.remapState == .failed))
    }
    private var state: String {
        if model.demo { return "예시 모드에서는 키가 바뀌지 않습니다." }
        if options.idle { return "키 바꾸기가 꺼져 있어 고른 키가 동작하지 않습니다. 위의 ‘키 바꾸기 사용’을 켜세요." }
        if !options.enabled { return "키 바꾸기를 켜면 연결된 모든 키보드에 적용됩니다." }
        switch model.remapState {
        case .karabiner: return "Karabiner-Elements가 실행 중이라 쉬고 있습니다. Karabiner-Elements를 종료하면 바로 켜집니다."
        case .failed: return "일부 키를 바꾸지 못했습니다. 다른 앱이 같은 키를 이미 바꿨을 수 있습니다."
        case .active: return "연결된 모든 키보드에 적용 중입니다. DachsDeck을 종료하면 원래 키로 돌아갑니다."
        case .off: return "바꿀 키를 고르세요."
        }
    }
}
