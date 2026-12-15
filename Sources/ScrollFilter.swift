import AppKit

enum ScrollDevice: String {
    case wheel = "마우스 휠", touch = "트랙패드 계열"
}

struct ScrollAxes: Codable, Equatable {
    var vertical = false
    var horizontal = false
}
extension ScrollAxes {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(vertical:c.value(.vertical,or:false),horizontal:c.value(.horizontal,or:false))
    }
}
extension ScrollSettings {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        enabled = c.value(.enabled,or:enabled)
        wheel = c.value(.wheel,or:wheel)
        touch = c.value(.touch,or:touch)
        smoothWheel = c.value(.smoothWheel,or:smoothWheel)
    }
}

struct ScrollSettings: Codable, Equatable {
    var enabled = false
    var wheel = ScrollAxes(vertical:true)
    var touch = ScrollAxes()
    var smoothWheel = false

    // Pixel units alone are not a device ID. A phase or momentum belongs to a gesture.
    func classify(_ event: CGEvent) -> ScrollDevice {
        if event.getIntegerValueField(.scrollWheelEventScrollPhase) != 0 ||
           event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 { return .touch }
        if event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 || smoothWheel { return .wheel }
        return .touch
    }

    @discardableResult
    func apply(to event:CGEvent) -> ScrollDevice? {
        guard enabled, event.type == .scrollWheel else { return nil }
        let device = classify(event)
        let axes = device == .wheel ? wheel : touch
        func reverse(_ line:CGEventField, _ point:CGEventField, _ fixed:CGEventField,
                     _ raw:CGEventField, _ accelerated:CGEventField) {
            // Apps consume different representations. Preserve the original fractions and phases.
            let lines = event.getIntegerValueField(line), pixels = event.getIntegerValueField(point)
            let fraction = event.getDoubleValueField(fixed)
            let hardware = event.getDoubleValueField(raw), speed = event.getDoubleValueField(accelerated)
            event.setIntegerValueField(line,value:0 &- lines)
            event.setIntegerValueField(point,value:0 &- pixels)
            event.setDoubleValueField(fixed,value:-fraction)
            if hardware != 0 { event.setDoubleValueField(raw,value:-hardware) }
            if speed != 0 { event.setDoubleValueField(accelerated,value:-speed) }
        }
        if axes.vertical {
            reverse(.scrollWheelEventDeltaAxis1,.scrollWheelEventPointDeltaAxis1,.scrollWheelEventFixedPtDeltaAxis1,
                    .scrollWheelEventRawDeltaAxis1,.scrollWheelEventAcceleratedDeltaAxis1)
        }
        if axes.horizontal {
            reverse(.scrollWheelEventDeltaAxis2,.scrollWheelEventPointDeltaAxis2,.scrollWheelEventFixedPtDeltaAxis2,
                    .scrollWheelEventRawDeltaAxis2,.scrollWheelEventAcceleratedDeltaAxis2)
        }
        return device
    }
}

// Runs on the main run loop. Transform the original scroll event, never post a second event.
final class ScrollFilter {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var settings = ScrollSettings()
    var observed: (ScrollDevice) -> Void = { _ in }
    var failed: () -> Void = {}
    var active: Bool { tap.map { CGEvent.tapIsEnabled(tap:$0) } ?? false }

    func configure(_ options:ScrollSettings, access:Bool) {
        settings = options
        guard options.enabled && access else { stop(); return }
        if active { return }
        stop()
        let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,options:.defaultTap,
                                          eventsOfInterest:mask,callback:{ _,type,event,context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let filter = Unmanaged<ScrollFilter>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout, let tap = filter.tap {
                CGEvent.tapEnable(tap:tap,enable:true)
                if !filter.active { filter.failed() }
            } else if type == .tapDisabledByUserInput { filter.failed() }
            else if type == .scrollWheel, let kind = filter.settings.apply(to:event) { filter.observed(kind) }
            return Unmanaged.passUnretained(event)
        },userInfo:Unmanaged.passUnretained(self).toOpaque()) else { return }
        guard let loop = CFMachPortCreateRunLoopSource(nil,port,0) else { CFMachPortInvalidate(port); return }
        tap = port
        source = loop
        CFRunLoopAddSource(CFRunLoopGetMain(),loop,.commonModes)
        CGEvent.tapEnable(tap:port,enable:true)
    }
    func stop() {
        if let tap { CGEvent.tapEnable(tap:tap,enable:false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes) }
        tap = nil
        source = nil
    }
    deinit { stop() }
}
