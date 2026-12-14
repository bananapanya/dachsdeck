import AppKit
import SwiftUI

// The front app keeps keyboard focus, including when scrolling the guide.
final class ShortcutPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private let host: NSHostingView<ShortcutSheet>

    init(area:CGRect, sheet:ShortcutSheet, theme:DeckTheme) {
        host = NSHostingView(rootView:sheet)
        host.sizingOptions = []
        let w = min(1680,round(area.width * 0.94)), h = min(1040,round(area.height * 0.92))
        let frame = CGRect(x:round(area.midX-w/2),y:round(area.midY-h/2),width:w,height:h)
        super.init(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        title = "단축키 보기"
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        level = .popUpMenu
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        appearance = theme.appearance
        contentView = host
        setFrame(frame,display:false)
    }

    func update(_ groups:[ShortcutGroup]) {
        host.rootView.groups = groups
    }
}

struct ShortcutSheet: View {
    let name: String
    let icon: NSImage?
    var groups: [ShortcutGroup]?

    // Keep each menu together and give the next menu to the shortest column.
    static func columns(_ groups:[ShortcutGroup], count:Int) -> [[ShortcutGroup]] {
        let n = max(1,min(count,groups.count))
        var result = Array(repeating:[ShortcutGroup](),count:n)
        var heights = Array(repeating:0,count:n)
        for group in groups {
            let i = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            result[i].append(group)
            heights[i] += group.items.count + 2
        }
        return result
    }

    var body: some View {
        GeometryReader { geo in
            let macWidth = min(318,max(264,round(geo.size.width * 0.24)))
            let appWidth = geo.size.width - macWidth - 1
            VStack(spacing:0) {
                if geo.size.width < 590 {
                    ScrollView {
                        VStack(spacing:0) {
                            appHeader
                            appMenus(width:geo.size.width)
                            macHeader
                            column(MacShortcuts.groups).padding(18)
                        }
                    }
                } else {
                    HStack(spacing:0) {
                        VStack(spacing:0) {
                            appHeader
                            ScrollView { appMenus(width:appWidth) }
                        }.frame(width:appWidth)
                        Color.line.frame(width:1)
                        VStack(spacing:0) {
                            macHeader
                            ScrollView { column(MacShortcuts.groups).padding(18) }
                        }.frame(width:macWidth).background(Color.accent.opacity(0.045))
                    }
                }
                Color.line.frame(height:1)
                HStack(spacing:7) {
                    if geo.size.width > 720 {
                        Label("목록 위에서 스크롤",systemImage:"arrow.up.arrow.down")
                        Text("·  앱 메뉴에 표시된 단축키만 보여요.")
                        Spacer()
                    }
                    KeyCap(text:"⌘")
                    Text("키를 놓으면 닫힙니다")
                }.font(.system(size:12)).foregroundStyle(Color.muted)
                    .padding(.horizontal,20).frame(height:40)
            }
        }
        .background(Color.paper)
        .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(Color.line))
    }

    private var appHeader: some View {
        HStack(spacing:10) {
            if let icon { Image(nsImage:icon).resizable().frame(width:32,height:32) }
            else { Image(systemName:"macwindow").font(.title2) }
            Text(name + " 단축키").font(.system(size:19,weight:.bold)).lineLimit(1)
            if let groups, !groups.isEmpty {
                Text("\(groups.reduce(0) { $0 + $1.items.count })개")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(Color.muted)
            }
            Spacer(minLength:0)
        }.padding(.horizontal,19).frame(height:62)
            .overlay(alignment:.bottom) { Color.line.frame(height:1) }
    }
    private var macHeader: some View {
        HStack(spacing:10) {
            Image(systemName:"desktopcomputer").foregroundStyle(Color.accent)
            Text("Mac 기본 단축키")
            Spacer()
        }.font(.system(size:17,weight:.semibold))
            .padding(.horizontal,18).frame(height:62)
            .overlay(alignment:.bottom) { Color.line.frame(height:1) }
    }

    @ViewBuilder private func appMenus(width:CGFloat) -> some View {
        if let groups, !groups.isEmpty {
            let columns = Self.columns(groups,count:Int(width/260))
            HStack(alignment:.top,spacing:26) {
                ForEach(columns.indices,id:\.self) { i in column(columns[i]) }
            }.padding(.horizontal,22).padding(.vertical,18)
        } else {
            VStack(spacing:14) {
                if groups == nil {
                    ProgressView().controlSize(.small)
                    Text("앱 메뉴를 읽는 중…")
                } else {
                    Image(systemName:"menubar.rectangle").font(.system(size:28))
                    Text("앱 메뉴에서 단축키를 찾지 못했어요.").fontWeight(.medium)
                    Text("앱에서 직접 처리하는 단축키는 표시되지 않을 수 있습니다.").font(.system(size:12))
                }
            }.multilineTextAlignment(.center).foregroundStyle(Color.muted)
                .padding(20).frame(maxWidth:.infinity,minHeight:260)
        }
    }

    private func column(_ groups:[ShortcutGroup]) -> some View {
        LazyVStack(alignment:.leading,spacing:0) {
            ForEach(groups.indices,id:\.self) { index in
                let group = groups[index]
                VStack(alignment:.leading,spacing:0) {
                    Text(group.title).font(.system(size:13,weight:.bold)).foregroundStyle(Color.accent)
                        .lineLimit(2).padding(.bottom,6)
                    ForEach(group.items.indices,id:\.self) { i in
                        let item = group.items[i]
                        HStack(spacing:6) {
                            Text(item.title).font(.system(size:13)).lineLimit(2)
                                .fixedSize(horizontal:false,vertical:true)
                            Spacer(minLength:0)
                            Text(item.keys).font(.system(size:13,weight:.semibold,design:.rounded))
                                .padding(.horizontal,6).frame(minWidth:32,minHeight:21)
                                .background(Color.primary.opacity(0.065),in:RoundedRectangle(cornerRadius:5))
                                .fixedSize()
                        }.frame(minHeight:27)
                            .accessibilityElement(children:.combine)
                    }
                }.padding(.top,index == 0 ? 0 : 18)
            }
        }.frame(maxWidth:.infinity,alignment:.topLeading)
    }
}
