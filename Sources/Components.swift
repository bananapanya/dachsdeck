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
    // System colors follow the accent, contrast and appearance chosen in System Settings.
    static let accent = Color(nsColor:.controlAccentColor)
    static let ink = Color.white
    static let primaryButton = Color(nsColor:.controlAccentColor)
    static let paper = Color(nsColor:.windowBackgroundColor)
    static let chrome = paper
    static let surface = Color.primary.opacity(0.05)
    static let selection = Color(nsColor:.selectedContentBackgroundColor)
    static let muted = Color(nsColor:.secondaryLabelColor)
    static let faint = Color.primary.opacity(0.46)
    static let line = Color(nsColor:.separatorColor)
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
                .foregroundStyle(primary && enabled ? Color.ink : active || over ? .primary : Color.muted)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(primary && enabled ? Color.primaryButton.opacity(over ? 0.84 : 1)
                              : active ? Color.primary.opacity(0.13)
                              : Color.primary.opacity(over ? 0.11 : solid || primary ? 0.055 : 0.001))
                }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { over = $0 }.opacity(enabled ? 1 : 0.5)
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
                .foregroundStyle(Color.muted)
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
    var body: some View { Text(text).font(.system(size:12)).foregroundStyle(Color.muted).fixedSize() }
}

struct KeyHint: View {
    var key: String
    var name: String
    var body: some View {
        HStack(spacing:5) {
            Text(key).foregroundStyle(Color.primary)
            Text(name).foregroundStyle(Color.muted)
        }.font(.system(size:12))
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

// A map of the target screen built from public AX frames. No screen recording access is needed.
struct DesktopPreview: View {
    @ObservedObject var model: DeckModel
    var hover: Tile?
    var region: CGRect? = nil
    /// Reports the drawn area as a fraction of the screen. The flag is true when the drag ends.
    var draw: ((CGRect,Bool) -> Void)? = nil
    /// Shows these moves instead of what the selection would do.
    var plan: [Placement]? = nil
    static let columns = 6, rows = 4
    @LocalState private var pointing = false

    private func target(_ row: WindowItem, _ screen: Display) -> CGRect {
        let now = row.bounds.isEmpty ? screen.defaultRect : row.bounds
        if let plan { return plan.first { $0.window.id == row.id }?.target ?? now }
        if let region { return Tile.frame(region,in:screen.work,gap:model.gap) }
        if let move = model.switchMoves.first(where: { $0.window.id == row.id }) { return move.target }
        if let fill = model.filling {
            return row.id == fill.anchor.id ? fill.anchor.bounds : fill.other.frame(in:screen.work,current:now,gap:fill.gap)
        }
        if model.multiple, let move = model.groupMoves.first(where:{ $0.window.id == row.id }) { return move.target }
        if let hover { return hover.frame(in:screen.work,current:now,gap:model.gap) }
        let source = row.screen(model.screens)
        return source?.id == screen.id ? now : screen.transfer(now,from:source)
    }
    private func project(_ rect: CGRect, _ screen: Display, _ size: CGSize) -> CGRect {
        let area = screen.work
        return CGRect(x:(rect.minX-area.minX)/area.width*size.width,y:(rect.minY-area.minY)/area.height*size.height,
                      width:max(8,rect.width/area.width*size.width),height:max(8,rect.height/area.height*size.height)).insetBy(dx:1.5,dy:1.5)
    }
    static func unit(from a: CGPoint, to b: CGPoint, in size: CGSize) -> CGRect {
        func cell(_ v: CGFloat, _ length: CGFloat, _ count: Int) -> Int { min(count-1,max(0,Int(v/max(1,length)*CGFloat(count)))) }
        let x = [cell(a.x,size.width,columns),cell(b.x,size.width,columns)].sorted()
        let y = [cell(a.y,size.height,rows),cell(b.y,size.height,rows)].sorted()
        return CGRect(x:CGFloat(x[0])/CGFloat(columns),y:CGFloat(y[0])/CGFloat(rows),
                      width:CGFloat(x[1]-x[0]+1)/CGFloat(columns),height:CGFloat(y[1]-y[0]+1)/CGFloat(rows))
    }
    private func others(_ screen: Display, _ ids: Set<UUID>) -> [WindowItem] {
        model.rows.reversed().filter { !ids.contains($0.id) && $0.canAutoPlace && $0.screen(model.screens)?.id == screen.id }
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.primary.opacity(0.07)
                if let screen = model.targetDisplay {
                    let subjects = plan?.map(\.window) ?? model.subjects
                    ForEach(others(screen,Set(subjects.map(\.id)))) { row in
                        let r = project(row.bounds,screen,geo.size)
                        RoundedRectangle(cornerRadius:3).fill(Color.paper)
                            .overlay(RoundedRectangle(cornerRadius:3).strokeBorder(Color.primary.opacity(0.18)))
                            .overlay(alignment:.bottomTrailing) { ItemIcon(row:row,size:min(16,r.height*0.5)).opacity(0.45).padding(4) }
                            .frame(width:r.width,height:r.height).offset(x:r.minX,y:r.minY)
                    }
                    if pointing && draw != nil { grid(geo.size) }
                    ForEach(subjects) { row in
                        let r = project(target(row,screen),screen,geo.size)
                        RoundedRectangle(cornerRadius:3).fill(Color.paper)
                            .overlay(RoundedRectangle(cornerRadius:3).fill(Color.accent.opacity(0.22)))
                            .overlay(RoundedRectangle(cornerRadius:3).strokeBorder(Color.accent,lineWidth:1.5))
                            .overlay(ItemIcon(row:row,size:max(9,min(32,min(r.width,r.height)*0.5))))
                            .frame(width:r.width,height:r.height).offset(x:r.minX,y:r.minY)
                    }
                }
            }.contentShape(Rectangle())
                .onHover { pointing = $0 }
                .gesture(DragGesture(minimumDistance:3)
                    .onChanged { draw?(Self.unit(from:$0.startLocation,to:$0.location,in:geo.size),false) }
                    .onEnded { draw?(Self.unit(from:$0.startLocation,to:$0.location,in:geo.size),true) })
        }.clipShape(RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(Color.primary.opacity(0.2)))
            .aspectRatio((model.targetDisplay?.work.width ?? 16) / max(1,model.targetDisplay?.work.height ?? 9),contentMode:.fit)
            .accessibilityLabel("화면 배치 미리보기")
    }
    private func grid(_ size: CGSize) -> some View {
        Path { path in
            for i in 1..<Self.columns {
                let x = size.width*CGFloat(i)/CGFloat(Self.columns)
                path.move(to:CGPoint(x:x,y:0)); path.addLine(to:CGPoint(x:x,y:size.height))
            }
            for i in 1..<Self.rows {
                let y = size.height*CGFloat(i)/CGFloat(Self.rows)
                path.move(to:CGPoint(x:0,y:y)); path.addLine(to:CGPoint(x:size.width,y:y))
            }
        }.stroke(Color.primary.opacity(0.12),lineWidth:1)
    }
}

