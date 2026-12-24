import Foundation

// Window management uses the Accessibility coordinate system (origin at top left of main screen).
struct Display: Identifiable, Equatable {
    var id: UInt32
    var name: String
    var frame: CGRect
    var work: CGRect
    var hardwareKey: String? = nil
    var key: String { hardwareKey ?? "display-\(id)-\(name)" }

    static func flip(_ cocoa: CGRect, top: CGFloat) -> CGRect {
        CGRect(x: cocoa.minX, y: top - cocoa.maxY, width: cocoa.width, height: cocoa.height)
    }

    static func best(for rect: CGRect, in screens: [Display]) -> Display? {
        var area: CGFloat = 0
        var found: Display?
        for screen in screens {
            let r = rect.intersection(screen.frame)
            if !r.isNull && r.width * r.height > area {
                found = screen
                area = r.width * r.height
            }
        }
        return found
    }

    var defaultRect: CGRect {
        work.insetBy(dx: (work.width * 0.14).rounded(), dy: (work.height * 0.12).rounded())
    }

    func transfer(_ rect: CGRect, from old: Display?) -> CGRect {
        guard let old, old.work.width > 0, old.work.height > 0 else {
            return Tile.center.frame(in: work, current: rect)
        }
        let x = (rect.midX - old.work.minX) / old.work.width
        let y = (rect.midY - old.work.minY) / old.work.height
        return Self.fit(rect.size, around: CGPoint(x: work.minX + work.width*x, y: work.minY + work.height*y), in: work)
    }

    static func fit(_ size: CGSize, around point: CGPoint, in area: CGRect) -> CGRect {
        let w = min(size.width, area.width), h = min(size.height, area.height)
        let x = min(max(area.minX, point.x - w/2), area.maxX - w)
        let y = min(max(area.minY, point.y - h/2), area.maxY - h)
        return CGRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded())
    }
}

extension Display {
    /// One step larger or smaller. Sides count in twelfths of the screen, the way tiles do, so two steps lead
    /// from a half to two thirds. A side that rests on the edge of the screen stays there: a left half grows
    /// to the right only. Nothing when the window is already as large or as small as it gets.
    static func step(_ rect: CGRect, in area: CGRect, gap: CGFloat = 0, grow: Bool) -> CGRect? {
        let width = area.width - gap, height = area.height - gap
        guard width > 0, height > 0 else { return nil }
        struct Side { var low: CGFloat, high: CGFloat, atLow: Bool, atHigh: Bool }
        func side(_ low: CGFloat, _ high: CGFloat, _ from: CGFloat, _ length: CGFloat) -> Side {
            let a = (low - gap - from) / length * 12, b = (high - from) / length * 12, near = 2 / length * 12
            return Side(low:a,high:b,atLow:abs(a) <= near,atHigh:abs(b - 12) <= near)
        }
        let x = side(rect.minX,rect.maxX,area.minX,width), y = side(rect.minY,rect.maxY,area.minY,height)
        let wide = x.atLow && x.atHigh, tall = y.atLow && y.atHigh
        func move(_ s: Side, _ length: CGFloat, fixed: Bool) -> (start:CGFloat,span:CGFloat) {
            // A window that spans the screen one way keeps doing so, unless it fills the screen and has to shrink.
            guard !fixed else { return (0,12) }
            let span = s.high - s.low, whole = span.rounded()
            guard grow ? span < 12 - 0.01 : span > 3 + 0.01 else { return (max(0,min(s.low,12 - span)),min(span,12)) }
            let onLine = abs(span - whole) * length / 12 <= 2
            let next = min(12,max(3,onLine ? whole + (grow ? 1 : -1) : grow ? span.rounded(.up) : span.rounded(.down)))
            let start = s.atLow && !s.atHigh ? 0 : s.atHigh && !s.atLow ? 12 - next : (s.low + s.high - next) / 2
            return (min(max(0,start),12 - next),next)
        }
        let h = move(x,width,fixed:wide && !tall), v = move(y,height,fixed:tall && !wide)
        let next = Tile.frame(CGRect(x:h.start/12,y:v.start/12,width:h.span/12,height:v.span/12),in:area,gap:gap)
        let same = abs(next.minX-rect.minX) <= 1 && abs(next.minY-rect.minY) <= 1 && abs(next.width-rect.width) <= 1 && abs(next.height-rect.height) <= 1
        return same ? nil : next
    }
    /// Where a window belongs that took another size than a step asked for: it keeps the sides the step kept,
    /// or its centre. A window of fixed size therefore stays where it was instead of sliding along.
    static func anchored(_ size: CGSize, target: CGRect, basis: CGRect) -> CGRect {
        func start(_ low: CGFloat, _ high: CGFloat, _ from: CGFloat, _ to: CGFloat, _ length: CGFloat) -> CGFloat {
            abs(low-from) < 3 ? low : abs(high-to) < 3 ? high-length : (from+to-length)/2
        }
        return CGRect(x:start(target.minX,target.maxX,basis.minX,basis.maxX,size.width).rounded(),
                      y:start(target.minY,target.maxY,basis.minY,basis.maxY,size.height).rounded(),width:size.width,height:size.height)
    }
}

