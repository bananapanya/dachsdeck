import SwiftUI

enum SettingsTab:String,CaseIterable {
    case switcher = "창 전환", general = "일반"
}

struct SwitchSettings:View {
    @ObservedObject var model:DeckModel
    private var hotkey:Binding<CycleKey> {
        Binding(get:{ model.inputs.cycle },set:{ key in model.changeInputs { $0.cycle = key } })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text("전환 키").fontWeight(.semibold)
                Picker("전환 키",selection:hotkey) {
                    ForEach(CycleKey.named.contains(model.inputs.cycle) ? CycleKey.named : [model.inputs.cycle] + CycleKey.named,id:\.self) { item in
                        Text(item.label).tag(item)
                    }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Button("다른 키…") { model.beginRecording(.cycle) }
                Spacer()
                if let key = model.inputs.cycle.appKey {
                    Toggle("\(key) (Tab 위의 키)로 같은 앱의 창만 전환",isOn:Binding(get:{ model.options.appCycle },set:{ model.configure(\.appCycle,$0) }))
                        .toggleStyle(.switch).controlSize(.small)
                        .help("전환하는 중에는 꺼 두어도 ` 키로 같은 앱의 창만 볼 수 있습니다. 켜면 어디서나 이 키로 전환을 시작합니다. 한글 입력 중 ⌥ `로 백틱을 입력한다면 꺼 두세요.")
                } else {
                    Text(model.inputs.cycle == .command && model.reach.limited && !model.demo ? "일부 앱만 허용되어 ⌘Tab은 macOS 앱 전환으로 동작합니다" :
                         model.inputs.cycle == .command ? "⌘Tab으로 개별 창 전환 · 같은 앱의 창은 macOS의 ⌘ `" : "⌘Tab은 macOS 앱 전환")
                        .foregroundStyle(Color.muted).font(.system(size:12))
                }
            }.frame(height:50)
            HStack(spacing:10) {
                ForEach(SwitchStyle.allCases,id:\.self) { look in
                    Button { model.selectStyle(look) } label: {
                        VStack(spacing:9) {
                            StyleSample(look:look,selected:model.style == look).frame(height:71)
                            Text(look.label).font(.system(size:12.5,weight:look == model.style ? .semibold : .regular))
                                .foregroundStyle(model.style == look ? Color.accent : Color.muted)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(look == model.style ? .isSelected : [])
                }
            }.frame(height:117)
            Color.line.frame(height:1).padding(.vertical,12)
            HStack(alignment:.top,spacing:34) {
                VStack(spacing:0) {
                    HStack {
                        Text("창 표시")
                        Spacer()
                        Picker("창 표시",selection:Binding(get:{ model.groupMode },set:model.setGrouping)) {
                            ForEach(GroupMode.allCases,id:\.self) { mode in Text(mode.rawValue).tag(mode) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width:231)
                    }.frame(height:47)
                    setting("포인터가 있는 화면의 창만 표시",\.displayOnly)
                    setting("선택한 창 테두리",\.outline)
                }
                Color.line.frame(width:1,height:142)
                VStack(alignment:.leading,spacing:0) {
                    HStack {
                        Text("실제 창 미리보기")
                        Spacer()
                        if model.demo { Text("예시 창").foregroundStyle(Color.muted) }
                        else if model.captureAllowed {
                            Toggle("실제 창 미리보기",isOn:Binding(get:{ model.capturesEnabled },set:{ model.configure(\.previews,$0) }))
                                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        } else {
                            Button("화면 기록 허용…",action:model.enableCapture)
                        }
                    }.frame(height:47)
                    Text("창 전환 중에만 표시하며 저장하지 않습니다.").font(.system(size:12)).foregroundStyle(Color.muted)
                    HStack {
                        Button("데스크탑 및 Dock…",action:model.openDesktopSettings).disabled(model.demo)
                        Spacer()
                        Text("스테이지 매니저").foregroundStyle(Color.muted)
                    }.frame(height:64)
                }
            }.frame(height:145)
            Spacer(minLength:0)
            HStack(spacing:20) {
                KeyHint(key:"V",name:"보기")
                KeyHint(key:"G",name:"앱별 묶기")
                KeyHint(key:"E",name:"펼치기")
                KeyHint(key:"I",name:"이 창만")
                KeyHint(key:"Space",name:"검색")
                Spacer()
                if model.demo { Text("창 목록에서 ⌥Tab으로 연습").foregroundStyle(Color.accent) }
            }.frame(height:36)
        }
    }
    func setting(_ title:String,_ key:WritableKeyPath<DeckOptions,Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title,isOn:Binding(get:{ model.options[keyPath:key] },set:{ model.configure(key,$0) }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }.frame(height:47)
    }
}

struct StyleSample:View {
    var look:SwitchStyle
    var selected:Bool
    var body:some View {
        Canvas { ctx, size in
            ctx.scaleBy(x:size.width/100,y:size.height/72)
            func bar(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ live:Bool = false,_ r:CGFloat = 3) {
                let box = Path(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerRadius:r)
                ctx.fill(box,with:.color(live ? Color.accent : Color.muted.opacity(0.5)))
            }
            switch look {
            case .overview:
                bar(14,12,34,22); bar(52,12,34,22,true); bar(14,38,34,22); bar(52,38,34,22)
            case .aero:
                for n in 0..<4 {
                    let i = CGFloat(n)
                    ctx.translateBy(x:13+13*i,y:9+5*i)
                    var rect = Path()
                    rect.move(to:.zero); rect.addLine(to:CGPoint(x:34,y:4))
                    rect.addLine(to:CGPoint(x:34,y:39)); rect.addLine(to:CGPoint(x:0,y:33)); rect.closeSubpath()
                    ctx.fill(rect,with:.color(n == 3 ? Color.accent : .muted))
                    ctx.stroke(rect,with:.color(.paper),lineWidth:1.5)
                    ctx.translateBy(x:-13-13*i,y:-9-5*i)
                }
            case .strip:
                for i in 0..<3 { bar(CGFloat(9+28*i),24,25,21,i == 1); bar(CGFloat(12+28*i),49,19,2) }
            case .single: bar(19,15,62,40,true); bar(35,59,30,2)
            case .icons:
                for i in 0..<4 { bar(CGFloat(10+21*i),27,17,17,i == 1,5) }
            case .list:
                for i in 0..<4 { bar(19,CGFloat(15+i*12),8,8,i == 1); bar(32,CGFloat(17+i*12),48,4,i == 1) }
            case .classic:
                bar(53,15,33,24,true)
                for i in 0..<4 { bar(14,CGFloat(15+i*11),34,7,i == 1) }
                for i in 0..<3 { bar(CGFloat(53+i*12),45,9,10) }
            }
        }.background(Color.primary.opacity(selected ? 0.10 : 0.045),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(selected ? Color.accent : Color.line,lineWidth:selected ? 2 : 1))
    }
}
