import AppKit
import SwiftUI

private struct FrostedSurface:NSViewRepresentable {
    func makeNSView(context:Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named:.darkAqua)
        return view
    }
    func updateNSView(_ view:NSVisualEffectView,context:Context) {}
}

struct SwitchPage {
    let rows:[WindowItem]
    let index:Int
    let style:SwitchStyle
    let size:CGSize
    init(_ windows:[WindowItem], selected:UUID?, style:SwitchStyle, size:CGSize) {
        self.rows = windows
        index = windows.firstIndex { $0.id == selected } ?? 0
        self.style = style
        self.size = size
    }
    var capacity:Int {
        switch style {
        case .overview: return min(20,max(4,Int(size.width/230)*max(2,Int(size.height/170))))
        case .aero: return 6
        case .strip: return max(1,Int((size.width-25)/206))
        case .icons: return max(1,Int((size.width-30)/85))
        case .single: return 1
        case .list: return max(1,Int((size.height-106)/49))
        case .classic: return max(1,rows.count)
        }
    }
    var displayed:[WindowItem] {
        guard !rows.isEmpty else { return [] }
        let count = min(rows.count,capacity)
        if style == .aero { return (0..<count).map { rows[(index+$0)%rows.count] } }
        let start = style == .overview ? index/count*count : min(rows.count-count,max(0,index-count/2))
        return Array(rows[start..<min(start+count,rows.count)])
    }
    var columns:Int {
        let count = displayed.count
        guard count > 1 else { return 1 }
        let ratio = size.width/max(1,size.height-105)
        let ideal = CGFloat(count)*ratio/1.55
        return min(count,max(1,Int(sqrt(max(0,ideal)).rounded())))
    }
}

struct SwitchStage:View {
    @ObservedObject var model:DeckModel
    @StateObject private var shots = WindowShots()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var style:SwitchStyle { model.style }
    private let blue = Color(hex:0x73C8FF)
    private var compact:Bool { !style.fillsScreen }
    private var permissionMissing:Bool { style.showsImages && !model.demo && !model.testing && model.capturesEnabled && !model.captureAllowed }

