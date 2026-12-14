enum MacShortcuts {
    // Apple's defaults. Local changes in System Settings can override these.
    // https://support.apple.com/ko-kr/102650
    static let groups: [ShortcutGroup] = {
        var groups = [
            ShortcutGroup(title:"앱과 데스크탑 전환",items:[
                .init(title:"앱 전환",keys:"⌘Tab"),
                .init(title:"같은 앱의 다음 창",keys:"⌘`"),
                .init(title:"Mission Control",keys:"⌃↑"),
                .init(title:"현재 앱의 모든 창 보기",keys:"⌃↓"),
                .init(title:"왼쪽 데스크탑으로",keys:"⌃←"),
                .init(title:"오른쪽 데스크탑으로",keys:"⌃→")
            ]),
            ShortcutGroup(title:"시스템",items:[
                .init(title:"Spotlight 검색",keys:"⌘Space"),
                .init(title:"이모지와 기호",keys:"⌃⌘Space"),
                .init(title:"화면 잠금",keys:"⌃⌘Q"),
                .init(title:"앱 강제 종료 창 열기",keys:"⌥⌘Esc")
            ]),
            ShortcutGroup(title:"화면 캡처와 기록",items:[
                .init(title:"전체 화면 캡처",keys:"⇧⌘3"),
                .init(title:"선택 영역 캡처",keys:"⇧⌘4"),
                .init(title:"캡처 및 녹화 도구",keys:"⇧⌘5")
            ]),
            ShortcutGroup(title:"창과 앱 관리",items:[
                .init(title:"전체 화면 전환",keys:"⌃⌘F"),
                .init(title:"창 최소화",keys:"⌘M"),
                .init(title:"현재 앱 가리기",keys:"⌘H"),
                .init(title:"다른 앱 가리기",keys:"⌥⌘H"),
                .init(title:"창 또는 탭 닫기",keys:"⌘W"),
                .init(title:"현재 앱 종료",keys:"⌘Q")
            ])
        ]
        // https://support.apple.com/en-gb/guide/mac-help/mchl9674d0b0/26/mac/26
        if #available(macOS 15.0, *) {
            groups.append(ShortcutGroup(title:"창 배치",items:[
                .init(title:"왼쪽 절반",keys:"fn⌃←"),
                .init(title:"오른쪽 절반",keys:"fn⌃→"),
                .init(title:"위쪽 절반",keys:"fn⌃↑"),
                .init(title:"아래쪽 절반",keys:"fn⌃↓"),
                .init(title:"화면 채우기",keys:"fn⌃F"),
                .init(title:"가운데 정렬",keys:"fn⌃C"),
                .init(title:"배치 전 크기로 복원",keys:"fn⌃R")
            ]))
        }
        groups.append(ShortcutGroup(title:"편집과 찾기",items:[
            .init(title:"모두 선택",keys:"⌘A"),
            .init(title:"오려두기",keys:"⌘X"),
            .init(title:"복사하기",keys:"⌘C"),
            .init(title:"붙여넣기",keys:"⌘V"),
            .init(title:"스타일에 맞춰 붙여넣기",keys:"⌥⇧⌘V"),
            .init(title:"실행 취소",keys:"⌘Z"),
            .init(title:"다시 실행",keys:"⇧⌘Z"),
            .init(title:"찾기",keys:"⌘F"),
            .init(title:"다음 항목 찾기",keys:"⌘G")
        ]))
        return groups
    }()
}