enum Tile: String, CaseIterable, Identifiable, Codable {
    case left = "왼쪽 절반", right = "오른쪽 절반", fill = "화면 채우기", center = "가운데"
    case topLeft = "왼쪽 위", topRight = "오른쪽 위", bottomLeft = "왼쪽 아래", bottomRight = "오른쪽 아래"
    case one = "왼쪽 ⅓", two = "가운데 ⅓", three = "오른쪽 ⅓", wide = "왼쪽 ⅔"
    case wideRight = "오른쪽 ⅔", top = "위 절반", bottom = "아래 절반"
    var id: String { rawValue }

    var unit: CGRect {
        switch self {
        case .left: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .right: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .fill: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center: return CGRect(x: 0.2, y: 0.15, width: 0.6, height: 0.7)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .one: return CGRect(x: 0, y: 0, width: 1.0/3, height: 1)
        case .two: return CGRect(x: 1.0/3, y: 0, width: 1.0/3, height: 1)
        case .three: return CGRect(x: 2.0/3, y: 0, width: 1.0/3, height: 1)
        case .wide: return CGRect(x: 0, y: 0, width: 2.0/3, height: 1)
        case .wideRight: return CGRect(x: 1.0/3, y: 0, width: 2.0/3, height: 1)
        case .top: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottom: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        }
    }

    func frame(in area: CGRect, current: CGRect, gap: CGFloat = 0) -> CGRect {
        if self == .center {
            return Display.fit(current.size, around: CGPoint(x: area.midX, y: area.midY), in: area)
        }
        return Self.frame(unit, in:area,gap:gap)
    }

    static func frame(_ u: CGRect, in area:CGRect, gap:CGFloat) -> CGRect {
        // Round shared edges identically, including fractional thirds on negative-origin displays.
        let x = { (v: CGFloat) in (area.minX + (area.width - gap)*v).rounded() }
        let y = { (v: CGFloat) in (area.minY + (area.height - gap)*v).rounded() }
        return CGRect(x: x(u.minX)+gap, y: y(u.minY)+gap,
                      width: x(u.maxX)-x(u.minX)-gap, height: y(u.maxY)-y(u.minY)-gap)
    }
}

extension Tile {
    /// The tile a frame fills on its screen. `center` names a place rather than a size, so it never matches.
    static func match(_ rect: CGRect, in area: CGRect, gap: CGFloat = 0) -> Tile? {
        allCases.first { tile in
            guard tile != .center else { return false }
            let f = tile.frame(in:area,current:rect,gap:gap)
            return abs(f.minX-rect.minX) < 3 && abs(f.minY-rect.minY) < 3 && abs(f.width-rect.width) < 3 && abs(f.height-rect.height) < 3
        }
    }
    /// Shares a screen among windows, as fractions of it. Columns come first on a wide screen and rows on a tall
    /// one. The first windows get the columns with fewer of them, so the window in front is among the largest.
    static func spread(_ count: Int, portrait: Bool = false) -> [CGRect] {
        guard count > 0 else { return [] }
        let lines = Int(Double(count).squareRoot().rounded(.up)), least = count / lines, more = count % lines
        var result = [CGRect]()
        for line in 0..<lines {
            let cells = least + (line >= lines - more ? 1 : 0)
            for cell in 0..<cells {
                let along = CGRect(x:CGFloat(line)/CGFloat(lines),y:CGFloat(cell)/CGFloat(cells),
                                   width:1/CGFloat(lines),height:1/CGFloat(cells))
                result.append(portrait ? CGRect(x:along.minY,y:along.minX,width:along.height,height:along.width) : along)
            }
        }
        return result
    }
}

