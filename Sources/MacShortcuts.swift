import Carbon.HIToolbox
import CoreGraphics

struct MacKey: Equatable {
    static let guideEvent: Int64 = 0x4444434B47554944 // DDCKGUID
    let code: CGKeyCode
    let flags: CGEventFlags

    var label: String {
        var prefix = ""
        if flags.contains(.maskSecondaryFn) { prefix += "fn" }
        if flags.contains(.maskControl) { prefix += "⌃" }
        if flags.contains(.maskAlternate) { prefix += "⌥" }
        if flags.contains(.maskShift) { prefix += "⇧" }
        if flags.contains(.maskCommand) { prefix += "⌘" }
        switch Int(code) {
        case kVK_Tab: return prefix + "Tab"
        case kVK_Escape: return prefix + "Esc"
        default: return prefix + (KeyChord.labels[Int(code)] ?? "?")
        }
    }

    func events() -> [CGEvent] {
        // Isolate synthesized chords from the Command key that opened the guide.
        guard let source = CGEventSource(stateID:.privateState),
              let down = CGEvent(keyboardEventSource:source,virtualKey:code,keyDown:true),
              let up = CGEvent(keyboardEventSource:source,virtualKey:code,keyDown:false) else { return [] }
        for event in [down,up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData,value:Self.guideEvent)
        }
        return [down,up]
    }
}

enum MacShortcuts {
    private static func item(_ title:String, _ code:Int, _ flags:CGEventFlags) -> ShortcutItem {
        let key = MacKey(code:CGKeyCode(code),flags:flags)
        return ShortcutItem(title:title,keys:key.label,action:.mac(key))
    }

    // Apple's defaults. Local changes in System Settings can override these.
    // https://support.apple.com/ko-kr/102650
    static let groups: [ShortcutGroup] = {
        var groups = [
            ShortcutGroup(title:"앱과 데스크탑 전환",items:[
                item("앱 전환",kVK_Tab,.maskCommand),
                item("같은 앱의 다음 창",kVK_ANSI_Grave,.maskCommand),
                item("Mission Control",kVK_UpArrow,.maskControl),
                item("현재 앱의 모든 창 보기",kVK_DownArrow,.maskControl),
                item("왼쪽 데스크탑으로",kVK_LeftArrow,.maskControl),
                item("오른쪽 데스크탑으로",kVK_RightArrow,.maskControl)
            ]),
            ShortcutGroup(title:"시스템",items:[
                item("Spotlight 검색",kVK_Space,.maskCommand),
                item("이모지와 기호",kVK_Space,[.maskControl,.maskCommand]),
                item("화면 잠금",kVK_ANSI_Q,[.maskControl,.maskCommand]),
                item("앱 강제 종료 창 열기",kVK_Escape,[.maskAlternate,.maskCommand])
            ]),
            ShortcutGroup(title:"화면 캡처와 기록",items:[
                item("전체 화면 캡처",kVK_ANSI_3,[.maskShift,.maskCommand]),
                item("선택 영역 캡처",kVK_ANSI_4,[.maskShift,.maskCommand]),
                item("캡처 및 녹화 도구",kVK_ANSI_5,[.maskShift,.maskCommand])
            ]),
            ShortcutGroup(title:"창과 앱 관리",items:[
                item("전체 화면 전환",kVK_ANSI_F,[.maskControl,.maskCommand]),
                item("창 최소화",kVK_ANSI_M,.maskCommand),
                item("현재 앱 가리기",kVK_ANSI_H,.maskCommand),
                item("다른 앱 가리기",kVK_ANSI_H,[.maskAlternate,.maskCommand]),
                item("창 또는 탭 닫기",kVK_ANSI_W,.maskCommand),
                item("현재 앱 종료",kVK_ANSI_Q,.maskCommand)
            ])
        ]
        // https://support.apple.com/en-gb/guide/mac-help/mchl9674d0b0/26/mac/26
        if #available(macOS 15.0, *) {
            groups.append(ShortcutGroup(title:"창 배치",items:[
                item("왼쪽 절반",kVK_LeftArrow,[.maskSecondaryFn,.maskControl]),
                item("오른쪽 절반",kVK_RightArrow,[.maskSecondaryFn,.maskControl]),
                item("위쪽 절반",kVK_UpArrow,[.maskSecondaryFn,.maskControl]),
                item("아래쪽 절반",kVK_DownArrow,[.maskSecondaryFn,.maskControl]),
                item("화면 채우기",kVK_ANSI_F,[.maskSecondaryFn,.maskControl]),
                item("가운데 정렬",kVK_ANSI_C,[.maskSecondaryFn,.maskControl]),
                item("배치 전 크기로 복원",kVK_ANSI_R,[.maskSecondaryFn,.maskControl])
            ]))
        }
        groups.append(ShortcutGroup(title:"편집과 찾기",items:[
            item("모두 선택",kVK_ANSI_A,.maskCommand),
            item("오려두기",kVK_ANSI_X,.maskCommand),
            item("복사하기",kVK_ANSI_C,.maskCommand),
            item("붙여넣기",kVK_ANSI_V,.maskCommand),
            item("스타일에 맞춰 붙여넣기",kVK_ANSI_V,[.maskAlternate,.maskShift,.maskCommand]),
            item("실행 취소",kVK_ANSI_Z,.maskCommand),
            item("다시 실행",kVK_ANSI_Z,[.maskShift,.maskCommand]),
            item("찾기",kVK_ANSI_F,.maskCommand),
            item("다음 항목 찾기",kVK_ANSI_G,.maskCommand)
        ]))
        return groups
    }()

    static func check(_ check:(Bool,String) -> Void) {
        let items = groups.flatMap(\.items)
        func mapped(_ label:String, _ code:Int, _ flags:CGEventFlags) -> Bool {
            guard let item = items.first(where:{ $0.keys == label }),
                  case .mac(let key) = item.action else { return false }
            return key == MacKey(code:CGKeyCode(code),flags:flags)
        }
        check(mapped("⌘Tab",kVK_Tab,.maskCommand) && mapped("⇧⌘4",kVK_ANSI_4,[.maskShift,.maskCommand]),
              "Mac app switching and capture chords")
        check(mapped("⌃↑",kVK_UpArrow,.maskControl) && mapped("⌃→",kVK_RightArrow,.maskControl),
              "Mac desktop shortcuts omit Command")
        let tab = CommandTab()
        let pair = MacKey(code:CGKeyCode(kVK_Tab),flags:.maskCommand).events()
        check(pair.count == 2 && pair.allSatisfy { !tab.consume($0.type,event:$0) },
              "Mac app switching bypasses the optional DachsDeck switcher")
        if #available(macOS 15.0, *) {
            check(mapped("fn⌃←",kVK_LeftArrow,[.maskSecondaryFn,.maskControl]),"Mac tiling includes Fn")
        }
        check(items.allSatisfy { item in
            guard case .mac(let key) = item.action, !item.keys.contains("?"), item.keys == key.label else { return false }
            let pair = key.events()
            return pair.map(\.type) == [.keyDown,.keyUp] && pair.allSatisfy {
                $0.flags == key.flags && $0.getIntegerValueField(.keyboardEventKeycode) == Int64(key.code)
            }
        },"every Mac row creates a matching down and up event")
    }
}