    var body:some View {
        GeometryReader { geo in
            let page = SwitchPage(model.filtered,selected:model.selected,style:style,size:geo.size)
            let visible = page.displayed
            ZStack {
                if model.testing {
                    LinearGradient(colors:[Color(hex:0x364858),Color(hex:0x1F262D)],startPoint:.topLeading,endPoint:.bottomTrailing)
                } else {
                    FrostedSurface().overlay(Color.black.opacity(compact ? 0.08 : 0.18))
                }
                Color.clear.contentShape(Rectangle()).onTapGesture { model.cancel() }
                VStack(spacing:0) {
                    toolbar(page).frame(height:50)
                    Group {
                        if visible.isEmpty {
                            if model.loading { ProgressView().controlSize(.small) }
                            else { Text("창 없음").foregroundStyle(.secondary) }
                        } else {
                            switch style {
                            case .overview: grid(page)
                            case .aero: aero(visible)
                            case .strip: strip(visible)
                            case .icons: icons(visible)
                            case .single: thumbnail(visible[0],caption:false).padding(.horizontal,36)
                            case .list: list(visible)
                            case .classic: EmptyView()
                            }
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    footer.frame(height:54)
                }.padding(.horizontal,compact ? 15 : max(22,geo.size.width*0.034))
                    .padding(.vertical,compact ? 0 : min(26,geo.size.height*0.024))
                if model.quick?.hasLayout == true {
                    placement
                }
            }
            .frame(width:geo.size.width,height:geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius:compact || model.testing ? 20 : 0,style:.continuous))
            .overlay {
                if compact { RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder(.white.opacity(0.18)) }
            }
            .task(id:style.showsImages ? visible.map(ShotKey.init).sorted { $0.id < $1.id } : []) {
                guard model.useStage, !model.testing, !model.demo, model.capturesEnabled, style.showsImages else { shots.reset(); return }
                model.clearShots = { [weak store = shots] in store?.reset() }
                let permitted = CGPreflightScreenCaptureAccess()
                if permitted != model.captureAllowed { model.captureAllowed = permitted }
                let priority = visible.sorted { $0.id == model.selected && $1.id != model.selected }
                await shots.load(priority,enabled:permitted)
            }
            .onDisappear { shots.reset() }
        }.foregroundStyle(.white).font(.system(size:13)).environment(\.colorScheme,.dark)
    }

    private func toolbar(_ page:SwitchPage) -> some View {
        HStack(spacing:12) {
            Button { model.cycleScope() } label: {
                HStack(spacing:6) {
                    Text(model.quick?.scope.rawValue ?? "전체")
                    Text("\(page.rows.isEmpty ? 0 : page.index+1) / \(page.rows.count)").monospacedDigit().foregroundStyle(.secondary)
                }
            }.help("범위  F")
            if !compact {
                Button(model.order.rawValue,action:model.nextOrder).foregroundStyle(.secondary).help("정렬  S")
            }
            Spacer(minLength:2)
            if !compact {
                Button(action:model.focusSwitchWindow) {
                    Image(systemName:model.session.minimized.isEmpty ? "rectangle.center.inset.filled" : "rectangle.stack")
                        .frame(width:26,height:28).foregroundStyle(model.session.minimized.isEmpty ? .white.opacity(0.64) : blue)
                        .contentShape(Rectangle())
                }.help(model.session.minimized.isEmpty ? "이 창만 사용  I" : "집중 종료  I")
                    .accessibilityLabel(model.session.minimized.isEmpty ? "이 창만 사용" : "집중 종료")
            }
            Button {
                model.setGrouping(model.groupMode == .apps ? .windows : .apps)
            } label: {
                Image(systemName:"square.stack").foregroundStyle(model.groupMode == .apps ? blue : .white.opacity(0.64))
                    .frame(width:26,height:28).contentShape(Rectangle())
            }.help("앱별 묶기  G").accessibilityLabel("앱별 묶기")
            Divider().frame(height:14)
            HStack(spacing:2) {
                ForEach(SwitchStyle.allCases,id:\.self) { look in
                    Button { model.selectStyle(look) } label: {
                        Image(systemName:look.symbol).font(.system(size:13,weight:.medium))
                            .frame(width:30,height:27).foregroundStyle(style == look ? .white : .white.opacity(0.65))
                            .background(.white.opacity(look == style ? 0.19 : 0),in:RoundedRectangle(cornerRadius:7))
                            .contentShape(Rectangle())
                    }.help(look.rawValue + "  ·  V").accessibilityLabel(look.rawValue)
                }
            }
        }.buttonStyle(.plain).font(.system(size:12,weight:.medium))
    }

    private func grid(_ page:SwitchPage) -> some View {
        let rows = page.displayed, columns = page.columns
        let lines = (rows.count+columns-1)/columns
        return GeometryReader { geo in
            let gap = min(34,max(14,geo.size.width*0.022))
            let width = max(1,(geo.size.width - CGFloat(columns-1)*gap)/CGFloat(columns))
            let height = max(1,(geo.size.height - CGFloat(lines-1)*gap)/CGFloat(max(1,lines)))
            VStack(spacing:gap) {
                ForEach(0..<lines,id:\.self) { line in
                    HStack(spacing:gap) {
                        ForEach(Array(rows.dropFirst(line*columns).prefix(columns))) { row in
                            thumbnail(row,caption:true).frame(width:width,height:height)
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.padding(.vertical,7)
    }

    private func aero(_ rows:[WindowItem]) -> some View {
        GeometryReader { geo in
            let n = CGFloat(max(1,rows.count-1))
            let scale = min(geo.size.width*0.56,geo.size.height*1.14)
            let interval = min(scale*0.28,geo.size.width*0.46/n)
            ZStack {
                ForEach(Array(rows.enumerated().reversed()),id:\.element.id) { index,row in
                    let depth = CGFloat(index)
                    let fraction = depth/n
                    let shrink = 1 - fraction*0.20
                    thumbnail(row,caption:false,shade:Double(fraction)*0.36)
                        .frame(width:scale*shrink,height:geo.size.height*0.71*shrink)
                        .drawingGroup()
                        .rotation3DEffect(.degrees(reduceMotion ? 0 : 31),axis:(x:0,y:1,z:0),perspective:0.27)
                        .rotationEffect(.degrees(reduceMotion ? 0 : 4))
                        .offset(x:(CGFloat(rows.count-1)*0.43-depth)*interval,y:rows.count == 1 ? 0 : (0.38-fraction)*geo.size.height*0.24)
                        .zIndex(Double(rows.count-index))
                }
            }.frame(width:geo.size.width,height:geo.size.height)
                .drawingGroup()
                .animation(reduceMotion || model.testing ? nil : .easeOut(duration:0.16),value:model.selected)
        }
    }

    private func strip(_ rows:[WindowItem]) -> some View {
        HStack(spacing:15) {
            ForEach(rows) { row in
                thumbnail(row,caption:true).frame(maxWidth:309,maxHeight:206)
            }
        }.padding(.horizontal,7)
    }
    private func icons(_ rows:[WindowItem]) -> some View {
        HStack(spacing:5) {
            ForEach(rows) { row in
                let chosen = row.id == model.selected
                Button { model.clickSwitch(row) } label: {
                    ItemIcon(row:row,size:62).padding(9)
                        .background(.white.opacity(chosen ? 0.23 : 0),in:RoundedRectangle(cornerRadius:16))
                        .overlay(alignment:.bottomTrailing) { groupBadge(row) }
                }.buttonStyle(.plain).accessibilityLabel(model.name(row))
            }
        }
    }
    private func list(_ rows:[WindowItem]) -> some View {
        VStack(spacing:2) {
            ForEach(rows) { row in
                let selected = row.id == model.selected
                Button { model.clickSwitch(row) } label: {
                    HStack(spacing:11) {
                        ItemIcon(row:row,size:30)
                        Text(model.name(row)).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength:2)
                        groupBadge(row)
                        Text(row.status(model.screens) ?? row.app).font(.system(size:11.5))
                            .foregroundStyle(.white.opacity(0.73)).lineLimit(1)
                    }.padding(.horizontal,11).frame(height:47)
                        .background(selected ? Color(hex:0x166DC5) : .clear,in:RoundedRectangle(cornerRadius:8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    @ViewBuilder private func groupBadge(_ row:WindowItem) -> some View {
        let count = model.switchGroup(row).count
        if count > 1 && !model.expandedApps.contains(row.pid) {
            Text(String(count)).font(.system(size:11,weight:.bold)).padding(.horizontal,6).frame(height:19)
                .background(Color(hex:0x256BAE),in:Capsule())
        } else if row.minimized || row.hidden {
            Image(systemName:row.hidden ? "eye.slash.fill" : "minus.circle.fill").font(.system(size:13))
        }
    }

    private func thumbnail(_ row:WindowItem,caption:Bool,shade:Double = 0) -> some View {
        let selected = row.id == model.selected
        let grouped = model.switchGroup(row).count > 1 && !model.expandedApps.contains(row.pid)
        return Button { model.clickSwitch(row) } label: {
            VStack(spacing:9) {
                WindowPicture(row:row,image:shots.images[row.id],demo:model.demo,selected:selected,stack:grouped)
                    .overlay(RoundedRectangle(cornerRadius:8).fill(.black.opacity(shade)))
                    .padding(.horizontal,6).padding(.vertical,5)
                    .frame(maxHeight:caption ? .infinity : nil)
                if caption {
                    HStack(spacing:6) {
                        ItemIcon(row:row,size:20)
                        Text(grouped ? row.app : model.name(row)).lineLimit(1).truncationMode(.middle)
                            .font(.system(size:12.5,weight:selected ? .semibold : .regular))
                        groupBadge(row)
                    }.frame(height:22).padding(.horizontal,6)
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(model.name(row))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var footer:some View {
        HStack(spacing:12) {
            if let row = model.current, style == .aero || style == .single || style == .icons {
                ItemIcon(row:row,size:20)
                Text(model.name(row)).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                groupBadge(row)
            } else if let row = model.current, model.switchGroup(row).count > 1 {
                Button(model.expandedApps.contains(row.pid) ? "E  접기" : "E  펼치기") { model.toggleGroup(row) }
            } else {
                Button("Space  검색") { model.hold = false; model.focus() }.foregroundStyle(.secondary)
            }
            Spacer(minLength:6)
            if permissionMissing {
                Button("미리보기 허용") { model.hold = false; model.enableCapture() }.foregroundStyle(blue)
            } else if model.quick?.hasLayout != true {
                Button("V  보기",action:model.changeStyle).foregroundStyle(.secondary)
            }
        }.font(.system(size:12,weight:.medium)).buttonStyle(.plain)
    }

    private var placement:some View {
        VStack(spacing:6) {
            if let error = model.switchError {
                Text(error).foregroundStyle(Color.warm)
            } else if model.quick?.swapping == true {
                SwapPreview(model:model).frame(width:265,height:116)
            } else {
                DesktopPreview(model:model,hover:nil).frame(width:176,height:93)
                Text(model.switchScreen?.name ?? "").fontWeight(.medium)
            }
        }.padding(11).background(Color(hex:0x18191C).opacity(0.97),in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(.white.opacity(0.24)))
            .shadow(color:.black.opacity(0.34),radius:14,y:5)
            .allowsHitTesting(false)
    }
}

struct WindowPicture:View {
    let row:WindowItem
    let image:CGImage?
    let demo:Bool
    let selected:Bool
    let stack:Bool
    var body:some View {
        let aspect = row.bounds.isEmpty ? 1.5 : max(0.58,min(2.45,row.bounds.width/row.bounds.height))
        ZStack {
            if let image {
                Image(decorative:image,scale:1).resizable().scaledToFit()
            } else if demo {
                SampleWindow(row:row)
            } else {
                Color(hex:0x30343A)
                VStack(spacing:10) {
                    ItemIcon(row:row,size:44)
                    Text(row.app).fontWeight(.medium).lineLimit(1)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius:8,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(.white.opacity(0.24)))
        .background {
            if stack {
                ForEach(1...2,id:\.self) { i in
                    RoundedRectangle(cornerRadius:8).fill(.gray)
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.white.opacity(0.38)))
                        .scaleEffect(1-CGFloat(i)*0.048).offset(y:CGFloat(-7*i))
                }
            }
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius:11,style:.continuous).stroke(Color(hex:0x62BEFF),lineWidth:3).padding(-3)
            }
        }
        .aspectRatio(aspect,contentMode:.fit)
        .shadow(color:.black.opacity(selected ? 0.44 : 0.2),radius:selected ? 11 : 5,y:4)
    }
}
