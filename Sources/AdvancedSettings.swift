import SwiftUI
import UniformTypeIdentifiers

struct SettingsFile:Codable {
    var version = 1
    var prefs:Preferences
    var sets:[Workset]

    init(_ preferences:Preferences, _ library:[Workset]) {
        prefs = preferences
        prefs.inputBackup = nil
        prefs.options?.autoUpdate = false
        sets = library
    }
    static func decode(_ data:Data) throws -> SettingsFile {
        guard data.count <= 1_048_576 else { throw CocoaError(.fileReadTooLarge) }
        let file = try JSONDecoder().decode(Self.self,from:data)
        let prefs = file.prefs, map = prefs.commands ?? CommandMap()
        let commands = Set(DeckCommand.all(file.sets))
        guard file.version == 1, file.sets.count <= Shelf.capacity,
              file.sets.allSatisfy(\.valid), Set(file.sets.map(\.id)).count == file.sets.count,
              [0,4,8,12,16].contains(prefs.gap),
              map.keys.keys.allSatisfy({ $0 == .gesture || commands.contains($0) }),
              map.keys.values.allSatisfy({ $0.valid && prefs.reservedKeys[$0] == nil }),
              Set(map.keys.values).count == map.keys.count,
              map.directions.values.allSatisfy(commands.contains),
              (prefs.rules?.apps ?? [:]).allSatisfy({ !$0.key.isEmpty && $0.key == $0.value.id }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return file
    }
}

extension DeckModel {
    func transferSettings(importing:Bool) {
        guard !demo, !testing, !fileDialog else { return }
        fileDialog = true
        defer { fileDialog = false }
        let panel:NSSavePanel = importing ? NSOpenPanel() : NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.level = .popUpMenu
        panel.title = importing ? "닥스덱 설정 가져오기" : "닥스덱 설정 내보내기"
        if !importing { panel.nameFieldStringValue = "DachsDeck.json" }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if !importing {
                let data = try JSONEncoder().encode(SettingsFile(prefs,savedSets))
                try data.write(to:url,options:.atomic)
                feedback("설정과 조합을 내보냈어요")
                return
            }
            let handle = try FileHandle(forReadingFrom:url)
            defer { try? handle.close() }
            var file = try SettingsFile.decode(handle.read(upToCount:1_048_577) ?? Data())
            let alert = NSAlert()
            alert.window.level = .popUpMenu
            alert.messageText = "이 Mac의 설정과 조합을 바꿀까요?"
            alert.informativeText = "단축키, 스크롤, 창 규칙과 조합 \(file.sets.count)개를 가져옵니다. 기존 조합을 대체하며 작업 공간에 등록한 앱이 실행될 수 있습니다."
            alert.addButton(withTitle:"취소")
            alert.addButton(withTitle:"가져오기")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            var options = file.prefs.options ?? DeckOptions()
            options.autoUpdate = self.options.autoUpdate
            file.prefs.options = options
            file.prefs.inputBackup = nil
            prefs = file.prefs
            prefs.write(.standard)
            gap = CGFloat(prefs.gap)
            library = file.sets
            automation = WindowAutomation()
            session.pair = nil
            syncHotkeys()
            appearanceChanged()
            feedback(failedKeys.isEmpty ? "설정과 조합을 가져왔어요" : "가져오기 완료 · 단축키 충돌을 확인하세요")
        } catch { feedback(importing ? "설정 파일을 확인하세요. 기존 설정을 유지했어요" : "파일을 저장하지 못했어요") }
    }
}

