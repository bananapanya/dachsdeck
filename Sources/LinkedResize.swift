import AppKit
import Combine

final class LinkedResize {
    private var subscription:AnyCancellable?
    private var timer:Timer?
    private var presses:Any?
    private var reading = false
    private var tail = 0
    private var original:LinkedPair?
    /// True while the two windows are read many times a second.
    var sampling:Bool { timer != nil }
    /// The self-check replaces these two, so it needs neither a real window nor the real button.
    var buttonDown:() -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    var read:(LinkedPair) -> LinkedPair? = { $0.sample() }

    func start(_ model:DeckModel) {
        subscription = model.$session.map { $0.pair?.id }.removeDuplicates().sink { [weak self,weak model] id in
            guard let self, let model else { return }
            self.rest()
            self.tail = 0
            self.original = nil
            if let presses = self.presses { NSEvent.removeMonitor(presses) }
            self.presses = nil
            guard id != nil, !model.testing else { return }
            // A border only moves while the button is down, so nothing runs between drags.
            self.presses = NSEvent.addGlobalMonitorForEvents(matching:.leftMouseDown) { [weak self,weak model] _ in
                if let self, let model { self.pressed(model) }
            }
            if self.buttonDown() { self.pressed(model) }
        }
    }
    /// The button went down somewhere. Follow the two windows until it is up and they have come to rest.
    func pressed(_ model:DeckModel) {
        tail = 3
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval:0.065,repeats:true) { [weak self,weak model] _ in
            guard let self else { return }
            guard let model else { self.rest(); return }
            self.sample(model)
        }
    }
    private func rest() {
        timer?.invalidate()
        timer = nil
    }
    func sample(_ model:DeckModel) {
        guard !reading else { return }
        let down = buttonDown(), read = read
        guard model.access, !model.busy, !model.demo, !model.panelVisible(), model.options.linked,
              let pair = model.session.pair else {
            // The list is open or a placement is under way. Go on afterwards if a drag was being followed.
            if !down && tail == 0 && original == nil { rest() }
            return
        }
        if down { tail = 3 }
        guard tail > 0 else { rest(); return }
        tail -= 1
        reading = true
        model.worker.async {
            let next = read(pair)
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
                    model.remember([start.first,start.second])
                    self.original = nil
                    model.refresh(background:true)
                }
            }
        }
    }
}
