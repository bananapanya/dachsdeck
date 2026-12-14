import SwiftUI
import AppKit

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255)/255, green: Double(hex >> 8 & 255)/255,
                  blue: Double(hex & 255)/255, opacity: 1)
    }
    static let accent = Color(hex: 0x72EAD2)
    static let ink = Color(hex: 0x102D2B)
    static let paper = Color(hex: 0x171C22)
    static let muted = Color(hex: 0xA6B0BE)
    static let faint = Color(hex: 0x8794A4)
    static let line = Color.white.opacity(0.095)
    static let warm = Color(hex: 0xFFBD78)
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
                .foregroundStyle(primary ? Color.ink : active ? Color.accent : over ? .white : Color.muted)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(primary ? Color.accent.opacity(over ? 0.84 : 1)
                              : active ? Color.accent.opacity(0.14)
                              : Color.white.opacity(over ? 0.11 : solid ? 0.055 : 0.001))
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
    var action: () -> Void
    var body: some View {
        PadButton(title, action: action) {
            Image(systemName: name).font(.system(size: 14, weight: .medium)).frame(width: size, height: size)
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
    var size: CGFloat = 38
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
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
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

struct Landscape: View {
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            let full = CGRect(origin: .zero, size: size)
            c.fill(Path(full), with: .linearGradient(Gradient(colors: [.init(hex: 0x203D66),.init(hex: 0x559DA6),.init(hex: 0xF4B488)]),
                                                     startPoint: CGPoint(x: w*0.1,y:0), endPoint: CGPoint(x:w*0.82,y:h*0.85)))
            let sun = CGPoint(x: w*0.8, y: h*0.41)
            c.fill(Path(ellipseIn: CGRect(x:sun.x-11,y:sun.y-11,width:22,height:22)), with: .color(Color(hex: 0xFFE0A8)))
            func slope(_ start: CGFloat, _ end: CGFloat, _ height: CGFloat, _ a: Color, _ b: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: start*h))
                path.addCurve(to: CGPoint(x: w, y: end*h), control1: CGPoint(x:w*0.3,y:h*height), control2: CGPoint(x:w*0.72,y:h*(1.25-height*0.52)))
                path.addLine(to: CGPoint(x:w, y:h))
                path.addLine(to: CGPoint(x:0, y:h))
                path.closeSubpath()
                c.fill(path, with: .linearGradient(Gradient(colors: [a,b]), startPoint: .init(x: 0,y:h*0.6), endPoint:.init(x:w,y:h)))
            }
            slope(0.30,0.56,0.49,.init(hex:0x287774),.init(hex:0x80B6AD))
            slope(0.94,0.41,0.40,.init(hex:0x175866),.init(hex:0x22536A))
            slope(0.52,0.77,0.54,.init(hex:0x113D49),.init(hex:0x216568))
            slope(0.99,0.65,0.77,.init(hex:0x0C263B),.init(hex:0x123B46))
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
        let now = row.bounds.isEmpty ? model.defaultRect(screen) : row.bounds
        let rect: CGRect
        if let tile { rect = tile.frame(in: area, current: now, gap: model.gap) }
        else if row.screen(model.screens)?.id != screen.id { rect = screen.transfer(now, from: row.screen(model.screens)) }
        else { rect = now }
        let x = (rect.minX-area.minX)/area.width
        let y = (rect.minY-area.minY)/area.height
        let sx = (size.width-10), sy = (size.height-17)
        return CGRect(x: 6+sx*x, y: 13+sy*y, width: max(12,sx*rect.width/area.width-2), height: max(12,sy*rect.height/area.height-2))
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Landscape()
                HStack(spacing: 4) {
                    Circle().frame(width: 3,height: 3)
                    ForEach(0..<3) { _ in Capsule().frame(width: 12,height: 2) }
                    Spacer()
                    Capsule().frame(width: 10,height: 2)
                    Circle().frame(width: 3,height: 3)
                }.padding(.horizontal,9).foregroundStyle(.white.opacity(0.65)).frame(height: 9).background(.black.opacity(0.17))
                if let screen = model.targetDisplay {
                    ForEach(Array(model.subjects.enumerated()), id: \.element.id) { index,row in
                        let r = projected(row,index,screen,geo.size)
                        let size = max(9, min(35,min(r.width,r.height)*0.54))
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(LinearGradient(colors:[Color(hex:0x1E333D).opacity(0.96),Color(hex:0x111D29).opacity(0.88)],startPoint: .top, endPoint: .bottom))
                                .shadow(color: .black.opacity(0.36),radius: 5,y: 3)
                            if r.height > 35 && r.width > 40 {
                                HStack(spacing: 2.5) {
                                    ForEach(0..<3) { i in Circle().fill([Color(hex:0xFF8A82), .warm, .accent][i]).frame(width: 3.5,height: 3.5) }
                                    Spacer()
                                }.padding(.leading,6).frame(maxHeight: .infinity,alignment:.top).padding(.top,5)
                            }
                            ItemIcon(row: row,size: size).offset(y: 2)
                        }
                        .frame(width: r.width,height: r.height)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accent.opacity(0.95),lineWidth:1.2))
                        .offset(x:r.minX,y:r.minY)
                    }
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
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
    class Coordinator: NSObject, NSTextFieldDelegate {
        var model: DeckModel
        init(_ model: DeckModel) { self.model = model }
        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSTextField { model.search(field.stringValue) }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(model) }
    func makeNSView(context: Context) -> FindField {
        let f = FindField()
        f.isBordered = false
        f.drawsBackground = false
        f.font = .systemFont(ofSize: 18, weight: .regular)
        f.textColor = .white
        f.usesSingleLineMode = true
        f.cell?.isScrollable = true
        f.cell?.wraps = false
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.placeholderAttributedString = NSAttributedString(string: "앱 이름 또는 창 제목 검색", attributes: [.font:NSFont.systemFont(ofSize:18), .foregroundColor:NSColor(white:0.65,alpha:1)])
        f.delegate = context.coordinator
        f.setAccessibilityLabel("창 검색")
        DispatchQueue.main.async { f.window?.makeFirstResponder(f) }
        return f
    }
    func updateNSView(_ field: FindField, context: Context) {
        if field.stringValue != model.query, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = model.query
        }
    }
}
typealias LocalState<Value> = SwiftUI.State<Value>
