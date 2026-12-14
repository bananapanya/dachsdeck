import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

enum SearchKey: String, CaseIterable, Codable {
    case space = "⌃⌥Space", d = "⌃⌥D", k = "⌃⌥K", shiftSpace = "⌃⇧Space", off = "사용 안 함"
    var code: Int {
        switch self {
        case .d: return kVK_ANSI_D
        case .k: return kVK_ANSI_K
        default: return kVK_Space
        }
    }
    var flags: Int { self == .shiftSpace ? controlKey | shiftKey : controlKey | optionKey }
}
enum CycleKey: String, CaseIterable, Codable {
    case option = "⌥ Tab", command = "⌘ Tab", extra = "⌃⌥ Tab", off = "사용 안 함"
    var flags: Int { self == .command ? cmdKey : self == .extra ? controlKey | optionKey : optionKey }
    var releaseFlag: NSEvent.ModifierFlags { self == .command ? .command : .option }
    var symbol: String { self == .command ? "command" : "option" }
}

struct Preferences: Equatable, Codable {
    var search: SearchKey = .space
    var cycle: CycleKey = .option
    var rescue = true
    var shortcutGuide: Bool? // Missing in older preferences and their input backups.
    var guideEnabled: Bool { shortcutGuide ?? true }
    var quiet = true
    var singleClick = false
    var gap = 0
    var options: DeckOptions?
    var commands: CommandMap?
    var scroll: ScrollSettings?
    var inputBackup: InputSettings?
    var rules: WindowRules?
    var order: WindowOrder? // Older preferences decode without a sort choice.
    static let key = "preferences.v2"
    static func read(_ db: UserDefaults) -> Self {
        if let data = db.data(forKey:key), var value = try? JSONDecoder().decode(Self.self,from:data) {
            if ![0,4,8,12,16].contains(value.gap) { value.gap = 0 }
            return value
        }
        var value = Preferences()
        value.cycle = db.bool(forKey:"noTab") ? .off : .option
        value.gap = db.bool(forKey:"spacing") ? 8 : 0
        return value
    }
    var searchHint: String { search == .off ? "메뉴 막대" : search.rawValue }
    func write(_ db: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { db.set(data,forKey:Self.key) }
    }
}

// Keep the OS as the single source of truth. Reading status never registers a login item.
enum LoginState: Equatable {
    case off, on, approval, unavailable
    init(_ status: SMAppService.Status) {
        switch status {
        case .notRegistered: self = .off
        case .enabled: self = .on
        case .requiresApproval: self = .approval
        case .notFound: self = .unavailable
        @unknown default: self = .unavailable
        }
    }
    var requested: Bool { self == .on || self == .approval }
    var explanation: String {
        switch self {
        case .off: return "다음 로그인부터 직접 실행합니다."
        case .on: return "Mac에 로그인하면 메뉴 막대에서 실행됩니다."
        case .approval: return "시스템 설정의 로그인 항목에서 허용해 주세요."
        case .unavailable: return "응용 프로그램 폴더로 옮겨 다시 열어 주세요."
        }
    }
}

extension DeckModel {
    func readLogin() {
        let state = LoginState(SMAppService.mainApp.status)
        if login != state { login = state }
    }
    func updateLogin(_ enabled: Bool) {
        guard !loginBusy, enabled != login.requested else { return }
        loginBusy = true
        loginError = ""
        defer { loginBusy = false; readLogin() }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "변경 실패 · " + error.localizedDescription
        }
    }
    func openLoginSettings() {
        cancel()
        SMAppService.openSystemSettingsLoginItems()
    }
    func openSettings() {
        hold = false
        message = ""
        settingsTab = .switcher
        if !testing && !demo { captureAllowed = CGPreflightScreenCaptureAccess() }
        settingsReturn = page
        readLogin()
        page = .settings
    }
    func setPreference<T>(_ field: WritableKeyPath<Preferences,T>, _ value: T) {
        let old = prefs
        var next = old
        next[keyPath:field] = value
        if let (key,owner) = next.inputs.basicCollision, old.inputs.basicCollision?.0 != key {
            feedback("\(key.label) · ‘\(owner.title(library))’의 연결을 먼저 해제하세요.")
            return
        }
        prefs = next
        if old.inputs != prefs.inputs { prefs.inputBackup = old.inputs }
        if old.gap != prefs.gap { gap = CGFloat(prefs.gap) }
        if !testing { prefs.write(.standard) }
        if old.options != prefs.options { appearanceChanged() }
        if old.search != prefs.search || old.cycle != prefs.cycle || old.rescue != prefs.rescue ||
            old.guideEnabled != prefs.guideEnabled || old.commands != prefs.commands { syncHotkeys() }
        else if old.scroll != prefs.scroll { syncScroll() }
    }
}

