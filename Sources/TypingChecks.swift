import AppKit
import SwiftUI
import Carbon.HIToolbox

/// Redraws with the model, as the real fields do. Those stay read-only while checks run.
private struct CheckedField: View {
    @ObservedObject var model: DeckModel
    let text: Binding<String>
    let submit: (() -> Void)?
    var body: some View { LiveField(text:text,prompt:"",submit:submit,command:{ model.processKey($0,composing:false) }) }
}

extension DachsDeck {
    /// Text typed through an input method, editing keys and what a click or a message does on screen.
    /// The window stays outside every screen and never takes the keyboard from the front app.
    func checkTyping(_ check:(Bool,String)->Void) {
        func window(_ view:some View,_ size:CGSize) -> NSWindow {
            let window = NSWindow(contentRect:CGRect(origin:CGPoint(x:-30000,y:-30000),size:size),styleMask:[.borderless],backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView:view)
            window.contentView?.layoutSubtreeIfNeeded()
            return window
        }
        func field(_ view:NSView?) -> FindField? {
            view as? FindField ?? view?.subviews.lazy.compactMap(field).first
        }
        func settle() { RunLoop.main.run(until:Date()+0.03) }
        func press(_ code:Int,_ editor:NSTextView) {
            editor.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:editor.window?.windowNumber ?? 0,
                                                 context:nil,characters:code == kVK_Return ? "\r" : code == kVK_Escape ? "\u{1b}" : "\u{F701}",
                                                 charactersIgnoringModifiers:code == kVK_Return ? "\r" : code == kVK_Escape ? "\u{1b}" : "\u{F701}",
                                                 isARepeat:false,keyCode:UInt16(code))!)
            settle()
        }
        func compose(_ text:String,_ editor:NSTextView) {
            editor.setMarkedText(text,selectedRange:NSRange(location:text.utf16.count,length:0),replacementRange:NSRange(location:NSNotFound,length:0))
            settle()
        }

        // The last Korean syllable stays open until another key arrives.
        let m = DeckModel()
        var closed = 0
        m.close = { closed += 1 }
        m.show(preview:true)
        func live(_ text:Binding<String>,submit:(() -> Void)? = nil) -> (NSWindow,NSTextView)? {
            let host = window(CheckedField(model:m,text:text,submit:submit),CGSize(width:300,height:30))
            guard let box = field(host.contentView), host.makeFirstResponder(box), let editor = box.currentEditor() as? NSTextView else { return nil }
            return (host,editor)
        }
        guard let (search,editor) = live(Binding(get:{ m.query },set:m.search)) else { check(false,"search field"); return }
        compose("메",editor)
        check(m.query == "메" && m.current?.app == "메모" && editor.hasMarkedText(),"search follows a syllable that is still open")
        press(kVK_DownArrow,editor)
        check(m.selected == m.filtered[1].id,"arrows move on from an open syllable")
        press(kVK_Escape,editor)
        check(m.query.isEmpty && editor.string.isEmpty && !editor.hasMarkedText() && closed == 0,"esc clears an open syllable")
        press(kVK_Escape,editor)
        check(closed == 0,"without an open syllable the panel handles esc, not the field")
        compose("메모",editor)
        press(kVK_Return,editor)
        check(m.rows[2].hidden == false && m.message == "창 전환 완료","one ↩ finishes the syllable and switches")
        withExtendedLifetime(search) {}

        m.mark(m.rows[1]); m.mark(m.rows[3]); m.beginSave()
        guard let (naming,name) = live(Binding(get:{ m.draftName },set:{ m.draftName = String($0.prefix(28)) })) else { check(false,"name field"); return }
        compose("회의",name)
        press(kVK_Return,name)
        check(m.library.first?.name == "회의","one ↩ saves a name with its last syllable")
        withExtendedLifetime(naming) {}
        var saved = ""
        guard let (alias,entry) = live(Binding(get:{ m.aliasText },set:{ m.aliasText = $0 }),submit:{ saved = m.aliasText }) else { check(false,"alias field"); return }
        m.inspect(m.rows[1])
        entry.insertText("초안",replacementRange:NSRange(location:NSNotFound,length:0))
        press(kVK_Return,entry)
        check(saved.hasSuffix("초안"),"↩ submits a name")
        withExtendedLifetime(alias) {}

        // Read through the current input source. With a Korean one, ⌘A arrives as both a and ㅁ.
        final class Target: NSObject {
            var hits = [String]()
            @objc func hit(_ item:NSMenuItem) { hits.append(item.keyEquivalent) }
        }
        let target = Target(), menu = Self.editingMenu()
        for item in menu.items[0].submenu?.items ?? [] where !item.keyEquivalent.isEmpty { item.target = target; item.action = #selector(Target.hit(_:)) }
        for code in [kVK_ANSI_A,kVK_ANSI_C,kVK_ANSI_V,kVK_ANSI_X,kVK_ANSI_Z] {
            let raw = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(code),keyDown:true)
            raw?.flags = [.maskCommand,.maskAlphaShift]
            if let raw, let event = NSEvent(cgEvent:raw) { _ = menu.performKeyEquivalent(with:event) }
        }
        check(target.hits == ["a","c","v","x","z"],"editing keys work with the current input source and Caps Lock")

        // A click answers before the system can tell whether it becomes a double click.
        let list = DeckModel()
        list.show(preview:true)
        let panel = window(WindowList(model:list),CGSize(width:560,height:420))
        panel.orderBack(nil)
        RunLoop.main.run(until:Date()+0.25)
        func click(_ row:Int,_ count:Int) {
            for kind in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                panel.sendEvent(NSEvent.mouseEvent(with:kind,location:CGPoint(x:200,y:420-36-22-45*row),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                                   windowNumber:panel.windowNumber,context:nil,eventNumber:0,clickCount:count,pressure:1)!)
            }
            settle()
        }
        click(2,1)
        check(list.selected == list.rows[2].id && list.rows[2].hidden,"a click selects at once")
        click(2,2)
        check(!list.rows[2].hidden,"a double click opens")
        panel.orderOut(nil)

        // The size it has on screen, which can differ from the one that was measured
        func toast(_ text:String) -> CGSize {
            let hud = Self.toastPanel(text)
            hud.setFrameOrigin(NSPoint(x:-30000,y:-30000))
            hud.orderBack(nil)
            settle()
            hud.orderOut(nil)
            return hud.frame.size
        }
        let short = toast("창 배치 완료")
        let long = toast("‘2026년 4분기 신제품 기획안 최종 검토본 — 공유 문서’ 창의 위치를 바꿀 수 없습니다. 앱이 창 이동을 허용하지 않습니다.")
        check(short.width < 160 && long.width <= 492 && long.height > short.height,"a long message wraps instead of being cut off")
    }
}
