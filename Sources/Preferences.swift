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
    /// The same modifiers with the key above Tab walk through the windows of the app in front.
    /// macOS already does that with ⌘`, so there is none while ⌘Tab is the switch key.
    var appKey: String? { self == .option ? "⌥ `" : self == .extra ? "⌃⌥ `" : nil }
}

struct Preferences: Equatable, Codable {
    var search: SearchKey = .space
    var cycle: CycleKey = .option
    var rescue = true
    var shortcutGuide: Bool? // Missing in older preferences and their input backups.
    var guideEnabled: Bool { shortcutGuide ?? true }
    /// True while the key above Tab starts a switch between the windows of one app from anywhere.
    var appCycle: Bool { cycle.appKey != nil && options?.appCycle ?? false }
    var quiet = true
    var singleClick = false
    var gap = 0
    var options: DeckOptions?
    var commands: CommandMap?
    var scroll: ScrollSettings?
    var remap: RemapSettings?
    var inputBackup: InputSettings?
    var rules: WindowRules?
    var order: WindowOrder? // Older preferences decode without a sort choice.
    var slots: [Int:AppSlot]?
    var map: CommandMap {
        if let commands { return commands }
        var value = CommandMap()
        value.yield(to:InputSettings(search:search,rescue:rescue).basicKeys)
        return value
    }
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
        remap = c.optional(.remap)
        inputBackup = c.optional(.inputBackup)
        rules = c.optional(.rules)
        order = c.optional(.order)
        slots = c.optional(.slots)
        if var saved = commands {
            saved.adoptPlacementKeys(inputs.basicKeys)
            commands = saved
        }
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
        case .approval: return "시스템 설정의 로그인 항목에서 허용하세요."
        case .unavailable: return "응용 프로그램 폴더로 옮겨 다시 여세요."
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
        let basics = next.inputs.basicKeys
        next.commands?.yield(to:basics)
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
            old.guideEnabled != prefs.guideEnabled || old.commands != prefs.commands || old.slots != prefs.slots ||
            old.options?.grab != prefs.options?.grab || old.options?.shareKeys != prefs.options?.shareKeys ||
            old.appCycle != prefs.appCycle { syncHotkeys() }
        else if old.scroll != prefs.scroll { syncScroll() }
    }
}

extension Page {
    var isSettings:Bool { self == .settings || self == .commands || self == .rules || self == .advanced }
}

enum SettingsSection:Hashable {
    case general, switcher, rules, input(InputTab), files
    static let sections:[Self] = [.general,.switcher,.rules,.input(.shortcuts),.input(.gestures),.input(.scroll),.input(.remap),.input(.mac),.files]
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
        case .input(.remap): return "arrow.left.arrow.right.square"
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
                Label("‘\(model.permission.name)’ 권한 필요",systemImage:"exclamationmark.triangle").foregroundStyle(Color.warm)
            } else if model.page == .rules {
                KeyHint(key:"⌘ Z",name:"창 목록에서 자동 배치 되돌리기")
            } else if model.reach.limited {
                Label("일부 앱만 허용됨 · " + ControlPermission.unsure,systemImage:"exclamationmark.triangle").foregroundStyle(Color.warm)
            } else {
                Label("권한 허용됨",systemImage:"checkmark.circle")
            }
            Spacer()
            if (!model.access || model.reach.limited) && !model.demo { Button("권한 설정…",action:model.request) }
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
    private func toggle(_ title:String,_ note:String = "",_ value:Binding<Bool>) -> some View {
        Toggle(isOn:value) {
            Text(title)
            if !note.isEmpty { Text(note).font(.system(size:11.5)).foregroundStyle(.secondary) }
        }
    }
    var body:some View {
        Form {
            Section("창 옮기기와 배치") {
                toggle("⌃⌥를 누른 채 드래그해 창 옮기기","창 안 아무 곳이나 잡으면 됩니다. 화면 끝에 놓으면 그 자리에 맞추고, 오른쪽 버튼은 크기를 조절합니다.",option(\.grab))
                Picker("창 사이 간격",selection:bind(\.gap)) {
                    ForEach([0,4,8,12,16],id:\.self) { Text($0 == 0 ? "없음" : "\($0) pt").tag($0) }
                }.disabled(model.demo)
                toggle("절반에 배치한 뒤 반대쪽 창 고르기","",option(\.suggest))
                toggle("나란히 놓은 두 창의 경계 함께 움직이기","",option(\.linked))
            }
            Section("창 목록") {
                toggle("브라우저 탭도 검색","탭 제목은 검색하거나 ⌘3으로 탭을 모아 볼 때만 읽고 저장하지 않습니다.",option(\.tabs))
                toggle("한 번 클릭으로 창 전환","",bind(\.singleClick)).disabled(model.demo)
                Picker("화면 모드",selection:option(\.theme)) {
                    ForEach(DeckTheme.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
            }
            Section("시작") {
                toggle("로그인 시 자동 실행",model.login == .approval || model.login == .unavailable ? model.login.explanation : "",
                       Binding(get:{ model.login.requested },set:model.updateLogin)).disabled(model.loginBusy)
                toggle("시작 시 창 목록 숨기기","",bind(\.quiet))
                LabeledContent("로그인 항목") { Button("시스템 설정 열기…",action:model.openLoginSettings) }
                if !model.loginError.isEmpty { Text(model.loginError).foregroundStyle(Color.warm) }
            }.disabled(model.demo)
        }.formStyle(.grouped).scrollContentBackground(.hidden).controlSize(.small).frame(maxWidth:680)
    }
}
