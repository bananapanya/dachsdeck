import AppKit

extension DachsDeck {
    /// macOS 27.3 can allow DachsDeck for chosen apps only. The answers are simulated, so this runs on any version.
    func checkPermission(_ check:(Bool,String)->Void) {
        let names = [(14,0),(26,5),(27,0),(27,2),(27,3),(28,0)].map { ControlPermission($0.0,$0.1) }
        check(names.map(\.perApp) == [false,false,false,false,true,true],"choosing apps starts with macOS 27.3")
        check(names[0].name == "손쉬운 사용" && names[1] == names[0] && names[2].name == "기기 제어 및 데이터 접근" &&
              names[3] == names[2] && names[4].name == "시스템 및 앱 보호 기능 오버라이드","permission is named as in System Settings")
        check(names[3].steps.isEmpty && names[4].steps.count == 3,"explain the list only where macOS does not")
        check(names[3].reminder(limited:false) == nil &&
              names[4].reminder(limited:false) != names[4].reminder(limited:true),"remind what to press next to System Settings")
        check(ControlReach.constant("kAXTrustedCheckOptionPrompt") as String? == "AXTrustedCheckOptionPrompt" &&
              ControlReach.constant("kAXNoSuchConstant") == nil,"look up a constant by name")

        func app(_ name:String,_ bundle:String?) -> AppInfo { AppInfo(pid:1,name:name,icon:nil,hidden:false,bundleID:bundle) }
        let apps = [app("Safari","a"),app("메모","b"),app("Xcode","c"),app("이름 없는 앱",nil)]
        func reach(_ allowed:[String?],trusted:Bool = true) -> ControlReach {
            ControlReach.now(apps,trusted:trusted,allows:{ allowed.contains($0) })
        }
        check(reach([nil]) == ControlReach() && reach([],trusted:false) == ControlReach() && reach([nil]).notice == nil,"full or no permission needs no notice")
        let some = reach(["a"]), one = reach(["a","b"])
        check(some.limited && some.blocked == ["b":"메모","c":"Xcode"] && one.blocked == ["c":"Xcode"],"find running apps that were left out")
        check(one.notice?.hasPrefix("‘Xcode’ 앱은 허용되지 않아") == true && some.notice?.contains("앱 2개는 허용되지 않아") == true,"say whose windows are missing")
        check(reach(["a","b","c"]).limited && reach(["a","b","c"]).notice == nil,"nothing is missing when every running app is allowed")

        let m = DeckModel()
        var syncs = 0
        m.reconnect = { syncs += 1 }
        m.access = true
        m.setReach(some); m.setReach(some); m.setReach(one)
        check(syncs == 1 && m.reach == one,"connect input again only when the reach changes")
        check(m.access && !m.filtersInput,"input filters rest while only some apps are allowed")
        m.setReach(ControlReach())
        check(syncs == 2 && m.filtersInput,"connect input again once every app is allowed")
        m.setReach(some)
        m.setPermission(false)
        check(m.reach == ControlReach() && !m.filtersInput && m.page == .welcome,"withdrawing the permission clears what was allowed")
    }
}
