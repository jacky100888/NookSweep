import Foundation

func sweepStat(_ url: URL) throws -> stat? {
    do { return try applicationStat(url) }
    catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) { return nil }
}

func sweepChildren(_ url: URL) throws -> [URL] {
    guard !containsIndex(url) else { throw CleanupError.refused("CodeGraph 索引受保護") }
    try applicationValidateAncestors(url)
    return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        .sorted { $0.path < $1.path }
}

func sweepExcluded(_ component: String) -> Bool {
    let name = component.lowercased()
    return ["_wt", ".worktrees", "worktrees", "tmp", "temp", ".tmp", ".temp", ".trash", ".git",
            ".codegraph", "node_modules", "target", ".ssh", ".gnupg", ".aws", "downloads",
            "library", ".android", ".gradle", ".npm", ".cache", "deriveddata"].contains(name)
        || name.contains("backup") || name.contains("備份") || name.hasPrefix("tmp-")
        || name.hasPrefix("_wt-") || name.hasSuffix(".app") || name.hasSuffix(".xcarchive")
}

final class SweepCatalog {
    let home: URL
    let applications: URL
    var plans: [SweepPlan] = []
    var warnings: [String] = []
    var preserved: [SweepCandidate] = []
    var indexes = Set<URL>()
    private var deviceCaches: [String: Set<String>] = [:]
    private var visited = Set<String>()
    private var releaseRoots = Set<String>()
    private var sharedEntries = [String: [URL]]()

    init(home: URL, applications: URL) {
        self.home = home
        self.applications = applications
    }

