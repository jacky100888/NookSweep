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
            if !splitMaven, ["jar", "war", "ear"].contains(url.pathExtension) { try verifyArchive() }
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
}

extension SweepPlan {
    func validateMavenFile(_ file: URL, _ info: stat) throws {
        let unknown = CleanupError.refused("含原始碼、腳本或無法辨認的 Maven 產物，已保留")
        guard info.st_mode & 0o111 == 0 else { throw unknown }
        let name = file.lastPathComponent
        switch splitMaven ? "classes" : url.lastPathComponent {
        case "classes", "test-classes":
            guard file.pathExtension == "class", info.st_size >= 10 else { throw unknown }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            guard let header = try handle.read(upToCount: 10), header.count == 10,
                  !header.starts(with: [35, 33]) else { throw unknown }
            if splitMaven {
                guard header.starts(with: [0xca, 0xfe, 0xba, 0xbe]), header[6] == 0, header[7] >= 45,
                      header[8] != 0 || header[9] != 0 else { throw unknown }
            }
        case "maven-status":
            guard ["inputFiles.lst", "createdFiles.lst"].contains(name) else { throw unknown }
        case "maven-archiver":
            guard name == "pom.properties" else { throw unknown }
        case "surefire-reports", "failsafe-reports":
            guard name.hasPrefix("TEST-"), name.hasSuffix(".xml") else { throw unknown }
        default: throw unknown
        }
    }
}

extension SweepPlan {
    // Keep the single candidate when the standard classes tree passes intact.
    // Only split rejected trees, replacing (never retaining) the parent row.
    func mavenChildren() throws -> [SweepPlan]? {
        guard kind == .maven, splitMaven || ["classes", "test-classes"].contains(url.lastPathComponent),
              !url.lastPathComponent.hasPrefix("."), !sweepExcluded(url.lastPathComponent), !sweepProtected(url),
              let info = try? applicationStat(url), applicationFileType(info) == S_IFDIR,
              info.st_uid == getuid(), let children = try? sweepChildren(url), !children.isEmpty,
              !children.contains(where: { [".git", ".svn", ".hg"].contains($0.lastPathComponent.lowercased()) })
        else { return nil }
        if splitMaven, url.lastPathComponent.wholeMatch(of: /[A-Za-z_$][A-Za-z0-9_$]*/) == nil { return nil }
        return try children.map { child in
            try Task.checkCancellation()
            return SweepPlan(url: child, kind: .maven, title: "Maven \(child.lastPathComponent)",
                             project: project, guards: guards, splitMaven: true)
        }
    }
}
