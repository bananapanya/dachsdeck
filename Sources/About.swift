import AppKit

enum ProjectLink {
    static let website = URL(string:"https://bananapanya.com/apps/dachsdeck/")!
    static let repository = URL(string:"https://github.com/bananapanya/dachsdeck")!
    static let issues = URL(string:"https://github.com/bananapanya/dachsdeck/issues")!
    static let sponsor = URL(string:"https://github.com/sponsors/splatoon-git")!
    static let all:[(String,URL)] = [("웹사이트",website),("GitHub",repository),("문의",issues),("후원하기",sponsor)]
}

enum AboutPanel {
    static let summary = "키보드로 창을 전환하고 메뉴 단축키를 찾는 도구"
    static var credits:NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacing = 6
        let plain:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:NSFont.smallSystemFontSize),
                                                  .paragraphStyle:style,.foregroundColor:NSColor.labelColor]
        let text = NSMutableAttributedString(string:summary + "\n",attributes:plain)
        for (index,(title,url)) in ProjectLink.all.enumerated() {
            if index > 0 { text.append(NSAttributedString(string:"  ·  ",attributes:plain)) }
            var link = plain
            link[.link] = url
            text.append(NSAttributedString(string:title,attributes:link))
        }
        return text
    }
    // DachsDeck is an accessory app, so the panel would open behind the front app.
    static func show() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options:[.credits:credits])
    }
}