/// AppKit reports typed text only once an input method commits it, and Korean keeps the last syllable open.
/// Results would trail the screen by one syllable, and the ↩ that completes it would do nothing else.
private final class LiveEditor: NSTextView {
    var command: (NSEvent) -> Bool = { _ in false }
    private var closing: NSEvent?
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string,selectedRange:selectedRange,replacementRange:replacementRange)
        NotificationCenter.default.post(name:NSText.didChangeNotification,object:self)
    }
    override func keyDown(with event: NSEvent) {
        closing = hasMarkedText() ? event : nil
        super.keyDown(with:event)
    }
    // Called only for keys the input method passed on, so candidate windows keep their arrows and ↩.
    // The method runs in another process and may answer after keyDown has returned.
    override func doCommand(by selector: Selector) {
        let event = closing
        closing = nil
        if let event, command(event) { return }
        super.doCommand(by:selector)
    }
    /// Drops an open syllable. Unmarking would report it as typed text instead.
    func abandonComposition() {
        guard hasMarkedText() else { return }
        inputContext?.discardMarkedText()
        super.setMarkedText("",selectedRange:NSRange(),replacementRange:markedRange())
    }
}
private final class FindCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        (controlView as? FindField)?.editor ?? super.fieldEditor(for:controlView)
    }
}
final class FindField: NSTextField {
    /// Handles the key that ended a composition. The panel sees every other key before the field does.
    var command: (NSEvent) -> Bool = { _ in false }
    fileprivate lazy var editor: LiveEditor = {
        let view = LiveEditor()
        view.isFieldEditor = true
        view.command = { [weak self] in self?.command($0) ?? false }
        return view
    }()
    override class var cellClass: AnyClass? { get { FindCell.self } set { } }
    override var focusRingType: NSFocusRingType { get { isBezeled ? .default : .none } set { } }
}

/// The field behind every search and name. SwiftUI's own field also waits for committed text.
struct LiveField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    var label: String?
    var size: CGFloat = 13
    var bezel = false
    var focused = false
    var editable = true
    var submit: (() -> Void)?
    var command: (NSEvent) -> Bool = { _ in false }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: LiveField
        init(_ parent: LiveField) { self.parent = parent }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.text = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)), let submit = parent.submit else { return false }
            submit()
            return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> FindField {
        let field = FindField()
        field.isBordered = false
        field.drawsBackground = false
        // The same look as a SwiftUI field with a rounded border.
        if bezel { field.isBezeled = true; field.bezelStyle = .roundedBezel }
        field.font = .systemFont(ofSize:size)
        field.textColor = .labelColor
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        field.placeholderAttributedString = NSAttributedString(string:prompt,attributes:[.font:NSFont.systemFont(ofSize:size),
                                                                                         .foregroundColor:NSColor.placeholderTextColor])
        field.setAccessibilityLabel(label ?? prompt)
        field.delegate = context.coordinator
        field.isEditable = editable
        field.isSelectable = editable
        if focused && editable { DispatchQueue.main.async { field.window?.makeFirstResponder(field) } }
        return field
    }
    func updateNSView(_ field: FindField, context: Context) {
        context.coordinator.parent = self
        field.command = command
        field.isEnabled = context.environment.isEnabled
        // Typing keeps both in step, so a difference means the text was cleared or shortened elsewhere.
        if field.stringValue != text {
            field.editor.abandonComposition()
            field.stringValue = text
        }
    }
}

struct SearchBar: View {
    @ObservedObject var model: DeckModel
    var naming = false
    private var text: Binding<String> {
        Binding(get:{ naming ? model.draftName : model.query },set:{ value in
            if model.page == .nameSet { model.draftName = String(value.prefix(28)); model.message = "" }
            else if model.page == .deck { model.search(value) }
        })
    }
    var body: some View {
        LiveField(text:text,prompt:naming ? "예) 개발, 문서 비교, 회의 준비" : model.searchName + " 검색",label:naming ? "배치 이름" : "창 검색",
                  size:18,focused:true,editable:!model.testing,command:{ model.processKey($0,composing:false) })
    }
}
typealias LocalState<Value> = SwiftUI.State<Value>
