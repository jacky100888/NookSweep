import Foundation

extension SweepPlan {
    func validateContext() throws {
        switch kind {
        case .modules:
            try validatePackage()
        case .maven:
            let pom = try sweepData(guards[0])
            guard let xml = String(data: pom, encoding: .utf8),
                  xml.contains("<project>") || xml.contains("<project ") || xml.contains("<project/>") else {
                throw CleanupError.refused("無法確認 Maven 專案")
            }
        case .release:
            guard !url.lastPathComponent.lowercased().contains("debug") else {
                throw CleanupError.refused("非可辨識發佈封裝")
            }
            try verifyArchive()
        case .update:
            try validateUpdate()
        default: break
        }
    }

    private func validateUpdate() throws {
        let unknown = CleanupError.refused("更新包版本或安裝狀態不明，請在 Lark 內確認更新")
        let folder = url.deletingLastPathComponent()
        let entries = try sweepChildren(folder.deletingLastPathComponent())
        guard entries.allSatisfy({ $0.lastPathComponent == "update.noindex" }) else {
            throw CleanupError.refused("有更新任務、下載或 updater，無法排除待更新狀態")
        }
        let plist = try PropertyListSerialization.propertyList(from: sweepData(guards[0]), format: nil)
        guard let fields = plist as? [String: Any],
              let bundle = fields["CFBundleIdentifier"] as? String, bundle.lowercased() == "com.larksuite.larkapp",
              let version = fields["CFBundleShortVersionString"] as? String,
              version.wholeMatch(of: /[0-9]+(\.[0-9]+){2,3}/) != nil else { throw unknown }
        for file in try sweepChildren(folder) {
            guard let match = file.lastPathComponent.wholeMatch(of: /Lark(Suite)?[-_]([0-9]+(\.[0-9]+){2,3})\.zip/),
                  String(match.2).compare(version, options: .numeric) == .orderedAscending else {
                throw CleanupError.refused("可能有待更新項目或無法核實較舊版本，保留全部更新包")
            }
        }
        try verifyArchive()
    }

    private func validatePackage() throws {
        let invalid = CleanupError.refused("需要一致的 package.json 與 npm v2/v3 package-lock.json，含本機相依或不明套件時保留")
        func json(_ file: URL) throws -> [String: Any] {
            guard let object = try JSONSerialization.jsonObject(with: sweepData(file, limit: 32 << 20)) as? [String: Any]
            else { throw invalid }
            return object
        }
        let manifest = try json(guards[0])
        let lock = try json(guards[1])
        guard let version = lock["lockfileVersion"] as? Int, [2, 3].contains(version),
              let packages = lock["packages"] as? [String: [String: Any]],
              let root = packages[""], manifest["workspaces"] == nil else { throw invalid }
        let projectURL = url.deletingLastPathComponent()
        for other in ["npm-shrinkwrap.json", "pnpm-lock.yaml", "yarn.lock", "bun.lock", "bun.lockb"] {
            if try sweepStat(projectURL.appendingPathComponent(other)) != nil { throw invalid }
        }
        var dependencies = Set<String>()
        for field in ["dependencies", "devDependencies", "optionalDependencies", "peerDependencies"] {
            if manifest[field] == nil && root[field] == nil { continue }
            guard let declared = manifest[field] as? [String: String], root[field] as? [String: String] == declared else {
                throw invalid
            }
            for (name, spec) in declared {
                guard !spec.isEmpty, !spec.hasPrefix("file:"), !spec.hasPrefix("link:"), !spec.hasPrefix("."),
                      !spec.hasPrefix("/"), packages["node_modules/" + name] != nil else { throw invalid }
                if spec.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil,
                   packages["node_modules/" + name]?["version"] as? String != spec { throw invalid }
                dependencies.insert(name)
            }
        }
        guard !dependencies.isEmpty else { throw invalid }
        for (key, package) in packages where !key.isEmpty {
            guard key.hasPrefix("node_modules/"), package["link"] == nil,
                  let version = package["version"] as? String,
                  version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+([-+][A-Za-z0-9.+-]+)?/) != nil,
                  !(package["resolved"] as? String ?? "").hasPrefix("file:") else { throw invalid }
        }
        var installed = 0
        for child in try sweepChildren(url) {
            if child.lastPathComponent == ".package-lock.json" {
                guard applicationFileType(try applicationStat(child)) == S_IFREG else { throw invalid }
                continue
            }
            if child.lastPathComponent == ".bin" {
                for entry in try sweepChildren(child) {
                    guard applicationFileType(try applicationStat(entry)) == S_IFLNK else { throw invalid }
                }
                continue
            }
            let modules = child.lastPathComponent.hasPrefix("@") ? try sweepChildren(child) : [child]
            for module in modules {
                let key = module.standardizedFileURL.pathComponents.dropFirst(projectURL.standardizedFileURL.pathComponents.count).joined(separator: "/")
                let metadata = try json(module.appendingPathComponent("package.json"))
                guard let version = packages[key]?["version"] as? String,
                      metadata["name"] as? String == String(key.dropFirst("node_modules/".count)),
                      metadata["version"] as? String == version else {
                    throw invalid
                }
                installed += 1
            }
        }
        guard installed > 0 else { throw invalid }
    }
}