struct AdvancedSettings:View {
    @ObservedObject var model:DeckModel
    @ObservedObject var updater:DeckUpdater
    private func bind<T>(_ key:WritableKeyPath<DeckOptions,T>) -> Binding<T> {
        Binding(get:{ model.options[keyPath:key] },set:{ model.configure(key,$0) })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("추가 설정").font(.system(size:20,weight:.bold))
                if model.demo { Text("체험 모드").foregroundStyle(Color.accent) }
                Spacer()
                BannerIcon(size:40)
            }.frame(height:62)
            Color.line.frame(height:1)
            HStack(alignment:.top,spacing:32) {
                VStack(alignment:.leading,spacing:0) {
                    section("화면과 전환","display")
                    HStack {
                        Text("테마")
                        Spacer()
                        Picker("테마",selection:bind(\.theme)) {
                            ForEach(DeckTheme.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                        }.labelsHidden().pickerStyle(.segmented).frame(width:214)
                    }.frame(height:43)
                    toggle("모니터별 전환","포인터가 있는 화면에서 전환을 시작합니다.",\.displayOnly)
                    toggle("선택한 창 강조","실제 창의 가장자리를 파란색으로 표시합니다.",\.outline)
                    section("배치","rectangle.split.2x1")
                    toggle("빈 공간 채우기","한쪽에 배치하면 반대편에 놓을 창을 제안합니다.",\.suggest)
                    toggle("두 창 크기 함께 조절","나란히 배치한 두 창의 공통 경계를 드래그하세요.",\.linked)
                }
                Color.line.frame(width:1)
                VStack(alignment:.leading,spacing:0) {
                    section("설정 파일","square.and.arrow.up")
                    Text("단축키, 제스처, 스크롤, 창 규칙과 작업 공간을 JSON 파일로 옮깁니다. 로그인 항목과 자동 업데이트 선택은 이 Mac에 유지합니다.")
                        .foregroundStyle(Color.muted).lineSpacing(4).fixedSize(horizontal:false,vertical:true).padding(.vertical,10)
                    HStack {
                        fileButton("내보내기",false)
                        fileButton("가져오기",true)
                    }.padding(.bottom,24)
                    section("업데이트","arrow.triangle.2.circlepath")
                    toggle("자동 업데이트","하루 한 번 GitHub에서 확인하고 종료할 때 설치합니다.",\.autoUpdate)
                    Text(updater.status).lineLimit(3).foregroundStyle(Color.muted).padding(.vertical,10)
                    HStack {
                        Button("지금 확인") { updater.check() }.disabled(updater.checking)
                        if let version = updater.available {
                            Button("\(version) 설치 예약") { updater.prepare(version) }.disabled(updater.checking)
                        }
                        if updater.staged { Button("예약 취소",action:updater.cancel) }
                    }
                }.disabled(model.demo)
            }.padding(.vertical,12)
            Color.line.frame(height:1)
            HStack {
                Text(model.message.isEmpty ? "별명, 즐겨찾기와 배치 이력은 실행 중에만 유지합니다." : model.message)
                    .foregroundStyle(Color.muted)
                Spacer()
                PadButton("완료",primary:true,action:model.goBack) { Text("완료").frame(width:75,height:32) }
            }.frame(height:55)
        }.padding(.horizontal,30)
    }
    func fileButton(_ label:String,_ importing:Bool) -> some View {
        PadButton(label,solid:true,action:{ model.transferSettings(importing:importing) }) {
            Text(label).padding(.horizontal,16).frame(height:31)
        }
    }
    func section(_ label:String,_ symbol:String) -> some View {
        Label(label,systemImage:symbol).foregroundStyle(Color.accent).font(.system(size:15,weight:.semibold)).frame(height:36)
    }
    func toggle(_ title:String,_ description:String,_ field:WritableKeyPath<DeckOptions,Bool>) -> some View {
        HStack {
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.system(size:14,weight:.medium))
                Text(description).foregroundStyle(Color.muted).font(.system(size:12)).lineLimit(2).fixedSize(horizontal:false,vertical:true)
            }
            Spacer()
            Toggle(title,isOn:bind(field)).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.frame(height:70).overlay(alignment:.bottom) { Color.line.frame(height:1) }
    }
}
