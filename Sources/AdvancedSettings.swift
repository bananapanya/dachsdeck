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
        // Until the first change there is no stored map, and a basic key may have taken a default placement key.
        let prefs = file.prefs, map = prefs.map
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
    // An automatic restart must not undo what someone set up by hand and expects to last until they quit.
    var restartsQuietly:Bool {
        !busy && !hold && !loading && !fileDialog && !demo && !paused && session.minimized.isEmpty && session.pair == nil &&
            session.aliases.isEmpty && excludedWindows.isEmpty
    }
    func checkUpdates() {
        // A copy that cannot replace itself still learns about new versions; only installing is off.
        updater.check()
        selectSettings(.files)
    }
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
                feedback("설정 파일 내보내기 완료")
                return
            }
            let handle = try FileHandle(forReadingFrom:url)
            defer { try? handle.close() }
            var file = try SettingsFile.decode(handle.read(upToCount:1_048_577) ?? Data())
            let alert = NSAlert()
            alert.window.level = .popUpMenu
            alert.messageText = "기존 설정과 저장한 배치를 교체할까요?"
            alert.informativeText = "단축키, 스크롤, 앱별 규칙과 배치 \(file.sets.count)개를 가져옵니다. 작업 공간을 열 때 등록된 앱이 실행될 수 있습니다."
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
            feedback(failedKeys.isEmpty ? "설정 파일 가져오기 완료" : "가져오기 완료 · 단축키 충돌을 확인하세요")
        } catch { feedback(importing ? "가져오기 실패 · 설정 파일을 확인하세요" : "설정 파일 저장 실패") }
    }
}

struct AdvancedSettings:View {
    @ObservedObject var model:DeckModel
    @ObservedObject var updater:DeckUpdater
    var body:some View {
        VStack(alignment:.leading,spacing:22) {
            HStack(spacing:14) {
                BannerIcon(size:62)
                VStack(alignment:.leading,spacing:4) {
                    Text("DachsDeck").font(.system(size:20,weight:.semibold))
                    Text("버전 " + UpdatePackage.current).foregroundStyle(Color.muted)
                }
            }
            Color.line.frame(height:1)
            HStack(alignment:.top,spacing:32) {
                VStack(alignment:.leading,spacing:16) {
                    Label("설정 파일",systemImage:"doc").font(.headline)
                    Text("설정과 저장한 배치를 JSON 파일로 옮깁니다.").foregroundStyle(Color.muted)
                    HStack(spacing:10) {
                        Button("가져오기…") { model.transferSettings(importing:true) }
                        Button("내보내기…") { model.transferSettings(importing:false) }
                    }
                    Text("로그인 항목과 자동 업데이트는 이 Mac의 설정을 유지합니다.")
                        .font(.system(size:12)).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                }.frame(maxWidth:.infinity,alignment:.leading)
                Color.line.frame(width:1)
                VStack(alignment:.leading,spacing:16) {
                    Label("업데이트",systemImage:"arrow.triangle.2.circlepath").font(.headline)
                    Toggle("업데이트 자동 확인",isOn:Binding(get:{ model.options.autoUpdate },set:{ model.configure(\.autoUpdate,$0) }))
                        .toggleStyle(.switch).controlSize(.small).disabled(updater.blocked != nil)
                    Text("하루 한 번 GitHub에서 확인합니다. 새 버전은 Mac을 5분 넘게 쓰지 않을 때 설치하고 DachsDeck을 다시 엽니다.")
                        .font(.system(size:12)).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                    HStack {
                        Button("지금 확인") { updater.check() }.disabled(updater.checking || updater.staged || updater.installing)
                        if let version = updater.available {
                            Button("\(version) 설치 후 재시작",action:updater.update).disabled(updater.checking || updater.blocked != nil)
                        }
                        if updater.staged {
                            Button("설치 후 재시작",action:updater.update).disabled(updater.installing)
                            Button("취소",action:updater.cancel).disabled(updater.installing)
                        }
                    }
                    Text("현재 버전 " + UpdatePackage.current + (updater.summary.isEmpty ? "" : " · " + updater.summary))
                        .lineLimit(3).foregroundStyle(Color.muted)
                    if let reason = updater.blocked {
                        Text(reason).font(.system(size:12)).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                    }
                    if let failure = updater.lastFailure {
                        Text(failure).lineLimit(3).foregroundStyle(Color.warm)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.disabled(model.demo)
        }.padding(34)
    }
}

// Shown only while a newer version is known, never for a plain check or its failure.
struct UpdateBadge:View {
    @ObservedObject var updater:DeckUpdater
    var action:() -> Void
    var body:some View {
        if let text = updater.badge, let version = updater.pendingVersion {
            Button(action:action) {
                ViewThatFits(in:.horizontal) {
                    Label(text,systemImage:"arrow.down.circle").padding(.horizontal,9)
                    Image(systemName:"arrow.down.circle").padding(.horizontal,5)
                }
                .font(.system(size:11.5,weight:.semibold)).foregroundStyle(Color.ink)
                .frame(height:22).background(Color.primaryButton,in:Capsule())
            }
            .buttonStyle(.plain).focusable(false)
            .help("DachsDeck \(version) · 눌러서 업데이트 화면 열기").accessibilityLabel(text)
        }
    }
}
