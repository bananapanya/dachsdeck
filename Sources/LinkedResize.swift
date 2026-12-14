import AppKit
import Combine

final class LinkedResize {
    private var subscription:AnyCancellable?
    private var timer:Timer?
    private var reading = false
    private var tail = 0
    private var original:LinkedPair?

    func start(_ model:DeckModel) {
        subscription = model.$session.map { $0.pair?.id }.removeDuplicates().sink { [weak self,weak model] id in
            guard let self, let model else { return }
            self.timer?.invalidate()
            self.tail = 0
            self.original = nil
            if id != nil { self.watch(model) }
        }
    }
    private func watch(_ model:DeckModel) {
        timer = Timer.scheduledTimer(withTimeInterval:0.065,repeats:true) { [weak self, weak model] _ in
            guard let self, let model, !self.reading, model.access, !model.busy,
                  !model.demo, !model.panelVisible(), model.options.linked,
                  let pair = model.session.pair else { return }
            if NSEvent.pressedMouseButtons & 1 != 0 { self.tail = 3 }
            guard self.tail > 0 else { return }
            self.tail -= 1
            self.reading = true
            model.worker.async {
                let next = pair.sample()
                DispatchQueue.main.async {
                    self.reading = false
                    guard !model.demo, model.session.pair?.id == pair.id else { return }
                    guard let next else { model.session.pair = nil; return }
                    if next.first.target != pair.first.target || next.second.target != pair.second.target {
                        if self.original == nil {
                            var initial = pair
                            initial.first.timestamp = Date()
                            initial.second.timestamp = initial.first.timestamp
                            self.original = initial
                        }
                        model.session.pair = next
                    }
                    if self.tail == 0, let start = self.original, start.id == pair.id {
                        model.undoStack.append([start.first,start.second])
                        if model.undoStack.count > 12 { model.undoStack.removeFirst() }
                        self.original = nil
                        model.refresh(background:true)
                    }
                }
            }
        }
    }
}