enum GroupLayout: String, CaseIterable, Identifiable, Codable {
    case pair = "좌우", split = "상하", wide = "2 대 1", narrow = "1 대 2", focus = "큰 창 + 2", columns = "세로 3등분", grid = "4분할"
    var id: String { rawValue }
    var tiles: [Tile] {
        switch self {
        case .pair: return [.left, .right]
        case .split: return [.top, .bottom]
        case .wide: return [.wide,.three]
        case .narrow: return [.one,.wideRight]
        case .focus: return [.left, .topRight, .bottomRight]
        case .columns: return [.one, .two, .three]
        case .grid: return [.topLeft, .topRight, .bottomLeft, .bottomRight]
        }
    }
}

enum Search {
    private static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    static func normalize(_ s: String) -> String {
        s.precomposedStringWithCanonicalMapping.lowercased().filter { !$0.isWhitespace }
    }
    static func chosung(_ s: String) -> String {
        String(s.map { c -> Character in
            guard let n = c.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(n) else { return c }
            return initials[Int(n - 0xAC00)/588]
        })
    }
    // Decompose Hangul syllables to physical Dubeolsik keys, including compound vowels
    // and final consonants. This also covers a mix of composed and standalone jamo.
    private static let initialKeys = "r R s e E f a q Q t T d w W c z x v g".components(separatedBy:" ")
    private static let medialKeys = "k o i O j p u P h hk ho hl y n nj np nl b m ml l".components(separatedBy:" ")
    private static let finalKeys = " r R rt s sw sg e f fr fa fq ft fx fv fg a q qt t T d w c z x v g".components(separatedBy:" ")
    private static let jamo = Dictionary(uniqueKeysWithValues:
        zip(Array("ㄱㄲㄳㄴㄵㄶㄷㄸㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅃㅄㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"),
            "r R rt s sw sg e E f fr fa fq ft fx fv fg a q Q qt t T d w W c z x v g".components(separatedBy:" ") + medialKeys))
    static func keyboard(_ input:String) -> String {
        input.map { c -> String in
            if let v = c.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(v) {
                let n = Int(v - 0xAC00)
                return initialKeys[n/588] + medialKeys[n/28%21] + finalKeys[n%28]
            }
            return jamo[c] ?? String(c)
        }.joined().lowercased()
    }

    /// What a search compares of one text. The same titles are compared again with every letter typed,
    /// so each form is worked out once and kept until the list closes.
    private final class Forms {
        let plain: String
        private(set) lazy var initials = Search.chosung(plain)
        private(set) lazy var keys = Search.keyboard(plain)
        private(set) lazy var count = plain.count
        private(set) lazy var ascii = plain.utf8.allSatisfy { $0 < 128 }
        private(set) lazy var letters = plain.allSatisfy { $0.isASCII && $0.isLetter }
        init(_ text: String) { plain = Search.normalize(text) }
    }
    private static let lock = NSLock()
    private static var texts = [String:Forms]()
    private static var queries = [String:[Forms]]()
    private static func forms(_ text: String) -> Forms {
        if let known = texts[text] { return known }
        if texts.count >= 4096 { texts.removeAll(keepingCapacity:true) }
        let made = Forms(text)
        texts[text] = made
        return made
    }
    private static func terms(_ query: String) -> [Forms] {
        if let known = queries[query] { return known }
        if queries.count >= 64 { queries.removeAll(keepingCapacity:true) }
        let made = query.split(whereSeparator: { $0.isWhitespace }).map { Forms(String($0)) }
        queries[query] = made
        return made
    }
    /// Drops what `score` kept. Titles and what was typed are not held once the list is closed.
    static func forget() {
        lock.lock()
        texts.removeAll()
        queries.removeAll()
        lock.unlock()
    }

