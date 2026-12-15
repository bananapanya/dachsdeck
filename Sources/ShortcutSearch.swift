import Foundation

struct ShortcutSearch {
    private let terms: [String]
    private let chord: Chord
    private let usesInitials: Bool
    var isEmpty: Bool { terms.isEmpty }

    init(_ query: String) {
        terms = query.split { $0.isWhitespace || $0 == "›" }.map { Search.normalize(String($0)) }
        chord = Chord(query,typed:true)
        usesInitials = query.unicodeScalars.contains { (0x3131...0x314E).contains($0.value) }
    }

    func filter(_ groups: [ShortcutGroup]) -> [ShortcutGroup] {
        guard !isEmpty else { return groups }
        return groups.compactMap { group in
            let path = Search.normalize(group.title).replacingOccurrences(of:"›",with:"")
            let items = group.items.filter { item in
                if chord.matches(item.keys) { return true }
                if chord.keyOnly { return false }
                let text = path + Search.normalize(item.title)
                let initials = usesInitials ? Search.chosung(text) : ""
                return terms.allSatisfy { text.contains($0) || initials.contains($0) }
            }
            return items.isEmpty ? nil : ShortcutGroup(path:group.path,items:items)
        }
    }

    private struct Chord {
        private static let names: [(String,Character)] = [
            ("command","⌘"),("cmd","⌘"),("커맨드","⌘"),("커멘드","⌘"),
            ("option","⌥"),("alt","⌥"),("옵션","⌥"),("control","⌃"),("ctrl","⌃"),("컨트롤","⌃"),
            ("shift","⇧"),("시프트","⇧"),("쉬프트","⇧"),("function","🌐"),("펑션","🌐")
        ]
        private static let keys = [
            "up":"↑","down":"↓","left":"←","right":"→","위":"↑","아래":"↓","왼쪽":"←","오른쪽":"→",
            "spacebar":"space","스페이스":"space","스페이스바":"space","탭":"tab","escape":"esc",
            "enter":"↩","return":"↩","엔터":"↩","리턴":"↩","delete":"⌫","backspace":"⌫",
            "forwarddelete":"⌦","home":"↖","end":"↘","pageup":"⇞","pagedown":"⇟","-":"−"
        ]
        private var modifiers = Set<Character>()
        private let key: String
        private let isKey: Bool
        var keyOnly: Bool { isKey && (!modifiers.isEmpty || (key.count == 1 && key.first?.isASCII == true)) }

        init(_ label: String, typed: Bool = false) {
            // Typed queries keep word breaks: "option s" is a chord, "options" is a word.
            var rest = (typed ? Self.spaced(label) : Search.normalize(label))[...]
            func skipSpaces() { while rest.first == " " { rest.removeFirst() } }
            skipSpaces()
            while let first = rest.first {
                if "⌘⌥⌃⇧🌐".contains(first) {
                    modifiers.insert(first)
                    rest.removeFirst()
                } else if rest.hasPrefix("fn") {
                    modifiers.insert("🌐")
                    rest = rest.dropFirst(2)
                } else if typed, let (name,flag) = Self.names.first(where:{ rest.hasPrefix($0.0) && Self.ends(rest.dropFirst($0.0.count)) }) {
                    modifiers.insert(flag)
                    rest = rest.dropFirst(name.count)
                } else { break }
                skipSpaces()
                // Consume just the delimiter in "cmd++". The second plus is the key.
                if typed && rest.first == "+" && rest.count > 1 { rest.removeFirst() }
                skipSpaces()
            }
            let base = String(rest.filter { $0 != " " })
            let parsed = Self.keys[base] ?? base
            key = parsed
            isKey = parsed.count == 1 || ["space","tab","esc","help"].contains(parsed) ||
                (parsed.hasPrefix("f") && Int(parsed.dropFirst()) != nil)
        }

        private static func spaced(_ label: String) -> String {
            String(label.precomposedStringWithCanonicalMapping.lowercased().map { $0.isWhitespace ? " " : $0 })
        }
        // A spelled modifier name must end at a space, "+", a symbol or the end of the query.
        private static func ends(_ rest: Substring) -> Bool {
            guard let next = rest.first else { return true }
            return " +⌘⌥⌃⇧🌐".contains(next)
        }

        func matches(_ label: String) -> Bool {
            guard isKey || (key.isEmpty && !modifiers.isEmpty) else { return false }
            let other = Chord(label)
            if key.isEmpty { return modifiers.isSubset(of:other.modifiers) }
            // A complete chord is exact. A bare key finds all of its variants.
            return key == other.key && (modifiers.isEmpty || modifiers == other.modifiers)
        }
    }

    static func check(_ check:(Bool,String) -> Void) {
        let copy = ShortcutItem(title:"복사하기",keys:"⌘C",action:.mac(MacKey(code:8,flags:.maskCommand)),enabled:false)
        let groups = [
            ShortcutGroup(path:["편집","텍스트"],items:[copy,.init(title:"서식 복사",keys:"⇧⌘C")]),
            ShortcutGroup(title:"System",items:[.init(title:"Spotlight 검색",keys:"⌘Space"),
                                               .init(title:"영역 캡처",keys:"⇧⌘4"),.init(title:"Mission Control",keys:"⌃↑"),
                                               .init(title:"좌측 절반",keys:"fn⌃←")]),
            ShortcutGroup(title:"View",items:[.init(title:"Settings",keys:"⌘,"),.init(title:"Zoom In",keys:"⌘+"),
                                             .init(title:"Show Options",keys:"")])
        ]
        func results(_ query:String) -> [ShortcutItem] { ShortcutSearch(query).filter(groups).flatMap(\.items) }
        check(ShortcutSearch(" \n").isEmpty && ShortcutSearch("").filter(groups) == groups,"empty shortcut search")
        check(["⌘C","cmd+c","커맨드+C","Command C"].allSatisfy { results($0) == [copy] },
              "exact chord preserves disabled item and original action")
        check(results("CMD + shift + 4").map(\.keys) == ["⇧⌘4"] && results("cmd").count == 6,"modifier order and subset")
        check(results("ctrl+up") == results("⌃↑") && results("⌃↑").count == 1 &&
              results("fn ctrl left").map(\.keys) == ["fn⌃←"],"arrow names and Fn")
        check(results("Cmd+,").map(\.keys) == ["⌘,"] && results("Cmd++").map(\.keys) == ["⌘+"] &&
              results("c").map(\.keys) == ["⌘C","⇧⌘C"],"punctuation and bare keys")
        check(results("편집 텍스트").count == 2 && results("ㅂㅅ").count == 2 && results("캡처").count == 1 &&
              results("missionCONTROL").count == 1 && results("없는 기능").isEmpty,"menu path, title and Hangul initials")
        check(results("options").map(\.title) == ["Show Options"] && results("option s").isEmpty &&
              results(" cmd c ") == [copy],"modifier names only as whole words")
    }
}