    private func children(_ url: URL) -> [URL] {
        do { return try sweepChildren(url) }
        catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) { return [] }
        catch { warnings.append("\(url.path) — \(error.localizedDescription)"); return [] }
    }

    private func keep(_ url: URL, _ title: String, _ tier: SweepTier, _ reason: String, kind: SweepKind? = nil) {
        let exclusions = deviceCaches[url.standardizedFileURL.path] ?? []
        var row = SweepCandidate(url: url, title: title, tier: tier, bytes: tier == .review ?
            retainedSize(url, excluding: exclusions) : nil, state: .blocked(reason), detail: reason)
        row.kind = kind
        row.excludedCaches = exclusions
        preserved.append(row)
    }

    private func offer(_ url: URL, _ kind: SweepKind, _ title: String, project: URL? = nil, guards: [URL] = []) {
        if let project, kind == .iosCache || kind == .androidCache {
            deviceCaches[project.standardizedFileURL.path, default: []].insert(url.standardizedFileURL.path)
        }
        do {
            try applicationValidateAncestors(url)
            plans.append(SweepPlan(url: url, kind: kind, title: title, project: project, guards: guards))
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return
        } catch {
            let guidance = SweepPlan(url: url, kind: kind, title: title).guidance
            keep(url, title, kind.tier, [error.localizedDescription, guidance].filter { !$0.isEmpty }.joined(separator: " "), kind: kind)
        }
    }

    func collect(_ scope: SweepScope, progress: (ScanProgress) -> Void) throws {
        progress(ScanProgress(path: home.path, fileCount: 0))
        try Task.checkCancellation()
        releaseRoots = Set(scope.releaseProjects.map { $0.standardizedFileURL.path })
        for source in CenterSource.allCases {
            try Task.checkCancellation()
            switch source {
            case .application:
                try applicationsAndBrowsers(home.appendingPathComponent("Library/Caches"))
            case .development:
                developmentCaches(home.appendingPathComponent("Library/Caches"))
                for root in scope.workspaces { try workspace(root, releases: false, progress: progress) }
            case .release:
                for root in scope.releaseProjects { try workspace(root, releases: true, progress: progress) }
                releaseAssets(scope)
            case .index, .ai:
                // Index discovery shares the workspace walk. AI uses the inventory catalog.
                continue
            }
        }
    }

    private func applicationsAndBrowsers(_ caches: URL) throws {
        try lark(caches)
        for profile in children(caches.appendingPathComponent("Google/Chrome"))
            where profile.lastPathComponent.wholeMatch(of: /Default|Profile [0-9]+/) != nil {
            for name in ["Cache", "Code Cache"] {
                offer(profile.appendingPathComponent(name), .chrome, "Chrome \(profile.lastPathComponent) \(name)")
            }
        }
    }

    private func developmentCaches(_ caches: URL) {
        for ide in children(caches.appendingPathComponent("JetBrains"))
            where ide.lastPathComponent.wholeMatch(of: /IntelliJIdea[0-9]+(\.[0-9]+)*/) != nil {
            offer(ide.appendingPathComponent("index"), .idea, "IntelliJ 索引")
        }
        for dir in children(home.appendingPathComponent("Library/Developer/Xcode/DerivedData")) {
            if dir.lastPathComponent.wholeMatch(of: /.+-[a-z]{28}/) != nil {
                for name in ["Build", "Index.noindex", "ModuleCache.noindex", "CompilationCache.noindex"] {
                    offer(dir.appendingPathComponent(name), .derived, "Xcode \(name)")
                }
            } else if ["ModuleCache.noindex", "CompilationCache.noindex", "SDKStatCaches.noindex"].contains(dir.lastPathComponent) {
                offer(dir, .derived, "Xcode 共用快取")
            }
        }
        for dir in children(home.appendingPathComponent(".gradle/caches")) {
            if dir.lastPathComponent.wholeMatch(of: /transforms-[0-9]+/) != nil {
                offer(dir, .gradle, "Gradle transforms")
            } else if dir.lastPathComponent.wholeMatch(of: /[0-9]+(\.[0-9]+)+/) != nil {
                offer(dir.appendingPathComponent("transforms"), .gradle, "Gradle transforms")
            }
        }
        for name in ["content-v2", "index-v5"] {
            offer(home.appendingPathComponent(".npm/_cacache/" + name), .npm, "npm \(name)")
        }
        for base in [".cache/pip", "Library/Caches/pip"] {
            for name in ["http", "http-v2", "wheels"] {
                offer(home.appendingPathComponent(base + "/" + name), .pip, "pip \(name)")
            }
        }
        for base in [".cache/uv", "Library/Caches/uv"] {
            for bucket in children(home.appendingPathComponent(base))
                where bucket.lastPathComponent.wholeMatch(of: /(archive|wheels|sdists|simple|interpreter|flat-index)-v[0-9]+/) != nil {
                offer(bucket, .uv, "uv \(bucket.lastPathComponent)")
            }
        }
    }

    private func releaseAssets(_ scope: SweepScope) {
        if scope.archives {
            for date in children(home.appendingPathComponent("Library/Developer/Xcode/Archives"))
                where date.lastPathComponent.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil {
                for archive in children(date) where archive.pathExtension == "xcarchive" {
                    offer(archive, .archive, "Xcode Archive", guards: [archive.appendingPathComponent("Info.plist")])
                }
            }
        }
        if scope.iosDevices {
            for device in children(home.appendingPathComponent("Library/Developer/CoreSimulator/Devices"))
                where UUID(uuidString: device.lastPathComponent) != nil {
                for cache in ["com.apple.iconservices", "com.apple.Metal", "com.apple.dyld"] {
                    offer(device.appendingPathComponent("data/Library/Caches/" + cache), .iosCache,
                          "iOS 系統快取 " + cache, project: device, guards: [device.appendingPathComponent("device.plist")])
                }
                keep(device, "iOS 模擬器（不含另列快取）", .review,
                     "裝置可能含 App 資料。請先關機、備份，再到 Xcode → Devices and Simulators → Simulators 管理。")
            }
        }
        if scope.androidDevices {
            for device in children(home.appendingPathComponent(".android/avd")) where device.pathExtension == "avd" {
                offer(device.appendingPathComponent("cache.img"), .androidCache, "Android 快取分割區",
                      project: device, guards: [device.appendingPathComponent("config.ini")])
                keep(device, "Android 模擬器（不含另列快取）", .review,
                     "裝置可能含快照、配對設定與資料。先停止並備份，再到 Android Studio → Device Manager 管理。")
            }
        }
    }

    private func lark(_ caches: URL) throws {
        let support = home.appendingPathComponent("Library/Application Support/LarkInternational")
        let update = support.appendingPathComponent("update")
        for file in children(update) {
            if file.lastPathComponent == "update.noindex" {
                for pkg in children(file) {
                    offer(pkg, .update, "Lark 更新包", guards: [
                        applications.appendingPathComponent("LarkSuite.app/Contents/Info.plist")
                    ])
                }
            } else {
                keep(file, "Lark 更新狀態", .lark, "更新程序或任務資料受保護，有待更新或狀態不明時保留所有更新包。")
            }
        }
        var pending = [support.appendingPathComponent("sdk_storage/log")]
        while let current = pending.popLast() {
            try Task.checkCancellation()
            for file in children(current) {
                if ["log", "alaudalog"].contains(file.pathExtension) {
                    offer(file, .log, "Lark 舊日誌")
                } else if !sweepExcluded(file.lastPathComponent), !sweepProtected(file), !file.lastPathComponent.hasPrefix("."),
                          let info = try? applicationStat(file), applicationFileType(info) == S_IFDIR {
                    pending.append(file)
                }
            }
        }
        for engine in ["aha", "iron"] {
            for user in children(caches.appendingPathComponent("LarkInternational/\(engine)/users"))
                where !user.lastPathComponent.hasPrefix(".") && !sweepExcluded(user.lastPathComponent) && !sweepProtected(user) {
                for profile in ["main", "explorer", "global"] {
                    for name in ["Cache", "Code Cache"] {
                        offer(user.appendingPathComponent("profile_\(profile)/\(name)"), .larkCache, "Lark \(engine) \(name)")
                    }
                }
            }
        }
        offer(caches.appendingPathComponent("com.larksuite.larkApp.helper/fsCachedData"), .larkCache, "Lark 系統快取")
    }

    private func workspace(_ root: URL, releases: Bool, progress: (ScanProgress) -> Void) throws {
        // An explicitly selected nested folder must pass the same exclusions as a discovered one.
        guard root.isFileURL, (root.host ?? "").isEmpty, root.pathComponents.starts(with: home.pathComponents),
              root.pathComponents.count > home.pathComponents.count,
              !root.pathComponents.dropFirst(home.pathComponents.count).contains(where: {
                  $0 == ".." || $0 == "." || sweepExcluded($0)
              }) else {
            warnings.append("\(root.path) — 請選家目錄內的專案，工作副本、備份與暫存位置受保護")
            return
        }
        var pending = [root]
        while let dir = pending.popLast() {
            try Task.checkCancellation()
            guard visited.insert("\(releases):\(dir.standardizedFileURL.path)").inserted else { continue }
            progress(ScanProgress(path: dir.path, fileCount: 0))
            do {
                try applicationValidateAncestors(dir)
                var parent = dir
                while parent.standardizedFileURL.path != home.standardizedFileURL.path {
                    guard parent.path != "/" else { throw CleanupError.refused("超出工作範圍") }
                    if let info = try sweepStat(parent.appendingPathComponent(".git")), applicationFileType(info) != S_IFDIR {
                        throw CleanupError.refused("Git worktree 或不明 Git 位置")
                    }
                    parent.deleteLastPathComponent()
                }
                let key = dir.standardizedFileURL.path
                let entries = try sharedEntries.removeValue(forKey: key) ?? sweepChildren(dir)
                if !releases && releaseRoots.contains(key) { sharedEntries[key] = entries }
                for child in entries where child.lastPathComponent.lowercased() == ".codegraph" {
                    if let info = try? applicationStat(child), applicationFileType(info) == S_IFDIR {
                        indexes.insert(child.standardizedFileURL)
                    }
                }
                let names = Set(entries.map(\.lastPathComponent))
                if releases {
                    let markers = entries.filter {
                        ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts", "pubspec.yaml", "Package.swift", "project.pbxproj"]
                            .contains($0.lastPathComponent)
                    } + entries.filter { $0.pathExtension == "xcodeproj" }.map { $0.appendingPathComponent("project.pbxproj") }
                    if !markers.isEmpty {
                        releaseFiles(dir, markers: markers)
                        let module = dir.appendingPathComponent("app")
                        let gradle = children(module).filter { ["build.gradle", "build.gradle.kts"].contains($0.lastPathComponent) }
                        if !gradle.isEmpty, try sweepStat(module.appendingPathComponent(".git")) == nil {
                            releaseFiles(module, markers: markers + gradle)
                        }
                    } else {
                        warnings.append("\(dir.path) — 找不到支援的發佈專案標記，請直接選取專案")
                    }
                    continue
                } else {
                    if names.contains("pom.xml") {
                        for output in children(dir.appendingPathComponent("target")) {
                            if output.lastPathComponent.lowercased() == ".codegraph",
                               let info = try? applicationStat(output), applicationFileType(info) == S_IFDIR {
                                indexes.insert(output.standardizedFileURL)
                            }
                            guard !sweepExcluded(output.lastPathComponent) else { continue }
                            offer(output, .maven, "Maven \(output.lastPathComponent)", project: dir,
                                  guards: [dir.appendingPathComponent("pom.xml")])
                        }
                    }
                    if names.contains("node_modules") {
                        offer(dir.appendingPathComponent("node_modules"), .modules, "Node 相依套件", project: dir,
                              guards: ["package.json", "package-lock.json"].map { dir.appendingPathComponent($0) })
                    }
                }
                for child in entries {
                    let name = child.lastPathComponent
                    guard !name.hasPrefix("."), !sweepExcluded(name),
                          !["build", "out", "dist", "vendor", "Pods", "venv", "coverage"].contains(name),
                          let info = try? applicationStat(child), applicationFileType(info) == S_IFDIR else { continue }
                    pending.append(child)
                }
            } catch is CancellationError { throw CancellationError() }
            catch { warnings.append("\(dir.path) — \(error.localizedDescription)") }
        }
    }

    private func releaseFiles(_ dir: URL, markers: [URL]) {
        let layouts = ["build/outputs/apk/release": "apk", "build/outputs/bundle/release": "aab",
                       "build/app/outputs/flutter-apk": "apk", "build/app/outputs/bundle/release": "aab",
                       "build/ios/ipa": "ipa", "build/Release": "ipa", "build/ipa": "ipa", "build/export": "ipa"]
        for (layout, ext) in layouts {
            for file in children(dir.appendingPathComponent(layout)) where file.pathExtension == ext {
                if layout.hasSuffix("flutter-apk"), !file.lastPathComponent.hasSuffix("-release.apk") { continue }
                offer(file, .release, "發佈輸出 \(ext.uppercased())", project: dir, guards: markers)
            }
        }
    }
}
