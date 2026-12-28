import AppKit
import ApplicationServices

/// The macOS permission that lets DachsDeck read and move windows. macOS 27 renamed it. From 27.3 people add the app
/// to a list instead of answering a prompt, and can allow only the apps they choose.
struct ControlPermission: Equatable {
    /// As System Settings shows it.
    let name: String
    let perApp: Bool

    init(_ major: Int, _ minor: Int = 0) {
        perApp = (major,minor) >= (27,3)
        name = perApp ? "시스템 및 앱 보호 기능 오버라이드" : major >= 27 ? "기기 제어 및 데이터 접근" : "손쉬운 사용"
    }
    static let current: ControlPermission = {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return ControlPermission(system.majorVersion,system.minorVersion)
    }()

    /// These change input on its way to every app. With chosen apps macOS 27.3 still connects such a listener and calls
    /// it enabled, but never passes it anything. Rectangle and Neru measured this. It was not tried here.
    static let stopped = "⌃⌥ 드래그, 스크롤 방향, ⌘Tab 전환이 동작하지 않습니다"

    /// Shown on the first page. The list in System Settings starts empty and does not say what to do.
    var steps: [String] {
        perApp ? ["열린 설정에서 목록 아래 ＋를 누르고 DachsDeck을 고릅니다","모든 앱의 창을 다루려면 ‘시스템 보호 기능 오버라이드’를 누릅니다",
                  "각 항목에서 ‘확인’을 누르고 맨 아래 ‘허용’까지 누릅니다"] : []
    }
    /// Stays on screen next to System Settings. Older versions explain themselves there.
    func reminder(limited: Bool) -> String? {
        guard perApp else { return nil }
        return limited ? "DachsDeck 옆 ⓘ에서 앱을 추가하세요. 모두 허용하려면 －로 지운 뒤 ＋로 다시 추가하세요"
            : "＋를 눌러 DachsDeck을 고르고 ‘시스템 보호 기능 오버라이드’를 누른 뒤 맨 아래 ‘허용’까지 누르세요"
    }
}

/// How far the permission goes. Before macOS 27.3 it always covers every app.
struct ControlReach: Equatable {
    var limited = false
    /// Running apps that were left out, as names by bundle identifier.
    var blocked = [String:String]()

    var notice: String? {
        let names = blocked.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard let first = names.first else { return nil }
        return (names.count == 1 ? "‘\(first)’ 앱은" : "‘\(first)’ 등 앱 \(names.count)개는") + " 허용되지 않아 창이 보이지 않습니다 · 권한 설정 열기"
    }

    // New in the macOS 27.3 SDK. Looking them up at run time keeps older SDKs building.
    static func constant(_ name: String) -> CFString? {
        dlsym(UnsafeMutableRawPointer(bitPattern:-2),name)?.load(as:CFString.self)
    }
    private static let target = constant("kAXTrustedCheckOptionTargetBundleIdentifier")
    private static let everyApp = constant("kAXTrustedCheckTargetAllApplications")
    /// Asks about one app, or about all of them with nil.
    private static func allows(_ bundle: String?) -> Bool {
        guard let target, let everyApp else { return AXIsProcessTrusted() }
        return AXIsProcessTrustedWithOptions([target:bundle.map { $0 as CFString } ?? everyApp] as CFDictionary)
    }
    static func now(_ apps: [AppInfo]) -> ControlReach { now(apps,trusted:AXIsProcessTrusted(),allows:allows) }
    /// Being trusted only means that at least one app was allowed.
    static func now(_ apps: [AppInfo], trusted: Bool, allows: (String?) -> Bool) -> ControlReach {
        guard trusted, !allows(nil) else { return ControlReach() }
        let left = apps.compactMap { app in app.bundleID.flatMap { allows($0) ? nil : ($0,app.name) } }
        return ControlReach(limited:true,blocked:Dictionary(left,uniquingKeysWith:{ first,_ in first }))
    }
}
