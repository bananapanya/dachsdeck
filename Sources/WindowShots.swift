import AppKit
import ScreenCaptureKit

struct ShotKey:Equatable {
    let id:UUID
    let bounds:CGRect
    let title:String
    let available:Bool
    init(_ row:WindowItem) {
        id = row.id
        bounds = row.bounds
        title = row.title
        available = !row.hidden && !row.minimized && !row.remembered && !bounds.isEmpty
    }
}

// A single switch session owns its images. No background stream, title cache or disk files.
@MainActor
final class WindowShots:ObservableObject {
    @Published private(set) var images = [UUID:CGImage]()
    private var revision = 0
    private var captured = [UUID:ShotKey]()

    func reset() {
        revision += 1
        images.removeAll()
        captured.removeAll()
    }
    nonisolated static func match(row:WindowItem, frames:[CGRect], titles:[String?]) -> Int? {
        let indices = frames.indices.filter { WindowBridge.close(frames[$0],row.bounds) }
        if indices.count == 1 { return indices[0] }
        let named = indices.filter { titles.indices.contains($0) && titles[$0] == row.title }
        return named.count == 1 ? named[0] : nil
    }
    func load(_ rows:[WindowItem], enabled:Bool) async {
        revision += 1
        let token = revision
        guard enabled, !rows.isEmpty, CGPreflightScreenCaptureAccess() else { reset(); return }
        let needed = rows.filter { row in
            let key = ShotKey(row)
            if captured[row.id] != nil && captured[row.id] != key {
                images[row.id] = nil
                captured[row.id] = nil
            }
            return images[row.id] == nil && key.available
        }
        guard !needed.isEmpty else { return }
        guard let share = try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true),
              token == revision, !Task.isCancelled else { return }
        var pending = [(UUID,SCWindow)]()
        for row in needed {
            let choices = share.windows.filter { $0.windowLayer == 0 && $0.owningApplication?.processID == row.pid }
            guard let index = Self.match(row:row,frames:choices.map(\.frame),titles:choices.map(\.title)) else { continue }
            let window = choices[index]
            guard window.isOnScreen, window.frame.width > 1, window.frame.height > 1 else { continue }
            pending.append((row.id,window))
        }
        // Keep the first batch small and the selected window first. Ignore late completions.
        await withTaskGroup(of:(UUID,CGImage?).self) { group in
            var iterator = pending.makeIterator()
            func enqueue(_ pair:(UUID,SCWindow)) {
                group.addTask {
                    guard !Task.isCancelled else { return (pair.0,nil) }
                    let image = await Self.capture(pair.1)
                    return (pair.0,image)
                }
            }
            for _ in 0..<4 { if let pair = iterator.next() { enqueue(pair) } }
            for await (id,image) in group {
                guard token == revision, !Task.isCancelled else { group.cancelAll(); break }
                if let image {
                    if images.count >= 24 {
                        images = images.filter { key,_ in rows.contains { $0.id == key } }
                        captured = captured.filter { images[$0.key] != nil }
                    }
                    captured[id] = rows.first { $0.id == id }.map(ShotKey.init)
                    images[id] = image
                }
                if let pair = iterator.next() { enqueue(pair) }
            }
        }
    }
    nonisolated static func capture(_ window:SCWindow) async -> CGImage? {
        let filter = SCContentFilter(desktopIndependentWindow:window)
        let config = SCStreamConfiguration()
        let factor = min(2,960/max(window.frame.width,window.frame.height))
        config.width = max(2,Int((window.frame.width*factor).rounded()))
        config.height = max(2,Int((window.frame.height*factor).rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
    }
}