struct SettingsView: View {
    @ObservedObject var model: DeckModel
    private func bind<T>(_ field: WritableKeyPath<Preferences,T>) -> Binding<T> {
        Binding(get:{ model.prefs[keyPath:field] }, set:{ model.setPreference(field,$0) })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("설정").font(.system(size:21,weight:.bold))
                Picker("설정",selection:$model.settingsTab) {
                    ForEach(SettingsTab.allCases,id:\.self) { tab in Text(tab.rawValue).tag(tab) }
                }.pickerStyle(.segmented).labelsHidden().frame(width:180)
                Spacer()
                PadButton("단축키와 제스처",solid:true,action:model.openCommands) {
                    Label("단축키와 제스처",systemImage:"hand.draw").padding(.horizontal,12).frame(height:30)
                }
                PadButton("창 규칙",solid:true,action:{ model.openRules() }) {
                    Label("창 규칙",systemImage:"slider.horizontal.3").padding(.horizontal,12).frame(height:30)
                }
                PadButton("추가 설정",solid:true,action:{ model.page = .advanced }) {
                    Label("추가 설정",systemImage:"switch.2").padding(.horizontal,12).frame(height:30)
                }
            }.frame(height:40)
            if model.settingsTab == .switcher {
                SwitchSettings(model:model).padding(.vertical,10)
            } else {
                general.disabled(model.demo)
            }
            Color.line.frame(height:1)
            HStack {
                if !model.message.isEmpty {
                    Text(model.message).lineLimit(2).foregroundStyle(Color.warm)
                } else if model.demo {
                    Text("체험 모드 · 변경 사항은 저장되지 않음").foregroundStyle(Color.muted)
                } else if !model.failedKeys.isEmpty {
                    Text("단축키 충돌  " + model.failedKeys.joined(separator:"  ")).lineLimit(1).foregroundStyle(Color.warm)
                    PadButton("다시 등록",solid:true,action:model.syncHotkeys) { Text("다시 등록").padding(.horizontal,10).frame(height:30) }
                } else {
                    Circle().fill(model.access ? Color.accent : Color.warm).frame(width:7,height:7)
                    Text(model.access ? "손쉬운 사용 허용됨" : "창 전환과 다시 찾기에는 손쉬운 사용 권한이 필요해요").foregroundStyle(Color.muted)
                }
                Spacer()
                if !model.access && !model.demo {
                    PadButton("권한 설정",solid:true,action:model.request) { Text("권한 설정").padding(.horizontal,12).frame(height:32) }
                }
                PadButton("완료",primary:true,action:model.goBack) { Text("완료").fontWeight(.semibold).frame(width:82,height:32) }
            }.padding(.top,16)
        }.padding(.horizontal,30).padding(.vertical,22)
    }
    private var general: some View {
        HStack(alignment:.top,spacing:32) {
            VStack(alignment:.leading,spacing:0) {
                heading("power","실행 방식")
                row("로그인할 때 자동 실행",model.login.explanation) {
                    Toggle("자동 실행",isOn:Binding(get:{ model.login.requested },set:model.updateLogin))
                        .labelsHidden().toggleStyle(.switch).disabled(model.loginBusy)
                }
                row("메뉴 막대에서 시작","실행할 때 패널 숨기기") {
                    Toggle("조용히 시작",isOn:bind(\.quiet)).labelsHidden().toggleStyle(.switch)
                }
                PadButton("macOS 로그인 항목 열기",active:model.login == .approval,solid:true,action:model.openLoginSettings) {
                    Label("로그인 항목 열기",systemImage:"arrow.up.right.square").font(.system(size:12,weight:.medium))
                        .padding(.horizontal,10).frame(height:30)
                }.padding(.top,13)
                if !model.loginError.isEmpty {
                    Text(model.loginError).font(.system(size:12)).lineLimit(2).foregroundStyle(Color.warm).padding(.top,8)
                }
                Spacer()
                Text("종료하려면 메뉴 막대 아이콘을 우클릭하세요.")
                    .foregroundStyle(Color.muted).font(.system(size:12.5)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            }
            Color.line.frame(width:1)
            VStack(alignment:.leading,spacing:0) {
                heading("keyboard","단축키와 배치")
                row("검색 패널","창 찾기와 배치 열기") {
                    Picker("검색 패널",selection:bind(\.search)) {
                        ForEach(SearchKey.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width:130)
                }
                row("다시 찾기 바로 열기","⌃⌥R로 숨은 창만 모아 보기") {
                    Toggle("다시 찾기",isOn:bind(\.rescue)).labelsHidden().toggleStyle(.switch)
                }
                row("한 번 클릭으로 전환","여러 창 선택은 ⊕ 버튼으로") {
                    Toggle("한 번 클릭",isOn:bind(\.singleClick)).labelsHidden().toggleStyle(.switch)
                }
                row("창 사이 간격","새 배치에 적용") {
                    Picker("창 간격",selection:bind(\.gap)) {
                        ForEach([0,4,8,12,16],id:\.self) { Text($0 == 0 ? "없음" : "\($0) pt").tag($0) }
                    }.labelsHidden().frame(width:100)
                }
            }
        }.padding(.vertical,18)
    }
    func heading(_ symbol: String,_ name: String) -> some View {
        Label(name,systemImage:symbol).font(.system(size:15,weight:.semibold)).foregroundStyle(Color.primary).padding(.bottom,6)
    }
    func row<Content: View>(_ title: String,_ subtitle: String,@ViewBuilder _ control: () -> Content) -> some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:5) {
                    Text(title).font(.system(size:14,weight:.medium))
                    Text(subtitle).font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
                control().controlSize(.small)
            }.frame(height:65)
            Color.line.frame(height:1)
        }
    }
}
