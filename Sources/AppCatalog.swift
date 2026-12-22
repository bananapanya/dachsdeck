import AppKit

struct InstalledApp {
    let id = UUID()
    let name: String
    /// Names people also type, such as the English name of a localized app.
    let aliases: [String]
    let bundle: String
    let url: URL
    var row: WindowItem {
        WindowItem(id:id,pid:0,app:name,title:name,bounds:.zero,icon:NSWorkspace.shared.icon(forFile:url.path),
                   ax:nil,bundleID:bundle,launch:url)
    }
}

/// Installed apps, read from the usual folders. Nothing is stored or indexed on disk.
enum AppCatalog {
    static func scan() -> [InstalledApp] {
        let files = FileManager.default
        // /Applications/Safari.app is a hidden link, so read the folder it points to as well.
        var folders = ["/Applications","/System/Applications","/System/Applications/Utilities","/System/Cryptexes/App/System/Applications",
                       NSHomeDirectory()+"/Applications"].map { URL(fileURLWithPath:$0,isDirectory:true) }
        var found = [InstalledApp](), bundles = Set([Bundle.main.bundleIdentifier ?? ""])
        var depth = [URL:Int]()
        while !folders.isEmpty {
            let folder = folders.removeFirst()
            let entries = (try? files.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isDirectoryKey],options:.skipsHiddenFiles)) ?? []
            for url in entries {
                guard url.pathExtension == "app" else {
                    // Suites such as Adobe or Setapp keep their apps one folder down.
                    if depth[folder] == nil, (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true {
                        depth[url] = 1
                        folders.append(url)
                    }
                    continue
                }
                guard let info = Bundle(url:url)?.infoDictionary, let bundle = info["CFBundleIdentifier"] as? String,
                      bundles.insert(bundle).inserted else { continue }
                let file = url.deletingPathExtension().lastPathComponent
                var name = files.displayName(atPath:url.path)
                if name.hasSuffix(".app") { name.removeLast(4) }
                let others = [file,info["CFBundleName"] as? String,info["CFBundleDisplayName"] as? String].compactMap { $0 }
                found.append(InstalledApp(name:name,aliases:Array(Set(others)).filter { $0 != name },bundle:bundle,url:url))
            }
        }
        return found
    }
}

extension DeckModel {
    func loadCatalog() {
        guard !testing, !demo, !catalogBusy, Date().timeIntervalSince(catalogDate) > 300 else { return }
        catalogBusy = true
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let apps = AppCatalog.scan()
            DispatchQueue.main.async {
                guard let self else { return }
                self.catalogBusy = false
                self.catalogDate = Date()
                self.catalog = apps
                self.findLaunchers()
                if self.selected == nil { self.selected = self.filtered.first?.id }
            }
        }
    }
    func aliases(_ row: WindowItem) -> [String] {
        guard let bundle = row.bundleID else { return [] }
        return catalog.first { $0.bundle == bundle }?.aliases ?? []
    }
    /// Runs once per keystroke. Apps that already have a window are found through that window.
    func findLaunchers() {
        guard !query.trimmingCharacters(in:.whitespaces).isEmpty else { launchers = []; launcherScores = [:]; return }
        let open = Set(rows.compactMap(\.bundleID))
        let hits = catalog.compactMap { app -> (InstalledApp,Int)? in
            guard !open.contains(app.bundle),
                  let score = Search.score(query,fields:[app.name]+app.aliases,loose:false) else { return nil }
            return (app,score)
        }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name.localizedStandardCompare($1.0.name) == .orderedAscending }.prefix(6)
        launcherScores = Dictionary(uniqueKeysWithValues:hits.map { ($0.0.id,$0.1) })
        launchers = hits.map { $0.0.row }
    }

    func openApp(_ row: WindowItem, tile: Tile? = nil) {
        guard let url = row.launch else { return }
        if demo { feedback("예시 모드에서는 앱을 열지 않습니다"); return }
        let screen = targetDisplay
        cancel()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at:url,configuration:config) { [weak self] app,_ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let app else { self.toast("‘\(row.app)’ 앱을 열지 못했습니다"); return }
                guard let tile, let bundle = app.bundleIdentifier else { return }
                if let reason = self.refusal(app) { self.toast(reason); return }
                self.automation.expect(app.processIdentifier,rule:AppRule(id:bundle,name:row.app,tile:tile,
                                                                         displayKey:screen?.key,displayName:screen?.name))
                self.followLaunch(app.processIdentifier,tries:24)
            }
        }
    }
    /// Checks often right after a launch so the window does not visibly sit in its old place.
    private func followLaunch(_ pid: pid_t, tries: Int) {
        guard tries > 0, access, automation.awaiting(pid) else { return }
        if !panelVisible() { refresh(background:true) }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in self?.followLaunch(pid,tries:tries-1) }
    }
}
