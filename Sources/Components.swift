import SwiftUI
import AppKit

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255)/255, green: Double(hex >> 8 & 255)/255,
                  blue: Double(hex & 255)/255, opacity: 1)
    }
    static func themed(_ day:Int,_ night:Int) -> Color {
        Color(nsColor:NSColor(name:nil,dynamicProvider:{ appearance in
            let value = appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? night : day
            return NSColor(srgbRed:CGFloat(value >> 16 & 255)/255,green:CGFloat(value >> 8 & 255)/255,
                           blue:CGFloat(value & 255)/255,alpha:1)
        }))
    }
    static let accent = themed(0x005AB7,0x86C2FF)
    static let ink = Color.white
    static let primaryButton = Color(hex:0x096ED7)
    static let paper = themed(0xFFFFFF,0x242528)
    static let chrome = themed(0xF3F5F8,0x1E1F22)
    static let surface = themed(0xEDF0F4,0x303236)
    static let selection = themed(0xE0EEFF,0x234567)
    static let muted = themed(0x474B53,0xB2B2B8)
    static let faint = themed(0x646873,0x909096)
    static let line = Color.primary.opacity(0.12)
    static let warm = themed(0x9D4800,0xFFBD78)
}

struct PadButton<Content: View>: View {
    var title: String
    var active: Bool
    var primary: Bool
    var solid: Bool
    var perform: () -> Void
    @ViewBuilder var content: () -> Content
    @LocalState private var over = false
    @Environment(\.isEnabled) var enabled
    init(_ title: String, active: Bool = false, primary: Bool = false, solid: Bool = false,
         action: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.active = active
        self.primary = primary
        self.solid = solid
        self.perform = action
        self.content = content
    }
    var body: some View {
        Button(action: perform) {
            content()
                .foregroundStyle(primary ? Color.ink : active ? Color.accent : over ? .primary : Color.muted)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(primary ? Color.primaryButton.opacity(over ? 0.84 : 1)
                              : active ? Color.accent.opacity(0.14)
                              : Color.primary.opacity(over ? 0.11 : solid ? 0.055 : 0.001))
                }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { over = $0 }.opacity(enabled ? 1 : 0.38)
        .accessibilityLabel(title).help(title)
    }
}

struct GlyphButton: View {
    var name: String
    var title: String
    var size: CGFloat = 28
    var enabled = true
    var emphasized = false
    var action: () -> Void
    var body: some View {
        PadButton(title, action: action) {
            Image(systemName: name).font(.system(size: 14, weight: .medium)).frame(width: size, height: size)
                .foregroundStyle(emphasized ? Color.white : Color.muted)
        }.disabled(!enabled)
    }
}

struct BannerIcon: View {
    var size: CGFloat
    private static let brand: NSImage = {
        if let url = Bundle.main.url(forResource: "DachsDeck", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) { return icon }
        return NSApp.applicationIconImage ?? NSImage()
    }()
    var body: some View {
        Image(nsImage: Self.brand).resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
    }
}
struct ItemIcon: View {
    var row: WindowItem
    var size: CGFloat = 35
    var body: some View {
        Group {
            if let icon = row.icon { Image(nsImage: icon).resizable().interpolation(.high).scaledToFit() }
            else { Image(systemName: "macwindow").resizable().scaledToFit().padding(4) }
        }.frame(width: size, height: size)
    }
}

struct KeyCap: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(Color.muted).padding(.horizontal,5).frame(minWidth: 20, minHeight: 20)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.line))
    }
}

struct KeyHint: View {
    var key: String
    var name: String
    var body: some View {
        HStack(spacing: 5) {
            KeyCap(text: key)
            Text(name).font(.system(size: 12)).foregroundStyle(Color.muted)
        }
    }
}

struct TileIcon: View {
    var tiles: [Tile]
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3.5).strokeBorder(lineWidth: 1.25)
                ForEach(tiles) { tile in
                    let f = tile.unit, w = geo.size.width-4, h = geo.size.height-4
                    RoundedRectangle(cornerRadius: 1.2).fill().opacity(0.88)
                        .frame(width: max(1,w*f.width-1.5), height: max(1,h*f.height-1.5))
                        .offset(x: 2.75+w*f.minX,y: 2.75+h*f.minY)
                }
            }
        }.frame(width: 26, height: 18)
    }
}

private struct MonitorCanvas: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin:.zero,size:size)), with:.color(Color(hex:0x19191B)))
            let dot = Color.white.opacity(0.14)
            for x in stride(from:8.0,to:size.width,by:12) {
                for y in stride(from:8.0,to:size.height,by:12) {
                    context.fill(Path(ellipseIn:CGRect(x:x,y:y,width:1.3,height:1.3)),with:.color(dot))
                }
            }
        }
    }
}

