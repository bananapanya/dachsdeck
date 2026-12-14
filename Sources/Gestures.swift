import SwiftUI

struct GesturePath {
    let origin: CGPoint
    private(set) var moved = false
    private(set) var direction: PointerDirection?

    mutating func sample(_ point:CGPoint) {
        direction = PointerDirection.from(origin,to:point)
        if direction != nil { moved = true }
    }
    func result(_ map: CommandMap, menu:Bool) -> DeckCommand? {
        if let direction { return map.directions[direction] }
        return menu && !moved ? .panel : nil
    }
}

// No global motion or keystroke monitor. Sample the pointer only during a deliberate hold.
final class PointerGesture {
    private let showHUD: Bool
    var location: () -> CGPoint = { NSEvent.mouseLocation }
    init(showHUD:Bool = true) { self.showHUD = showHUD }
    var theme = DeckTheme.dark
    private var path: GesturePath?
    private var timer: Timer?
    private var hud: NSPanel?
    private var start: TimeInterval = 0
    private var menu = false
    private var map = CommandMap()
    private var library = [Workset]()
    private var completion: ((DeckCommand) -> Void)?
    var active: Bool { path != nil }
    var fromMenu: Bool { active && menu }

    func begin(menu:Bool, map:CommandMap, library:[Workset], completion:@escaping (DeckCommand) -> Void) {
        guard !active else { return }
        self.menu = menu
        self.map = map
        self.library = library
        self.completion = completion
        start = ProcessInfo.processInfo.systemUptime
        path = GesturePath(origin:location())
        if !menu { display() }
        let timer = Timer(timeInterval:1.0/60,repeats:true) { [weak self] _ in self?.tick() }
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    private func tick() {
        guard ProcessInfo.processInfo.systemUptime - start < 10 else { cancel(); return }
        if menu && NSEvent.pressedMouseButtons & 1 == 0 { finish(); return }
        if !menu && NSEvent.pressedMouseButtons != 0 { cancel(); return }
        let old = path?.direction
        path?.sample(location())
        if path?.direction != old { display() }
    }
    private func display() {
        guard showHUD, let path else { return }
        let window: NSPanel
        if let hud { window = hud }
        else {
            window = NSPanel(contentRect:NSRect(x:0,y:0,width:405,height:226),
                             styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            window.appearance = theme.appearance
            window.ignoresMouseEvents = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hidesOnDeactivate = false
            window.level = .popUpMenu
            window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
            if let area = NSScreen.screens.first(where:{ $0.frame.contains(path.origin) })?.visibleFrame ?? NSScreen.main?.visibleFrame {
                let x = min(max(area.minX,path.origin.x-window.frame.width/2),area.maxX-window.frame.width)
                let y = min(max(area.minY,path.origin.y-window.frame.height/2),area.maxY-window.frame.height)
                window.setFrameOrigin(NSPoint(x:round(x),y:round(y)))
            }
            hud = window
        }
        let view = DirectionPad(map:map,library:library,selected:path.direction)
        if let host = window.contentView as? NSHostingView<DirectionPad> { host.rootView = view }
        else { window.contentView = NSHostingView(rootView:view) }
        window.orderFrontRegardless()
    }
    func finish() {
        guard active else { return }
        path?.sample(location())
        let action = path?.result(map,menu:menu)
        let callback = completion
        cancel()
        if let action { callback?(action) }
    }
    func cancel() {
        timer?.invalidate()
        timer = nil
        hud?.orderOut(nil)
        hud = nil
        path = nil
        library = []
        completion = nil
    }
}

struct DirectionPad: View {
    let map: CommandMap
    let library: [Workset]
    let selected: PointerDirection?
    var practice = false
    private var hint: String {
        if practice { return selected == nil ? "드래그 연습" : "연습 중" }
        guard let selected else { return "가운데서 취소" }
        return map.directions[selected] == nil ? "미지정" : "놓으면 실행"
    }
    private let cells:[PointerDirection?] = [.upperLeft,.up,.upperRight,.left,nil,.right,.lowerLeft,.down,.lowerRight]
    var body: some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:3),spacing:5) {
            ForEach(cells.indices,id:\.self) { i in
                if let direction = cells[i] {
                    let active = selected == direction
                    let action = map.directions[direction]
                    VStack(spacing:3) {
                        Text(direction.arrow).font(.system(size:18,weight:.medium))
                        Text(action?.title(library) ?? "미지정").lineLimit(1).truncationMode(.middle)
                            .font(.system(size:11.5,weight:.medium))
                    }.padding(.horizontal,4).frame(maxWidth:.infinity).frame(height:62)
                        .foregroundStyle(active ? .white : action == nil ? Color.faint : Color.muted)
                        .background(active ? Color.primaryButton : Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:8))
                } else {
                    VStack(spacing:4) {
                        Image(systemName:"cursorarrow.motionlines")
                        Text(hint).font(.system(size:12))
                    }.foregroundStyle(Color.accent).frame(height:62)
                }
            }
        }.padding(10).frame(width:405,height:226).background(Color.paper,in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Color.primary.opacity(0.17)))

    }
}
