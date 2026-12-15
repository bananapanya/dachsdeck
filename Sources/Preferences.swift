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
        if let data = db.data(forKey:key) {
            if var value = try? JSONDecoder().decode(Self.self,from:data) {
                if ![0,4,8,12,16].contains(value.gap) { value.gap = 0 }
                return value
            }
            // The next write replaces the stored value. Keep unreadable data for recovery.
            db.set(data,forKey:key + ".unreadable")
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

extension Preferences {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init()
        search = c.value(.search,or:search)
        cycle = c.value(.cycle,or:cycle)
        rescue = c.value(.rescue,or:rescue)
        shortcutGuide = c.optional(.shortcutGuide)
        quiet = c.value(.quiet,or:quiet)
        singleClick = c.value(.singleClick,or:singleClick)
        gap = c.value(.gap,or:gap)
        options = c.optional(.options)
        commands = c.optional(.commands)
        scroll = c.optional(.scroll)
        inputBackup = c.optional(.inputBackup)
        rules = c.optional(.rules)
        order = c.optional(.order)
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
    func openSettings() { selectSettings(.general) }

    var settingsSection: SettingsSection {
        switch page {
        case .rules: return .rules
        case .commands: return .input(inputTab)
        case .advanced: return .files
        default: return settingsTab == .general ? .general : .switcher
        }
    }

    func selectSettings(_ section:SettingsSection) {
        if !page.isSettings { settingsReturn = page }
        hold = false
        recording = nil
        lastScroll = nil
        message = ""
        switch section {
        case .general, .switcher:
            settingsTab = section == .general ? .general : .switcher
            if !testing && !demo {
                captureAllowed = CGPreflightScreenCaptureAccess()
                readLogin()
            }
            page = .settings
        case .rules:
            ruleID = current.flatMap(ruleKey) ?? ruleOptions.first?.id
            page = .rules
        case .input(let tab):
            inputTab = tab
            page = .commands
        case .files: page = .advanced
        }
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

extension Page {
    var isSettings:Bool { self == .settings || self == .commands || self == .rules || self == .advanced }
}

enum SettingsSection:Hashable {
    case general, switcher, rules, input(InputTab), files
    static let sections:[Self] = [.general,.switcher,.rules,.input(.shortcuts),.input(.gestures),.input(.scroll),.input(.mac),.files]
    var name:String {
        switch self {
        case .general: return "일반"
        case .switcher: return "창 전환"
        case .rules: return "앱별 규칙"
        case .input(let tab): return tab.rawValue
        case .files: return "파일 및 업데이트"
        }
    }
    var symbol:String {
        switch self {
        case .general: return "gearshape"
        case .switcher: return "rectangle.on.rectangle"
        case .rules: return "slider.horizontal.3"
        case .input(.shortcuts): return "keyboard"
        case .input(.gestures): return "hand.draw"
        case .input(.scroll): return "computermouse"
        case .input(.mac): return "command"
        case .files: return "square.and.arrow.down"
        }
    }
}

struct SettingsView:View {
    @ObservedObject var model:DeckModel
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:3) {
                GlyphButton(name:"chevron.left",title:"뒤로  Esc",action:model.goBack)
                Text("설정").font(.system(size:18,weight:.semibold)).padding(.trailing,13)
                Color.line.frame(width:1,height:28).padding(.trailing,10)
                ForEach(SettingsSection.sections,id:\.self) { section in
                    let selected = model.settingsSection == section
                    PadButton(section.name,active:selected,action:{ model.selectSettings(section) }) {
                        VStack(spacing:5) {
                            Image(systemName:section.symbol).font(.system(size:16,weight:.medium)).frame(height:20)
                            Text(section.name).font(.system(size:12,weight:selected ? .semibold : .regular)).fixedSize()
                        }.padding(.horizontal,9).frame(maxWidth:.infinity).frame(height:52)
                    }.accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.horizontal,16).frame(height:70).background(Color.chrome)
            Color.line.frame(height:1)
            if model.page == .commands {
                CommandsView(model:model).id(model.inputTab)
            } else {
                Group {
                    switch model.settingsSection {
                    case .switcher: SwitchSettings(model:model).padding(.horizontal,28).padding(.vertical,12)
                    case .rules: RulesView(model:model)
                    case .files: AdvancedSettings(model:model,updater:model.updater)
                    default: GeneralSettings(model:model)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                Color.line.frame(height:1)
                footer
            }
        }
    }
    private var footer:some View {
        HStack(spacing:10) {
            if !model.message.isEmpty {
                Text(model.message).lineLimit(2)
            } else if model.demo {
                Label("예시 모드 · 변경 사항은 저장되지 않습니다",systemImage:"eye")
            } else if model.paused {
                Label("단축키와 스크롤 일시 중지됨",systemImage:"pause.circle")
            } else if !model.failedKeys.isEmpty {
                Text("등록 실패  " + model.failedKeys.joined(separator:"  ")).lineLimit(1).foregroundStyle(Color.warm)
                Button("다시 등록",action:model.syncHotkeys)
            } else if !model.access {
                Label("손쉬운 사용 권한 필요",systemImage:"exclamationmark.triangle").foregroundStyle(Color.warm)
            } else if model.page == .rules {
                KeyHint(key:"⌘ Z",name:"창 목록에서 자동 배치 되돌리기")
            } else {
                Label("손쉬운 사용 허용됨",systemImage:"checkmark.circle")
            }
            Spacer()
            if !model.access && !model.demo { Button("손쉬운 사용 설정…",action:model.request) }
            PadButton("완료",primary:true,action:model.goBack) { Text("완료").fontWeight(.semibold).frame(width:78,height:32) }
        }.font(.system(size:12.5)).foregroundStyle(Color.muted).padding(.horizontal,24).frame(height:58).background(Color.chrome)
    }
}

private struct GeneralSettings:View {
    @ObservedObject var model:DeckModel
    private func bind<T>(_ field: WritableKeyPath<Preferences,T>) -> Binding<T> {
        Binding(get:{ model.prefs[keyPath:field] }, set:{ model.setPreference(field,$0) })
    }
    private func option<T>(_ key:WritableKeyPath<DeckOptions,T>) -> Binding<T> {
        Binding(get:{ model.options[keyPath:key] },set:{ model.configure(key,$0) })
    }
    var body:some View {
        HStack(alignment:.top,spacing:32) {
            VStack(alignment:.leading,spacing:0) {
                heading("power","시작")
                Group {
                    row("로그인 시 자동 실행",model.login == .approval || model.login == .unavailable ? model.login.explanation : "") {
                        Toggle("로그인 시 자동 실행",isOn:Binding(get:{ model.login.requested },set:model.updateLogin))
                            .labelsHidden().toggleStyle(.switch).disabled(model.loginBusy)
                    }
                    row("시작 시 창 목록 숨기기") {
                        Toggle("시작 시 창 목록 숨기기",isOn:bind(\.quiet)).labelsHidden().toggleStyle(.switch)
                    }
                    Button("로그인 항목 설정…",action:model.openLoginSettings).padding(.top,12)
                    if !model.loginError.isEmpty {
                        Text(model.loginError).font(.system(size:12)).lineLimit(2).foregroundStyle(Color.warm).padding(.top,8)
                    }
                }.disabled(model.demo)
                heading("circle.lefthalf.filled","화면 모드").padding(.top,28)
                Picker("화면 모드",selection:option(\.theme)) {
                    ForEach(DeckTheme.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).padding(.top,10)
            }
            Color.line.frame(width:1)
            VStack(alignment:.leading,spacing:0) {
                heading("rectangle.split.2x1","창 선택과 배치")
                row("한 번 클릭으로 창 전환") {
                    Toggle("한 번 클릭으로 창 전환",isOn:bind(\.singleClick)).labelsHidden().toggleStyle(.switch)
                }.disabled(model.demo)
                row("창 사이 간격") {
                    Picker("창 사이 간격",selection:bind(\.gap)) {
                        ForEach([0,4,8,12,16],id:\.self) { Text($0 == 0 ? "없음" : "\($0) pt").tag($0) }
                    }.labelsHidden().frame(width:108)
                }.disabled(model.demo)
                row("빈 공간 채우기","절반에 배치한 뒤 반대쪽 창 선택") {
                    Toggle("빈 공간 채우기",isOn:option(\.suggest)).labelsHidden().toggleStyle(.switch)
                }
                row("두 창 크기 함께 조절","맞닿은 경계를 드래그해 비율 조절") {
                    Toggle("두 창 크기 함께 조절",isOn:option(\.linked)).labelsHidden().toggleStyle(.switch)
                }
            }
        }.padding(.horizontal,32).padding(.vertical,32)
    }
    func heading(_ symbol: String,_ name: String) -> some View {
        Label(name,systemImage:symbol).font(.system(size:15,weight:.semibold)).foregroundStyle(Color.primary).padding(.bottom,6)
    }
    func row<Content: View>(_ title: String,_ subtitle: String = "",@ViewBuilder _ control: () -> Content) -> some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:5) {
                    Text(title).font(.system(size:14,weight:.medium))
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size:12)).foregroundStyle(Color.muted).lineLimit(2).fixedSize(horizontal:false,vertical:true) }
                }
                Spacer(minLength:0)
                control().controlSize(.small)
            }.frame(height:65)
            Color.line.frame(height:1)
        }
    }
}