// Preview is a projection of public AX frames. No screen recording access is needed.
struct DesktopPreview: View {
    @ObservedObject var model: DeckModel
    var hover: Tile?
    func projected(_ row: WindowItem, _ i: Int, _ screen: Display, _ size: CGSize) -> CGRect {
        let area = screen.work
        let tile = model.multiple ? (i < model.groupLayout.tiles.count ? model.groupLayout.tiles[i] : .fill) : hover
        let now = row.bounds.isEmpty ? screen.defaultRect : row.bounds
        let rect: CGRect
        if let move = model.switchMoves.first(where: { $0.window.id == row.id }) { rect = move.target }
        else if let fill = model.filling {
            rect = row.id == fill.anchor.id ? fill.anchor.bounds : fill.other.frame(in:area,current:now,gap:fill.gap)
        }
        else if model.multiple, let move = model.groupMoves.first(where:{ $0.window.id == row.id }) { rect = move.target }
        else if let tile { rect = tile.frame(in: area, current: now, gap: model.gap) }
        else if row.screen(model.screens)?.id != screen.id { rect = screen.transfer(now, from: row.screen(model.screens)) }
        else { rect = now }
        let x = (rect.minX-area.minX)/area.width
        let y = (rect.minY-area.minY)/area.height
        let sx = (size.width-6), sy = (size.height-6)
        return CGRect(x: 4+sx*x, y: 4+sy*y, width: max(12,sx*rect.width/area.width-2), height: max(12,sy*rect.height/area.height-2))
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                MonitorCanvas()
                if let screen = model.targetDisplay {
                    ForEach(Array(model.subjects.enumerated()), id: \.element.id) { index,row in
                        let r = projected(row,index,screen,geo.size)
                        let size = max(9, min(35,min(r.width,r.height)*0.54))
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color(hex:0x35393F))
                                .shadow(color:.black.opacity(0.32),radius:3,y:2)
                            if r.height > 35 && r.width > 40 {
                                HStack(spacing: 2.5) {
                                    ForEach(0..<3) { i in Circle().fill([Color(hex:0xFF8A82), .warm, .accent][i]).frame(width: 3.5,height: 3.5) }
                                    Spacer()
                                }.padding(.leading,6).frame(maxHeight: .infinity,alignment:.top).padding(.top,5)
                            }
                            VStack(spacing:3) {
                                ItemIcon(row:row,size:size)
                                if r.width > 100 && r.height > 78 {
                                    Text(model.quick?.paired == true && model.current?.pid == model.originWindow?.pid ? row.title : row.app)
                                        .lineLimit(1).truncationMode(.middle).font(.system(size:10,weight:.medium))
                                        .foregroundStyle(.white.opacity(0.85)).padding(.horizontal,6)
                                }
                            }.offset(y:3)
                        }
                        .frame(width: r.width,height: r.height)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accent.opacity(0.85),lineWidth:1))
                        .offset(x:r.minX,y:r.minY)
                    }
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius:7))
            .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(.white.opacity(0.25)))
            .aspectRatio((model.targetDisplay?.work.width ?? 16) / max(1,model.targetDisplay?.work.height ?? 9),contentMode:.fit)
            .animation(.easeOut(duration: 0.12), value: hover)
            .accessibilityLabel("배치 미리보기")
    }
}

final class FindField: NSTextField {
    override var focusRingType: NSFocusRingType { get { .none } set { } }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return super.performKeyEquivalent(with: event) }
        let selectors: [String: Selector] = ["a": #selector(NSText.selectAll(_:)), "v": #selector(NSText.paste(_:)),
                                              "c": #selector(NSText.copy(_:)), "x": #selector(NSText.cut(_:))]
        if let key = event.charactersIgnoringModifiers, let action = selectors[key] {
            return NSApp.sendAction(action,to: currentEditor(),from: self)
        }
        return super.performKeyEquivalent(with:event)
    }
}
struct SearchBar: NSViewRepresentable {
    @ObservedObject var model: DeckModel
    var naming = false
    class Coordinator: NSObject, NSTextFieldDelegate {
        var model: DeckModel
        init(_ model: DeckModel) { self.model = model }
        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSTextField {
                if model.page == .nameSet { model.draftName = String(field.stringValue.prefix(28)); model.message = "" }
                else if model.page == .deck { model.search(field.stringValue) }
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(model) }
    func makeNSView(context: Context) -> FindField {
        let f = FindField()
        f.isBordered = false
        f.drawsBackground = false
        f.font = .systemFont(ofSize: 16, weight: .regular)
        f.textColor = .labelColor
        f.usesSingleLineMode = true
        f.cell?.isScrollable = true
        f.cell?.wraps = false
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.placeholderAttributedString = NSAttributedString(string: naming ? "예) 개발, 문서 비교, 회의 준비" : "앱 이름, 창 제목, 별명 검색", attributes: [.font:NSFont.systemFont(ofSize:16), .foregroundColor:NSColor.secondaryLabelColor])
        f.delegate = context.coordinator
        f.setAccessibilityLabel(naming ? "배치 이름" : "창 검색")
        if model.testing {
            f.isEditable = false
            f.isSelectable = false
        } else {
            DispatchQueue.main.async { f.window?.makeFirstResponder(f) }
        }
        return f
    }
    func updateNSView(_ field: FindField, context: Context) {
        let value = naming ? model.draftName : model.query
        if field.stringValue != value, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = value
        }
    }
}
typealias LocalState<Value> = SwiftUI.State<Value>
