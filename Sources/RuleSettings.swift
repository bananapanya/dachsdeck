import SwiftUI

extension DeckModel {
    var rules: WindowRules { demo ? demoRules : prefs.rules ?? WindowRules() }
    func updateRules(_ edit: (inout WindowRules) -> Void) {
        var value = rules
        edit(&value)
        if demo { demoRules = value }
        else {
            automation.rulesChanged(value)
            if value.reconnect && !rules.reconnect && access {
                _ = automation.plan(rows:rows,screens:screens,rules:value,gap:gap,background:false)
            }
            setPreference(\.rules,value)
        }
    }
    func ruleKey(_ row: WindowItem) -> String? {
        demo ? "demo." + row.app : row.bundleID
    }
    func windowExcluded(_ row:WindowItem) -> Bool {
        (demo ? demoExcluded : excludedWindows).contains(row.id)
    }
    func appExcluded(_ row:WindowItem) -> Bool {
        guard let key = ruleKey(row) else { return false }
        return rules.apps[key]?.excluded == true
    }
    func excludedFromSwitch(_ row:WindowItem) -> Bool { windowExcluded(row) || appExcluded(row) }
    func toggleWindowExclusion(_ row:WindowItem) {
        guard !appExcluded(row) else { return }
        hold = false
        if demo { demoExcluded.formSymmetricDifference([row.id]) }
        else { excludedWindows.formSymmetricDifference([row.id]) }
        feedback(windowExcluded(row) ? "이번 실행 동안 이 창을 빠른 전환에서 제외합니다" : "빠른 전환에 다시 표시합니다")
    }
    var ruleOptions: [AppRule] {
        var choices = rules.apps
        for row in rows {
            guard let id = ruleKey(row), choices[id] == nil else { continue }
            choices[id] = AppRule(id:id,name:row.app)
        }
        return choices.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func openRules(for row:WindowItem? = nil) {
        hold = false
        rulesReturn = page
        ruleID = (row ?? current).flatMap(ruleKey) ?? ruleOptions.first?.id
        page = .rules
    }
    func applyRule(_ rule: AppRule) {
        guard let tile = rule.tile, let row = rows.first(where: { ruleKey($0) == rule.id && $0.canAutoPlace }),
              let target = rule.destination(for:row,screens:screens) else { return }
        clearGroup()
        choose(row)
        destination = target.id
        page = .deck
        arrange(tile)
    }
}

struct RulesView: View {
    @ObservedObject var model: DeckModel
    private var choices: [AppRule] { model.ruleOptions }
    private var selection: AppRule? { choices.first { $0.id == model.ruleID } ?? choices.first }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                GlyphButton(name:"chevron.left",title:"돌아가기",action:model.goBack)
                Text("창 규칙").font(.system(size:21,weight:.bold))
                if model.demo { Text("체험").foregroundStyle(Color.accent) }
                Spacer()
                if model.loading { ProgressView().controlSize(.small) }
                else if !model.demo { GlyphButton(name:"arrow.clockwise",title:"창 목록 새로고침",action:{ model.refresh() }) }
                BannerIcon(size:35)
            }.padding(.horizontal,24).frame(height:64)
            Color.line.frame(height:1)
            HStack(spacing:0) {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:3) {
                        Text("열린 창과 저장된 앱").font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted).padding(9)
                        ForEach(choices) { rule in
                            PadButton(rule.name,active:rule.id == selection?.id,action:{ model.ruleID = rule.id }) {
                                HStack(spacing:9) {
                                    if let row = model.rows.first(where:{ model.ruleKey($0) == rule.id }) { ItemIcon(row:row,size:26) }
                                    else { Image(systemName:"app.dashed").frame(width:26) }
                                    Text(rule.name).lineLimit(1)
                                    Spacer(minLength:2)
                                    if rule.tile != nil { Image(systemName:"rectangle.split.2x1") }
                                    if rule.excluded { Image(systemName:"eye.slash") }
                                }.padding(.horizontal,9).frame(height:41)
                            }
                        }
                    }.padding(12)
                }.frame(width:272).background(.black.opacity(0.1))
                Color.line.frame(width:1)
                VStack(alignment:.leading,spacing:16) {
                    if let rule = selection { editor(rule) }
                    else {
                        Text(model.access ? "앱에서 창을 연 뒤 새로고침하세요." : "앱별 규칙을 만들려면 손쉬운 사용 권한을 허용하세요.")
                            .foregroundStyle(Color.muted)
                    }
                    Spacer(minLength:0)
                    Color.line.frame(height:1)
                    HStack {
                        Label("모니터 재연결 시 창 복원",systemImage:"display.2").font(.system(size:14,weight:.semibold))
                        Spacer()
                        Toggle("모니터 재연결 시 창 복원",isOn:Binding(get:{ model.rules.reconnect },set:{ on in
                            model.updateRules { $0.reconnect = on }
                        })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    Text("DachsDeck이 실행 중일 때 열린 창의 위치와 크기를 기억합니다. 모니터를 다시 연결하면 같은 창을 원래 화면으로 돌려놓습니다.")
                        .font(.system(size:12.5)).foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                }.padding(24).frame(maxWidth:.infinity,alignment:.leading)
            }
            Color.line.frame(height:1)
            HStack {
                Text(model.demo ? "체험 중 변경한 규칙은 저장되지 않습니다." : "규칙은 이 Mac에 저장됩니다. 자동 배치는 패널에서 ⌘Z로 되돌릴 수 있어요.")
                    .foregroundStyle(Color.muted).font(.system(size:12))
                Spacer()
                PadButton("완료",primary:true,action:model.goBack) { Text("완료").fontWeight(.semibold).frame(width:78,height:31) }
            }.padding(.horizontal,24).frame(height:58)
        }
    }

    private func editor(_ rule: AppRule) -> some View {
        let opened = model.rows.first { model.ruleKey($0) == rule.id && $0.canAutoPlace }
        let target = opened.flatMap { rule.destination(for:$0,screens:model.screens) }
        func change(_ update: (inout AppRule) -> Void) {
            var edited = rule
            update(&edited)
            model.updateRules { $0.save(edited) }
        }
        return VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(rule.name).font(.system(size:18,weight:.bold)).lineLimit(1)
                Spacer()
                PadButton("이 앱의 규칙 초기화",action:{ model.updateRules { $0.apps[rule.id] = nil } }) {
                    Text("초기화").font(.system(size:12)).padding(.horizontal,8).frame(height:26)
                }.disabled(!rule.configured)
            }
            HStack {
                Text("빠른 전환 목록에서 제외")
                Spacer()
                Toggle("빠른 전환에서 제외",isOn:Binding(get:{ rule.excluded },set:{ on in change { $0.excluded = on } }))
                    .toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            Text("검색 패널에서는 이 앱의 창을 계속 찾을 수 있어요.").font(.system(size:12)).foregroundStyle(Color.muted)
            Color.line.frame(height:1)
            HStack {
                Text("앱 실행 시 첫 창 배치")
                Spacer()
                if let tile = rule.tile { TileIcon(tiles:[tile]).foregroundStyle(Color.accent) }
                Picker("배치",selection:Binding(get:{ rule.tile },set:{ tile in
                    change { $0.tile = tile; if tile == nil { $0.displayKey = nil; $0.displayName = nil } }
                })) {
                    Text("사용 안 함").tag(nil as Tile?)
                    ForEach(Tile.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }.labelsHidden().frame(width:162)
            }
            HStack {
                Text("대상 모니터")
                Spacer()
                Menu {
                    Button("창이 열린 화면") { change { $0.displayKey = nil; $0.displayName = nil } }
                    ForEach(Array(model.screens.enumerated()),id:\.element.id) { index, screen in
                        Button("\(index+1)  ·  \(screen.name)") { change { $0.displayKey = screen.key; $0.displayName = screen.name } }
                    }
                } label: { Text(rule.displayName ?? "창이 열린 화면").lineLimit(1) }.frame(width:205)
            }.disabled(rule.tile == nil)
            HStack(spacing:10) {
                Text(opened != nil && rule.tile != nil && target == nil ? "대상 모니터를 확인하세요." : "숨김·최소화·전체 화면 창은 건너뜁니다.")
                    .font(.system(size:12)).foregroundStyle(Color.muted)
                Spacer()
                PadButton("지금 적용",solid:true,action:{ model.applyRule(rule) }) {
                    Text("지금 적용").padding(.horizontal,12).frame(height:29)
                }.disabled(rule.tile == nil || target == nil)
            }
        }
    }
}
