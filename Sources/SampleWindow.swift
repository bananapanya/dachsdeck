import SwiftUI

// The permission-free demo uses illustrations, never captures of other apps.
struct SampleWindow: View {
    let row: WindowItem

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x:size.width/440,y:size.height/326)
            let dark = row.pid == 2 || row.pid == 5
            let ink = 0x242C35, secondary = 0x708097
            func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:Int,_ radius:CGFloat = 0) {
                let rect = CGRect(x:x,y:y,width:w,height:h)
                context.fill(Path(roundedRect:rect,cornerRadius:radius),with:.color(Color(hex:color)))
            }
            func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ pt:CGFloat,_ color:Int,_ weight:Font.Weight = .regular,_ design:Font.Design = .default) {
                context.draw(Text(text).font(.system(size:pt,weight:weight,design:design)).foregroundColor(Color(hex:color)),at:CGPoint(x:x,y:y),anchor:.leading)
            }
            box(0,0,440,326,dark ? 0x1C222C : 0xFFFFFF)
            box(0,0,440,30,dark ? 0x343944 : 0xECEDEF)
            for (i,tint) in [0xFF6259,0xFEBB35,0x28C744].enumerated() {
                box(11+13*CGFloat(i),12,8,8,tint,4)
            }
            if row.pid == 1 {
                box(95,5,255,20,0xFFFFFF,5)
                label(row.title.hasPrefix("Apple") ? "developer.apple.com" : "kyoto.example",176,15,9,ink)
            } else {
                label(row.title,150,15,10,dark ? 0xEEEEEE : ink,.medium)
            }
            switch row.pid {
            case 1 where row.title.hasPrefix("Apple"):
                box(0,30,440,31,0x141619)
                label("Developer",19,45,13,0xFFFFFF,.semibold)
                label("Design     Develop     Distribute     Support",171,45,11,0xC6CAD0)
                label("Documentation",23,90,16,ink,.bold)
                box(22,110,393,1,0xDFE2E7)
                box(24,134,52,52,0xFF572C,13)
                if let icon = NSImage(systemSymbolName:"swift",accessibilityDescription:nil) {
                    var resolved = context.resolve(Image(nsImage:icon))
                    resolved.shading = .color(.white)
                    context.draw(resolved,in:CGRect(x:31,y:141,width:38,height:38))
                }
                label("Swift",94,153,29,ink,.bold)
                label("Frameworks and APIs",95,180,13,secondary)
                for (i,line) in ["SwiftUI","AppKit","ScreenCaptureKit"].enumerated() {
                    let y = CGFloat(i*34+220)
                    label(line,27,y,15,0x0066CC,.medium)
                    box(26,y+17,383,1,0xDFE2E7)
                }
            case 1:
                box(0,30,440,296,0xFFF5DF)
                label("FIELD NOTES",17,50,10,ink,.bold)
                label("Japan      /      Vol. 03",327,50,10,ink)
                box(0,70,440,210,0xDFEBE4)
                box(299,88,81,81,0xE27654,41)
                for (i,color) in [0x97B7AF,0x597F76,0x204941].enumerated() {
                    var hills = Path()
                    hills.move(to:CGPoint(x:0,y:280))
                    for x in stride(from:0,through:440,by:5) {
                        let wave = sin(Double(x)/64 + Double(i)*2.6)*24 + cos(Double(x)/27)*6
                        hills.addLine(to:CGPoint(x:CGFloat(x),y:min(280,CGFloat(182+i*35)+wave)))
                    }
                    hills.addLine(to:CGPoint(x:440,y:280))
                    context.fill(hills,with:.color(Color(hex:color)))
                }
                label("Kyoto",24,115,57,0x213D3A,.bold,.serif)
                label("교토의 작은 책방",24,301,15,ink,.semibold)
                label("01    /    08",352,301,11,ink)
            case 2:
                box(0,30,102,296,0x252B36)
                box(0,104,102,22,0x394252)
                label("EXPLORER",11,46,9,0xC8D2E1,.semibold)
                for (i,line) in ["⌄  DachsDeck","   ⌄  Sources","      App.swift","      Core.swift","      Model.swift","      Views.swift","   ⌄  Tests"].enumerated() {
                    label(line,9,68+CGFloat(i*16),10,0xC1CADA)
                }
                let code = ["import AppKit","","struct WindowBridge {","  let window: AXUIElement","","  func move(to frame: CGRect) {","    let point = frame.origin","    let size = frame.size","    apply(point, size)","  }","","  var title: String {","    name ?? \"Untitled\"","  }","}"]
                for (i,line) in code.enumerated() {
                    let y = CGFloat(i*17+49)
                    label(String(i+1),111,y,10,secondary,.regular,.monospaced)
                    label(line,137,y,12,[0xF48DCF,0x72C9F5,0xE7C278,0x88DBC9][i%4],.regular,.monospaced)
                }
                box(0,310,440,16,0x0877BA)
                label("  main",9,317,10,0xFFFFFF)
            case 3:
                box(0,30,124,296,0xF8F7F3)
                box(6,40,112,48,0xFFDF87,7)
                for (i,line) in ["신제품 기획안","팀 회의","아이디어","주간 기록","읽을 책"].enumerated() {
                    let y = CGFloat(i*56+56)
                    label(line,16,y,12,ink,.semibold)
                    box(17,y+16,73,4,0xC0BDAF,2)
                }
                label("신제품 기획안",144,71,23,ink,.bold)
                label("1차 시안",144,112,15,ink,.semibold)
                for (i,line) in ["핵심 기능 정리","사용자 인터뷰","시안 검토","팀 피드백"].enumerated() {
                    let y = CGFloat(i*34+148)
                    box(146,y-7,14,14,i < 2 ? 0xEFB024 : 0xD4D4D1,7)
                    if i < 2 { label("✓",148,y,11,0xFFFFFF,.bold) }
                    label(line,171,y,14,ink)
                }
            case 4:
                box(0,30,103,296,0xEDF0F5)
                for (i,line) in ["즐겨찾기","최근 항목","응용 프로그램","데스크탑","문서","다운로드"].enumerated() {
                    label(line,14,52+CGFloat(i*25),11,i == 0 ? secondary : ink)
                }
                for (i,line) in ["Brand","Icons","Type","Screens","Export","Notes"].enumerated() {
                    let x = CGFloat(i%3*105+134), y = CGFloat(i/3*117+69)
                    box(x,y,26,17,0x379CD6,4)
                    box(x,y+5,61,41,0x47ABE6,5)
                    box(x,y+10,61,36,0x7BD3FF,4)
                    label(line,x+11,y+61,12,ink)
                }
            default:
                let log = ["~ % cd DachsDeck","main % ./test.sh","","Building DachsDeck…","  Compile Sources","  Link DachsDeck","  Run checks","","✓  Window layout","✓  Keyboard shortcuts","✓  Switcher","","main % ▋"]
                for (i,line) in log.enumerated() {
                    label(line,16,CGFloat(i*20+54),13,line.hasPrefix("✓") ? 0x79DCAA : line.contains("%") ? 0x79C7FF : 0xDAE1EF,.regular,.monospaced)
                }
            }
        }.accessibilityHidden(true)
    }
}
