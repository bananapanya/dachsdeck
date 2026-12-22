import AppKit
import Combine

final class WindowOutline {
    private var subscription:AnyCancellable?
    private var border:NSPanel?
    func observe(_ model:DeckModel) {
        subscription = model.objectWillChange.debounce(for:.milliseconds(35),scheduler:DispatchQueue.main)
            .sink { [weak self,weak model] _ in
                guard let self, let model else { return }
                guard !model.demo, model.access, model.panelVisible(), model.options.outline,
                      model.page == .deck, !model.useStage, let row = model.current, row.canAutoPlace,
                      row.rank < 100000, !row.lost(model.screens),
                      let top = NSScreen.screens.first?.frame.maxY else { self.hide(); return }
                let frame = Display.flip(row.bounds,top:top)
                if self.border == nil {
                    let panel = NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
                    panel.isOpaque = false
                    panel.hidesOnDeactivate = false
                    panel.ignoresMouseEvents = true
                    panel.backgroundColor = .clear
                    panel.hasShadow = false
                    panel.level = .floating
                    panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.transient]
                    panel.contentView?.wantsLayer = true
                    panel.contentView?.layer?.borderWidth = 4
                    panel.contentView?.layer?.cornerRadius = 12
                    self.border = panel
                }
                self.border?.contentView?.layer?.borderColor = NSColor.controlAccentColor.cgColor
                self.border?.setFrame(frame,display:true)
                self.border?.orderFrontRegardless()
            }
    }
    func hide() { border?.orderOut(nil) }
}