    // Each search term may match a different field. Preserve recency for equal scores.
    // `loose` also accepts scattered letters, as in "sf" for Safari.
    static func score(_ query: String, fields: [String], loose: Bool = true) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        let words = terms(query)
        if words.isEmpty { return 0 }
        let keys = fields.map(forms).filter { !$0.plain.isEmpty }
        var total = 0
        for term in words {
            let word = term.plain, physical = term.keys
            var best = 0
            for key in keys {
                let text = key.plain
                if text == word { best = 90; break }
                else if text.hasPrefix(word) { best = max(best, 75) }
                else if text.contains(word) { best = max(best, 55) }
                else if key.initials.contains(word) { best = max(best, 45) }
                else if physical.count >= 2 && (physical != word || !key.ascii) && key.keys.contains(physical) {
                    best = max(best, 32)
                }
                // Almost any long title contains two given letters in order. Keep this for short names.
                else if loose && key.count <= 24 && term.count > 1 && term.letters {
                    var rest = word[...]
                    for c in text where rest.first == c { rest = rest.dropFirst() }
                    if rest.isEmpty { best = max(best, 15) }
                }
            }
            guard best > 0 else { return nil }
            total += best
        }
        return total
    }

    /// The parts of a text that the search words name, as character offsets, for showing why a row was found.
    /// A word that only matched by its keys on the other keyboard layout, or by scattered letters, marks nothing.
    static func marks(_ query: String, in text: String) -> [Range<Int>] {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map { Array(normalize(String($0))) }.filter { !$0.isEmpty }
        guard !terms.isEmpty else { return [] }
        // Each letter that counts in a search, with its place in the text. Spaces do not count, as in `normalize`.
        var letters = [Character](), places = [Int]()
        for (offset,c) in text.enumerated() where !c.isWhitespace {
            for n in String(c).precomposedStringWithCanonicalMapping.lowercased() { letters.append(n); places.append(offset) }
        }
        let initials = Array(chosung(String(letters)))
        func find(_ term: [Character], _ source: [Character]) -> Range<Int>? {
            guard term.count <= source.count else { return nil }
            for start in 0...(source.count - term.count) where Array(source[start..<start+term.count]) == term {
                return places[start]..<places[start+term.count-1]+1
            }
            return nil
        }
        var found = [Range<Int>]()
        for term in terms {
            if let range = find(term,letters) ?? (initials.count == letters.count ? find(term,initials) : nil) { found.append(range) }
        }
        // Words may name overlapping parts. Join them so that every letter is marked once.
        var joined = [Range<Int>]()
        for range in found.sorted(by:{ $0.lowerBound < $1.lowerBound }) {
            if let last = joined.last, range.lowerBound <= last.upperBound {
                joined[joined.count-1] = last.lowerBound..<max(last.upperBound,range.upperBound)
            } else { joined.append(range) }
        }
        return joined
    }
}

enum Cycle {
    static func index(current: Int?, delta: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let base = current ?? (delta >= 0 ? -1 : 0)
        return ((base + delta) % count + count) % count
    }
}

// Synthesized decoding fails as a whole when one field is missing, renamed or unknown
// (for example a Korean enum label changed in a later version). Settings decode field by field
// so that one such field falls back to its default instead of resetting every setting.
extension KeyedDecodingContainer {
    func value<T:Decodable>(_ key:Key, or fallback:T) -> T {
        (try? decodeIfPresent(T.self,forKey:key)) ?? fallback
    }
    func optional<T:Decodable>(_ key:Key) -> T? {
        try? decodeIfPresent(T.self,forKey:key)
    }
}

/// Decodes one element of a stored collection without failing the whole collection.
struct Lenient<T:Decodable>: Decodable {
    let value: T?
    init(from decoder:Decoder) throws { value = try? T(from:decoder) }
}
