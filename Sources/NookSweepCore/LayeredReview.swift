import Foundation

private func reviewPlist(_ url: URL) throws -> [String: Any] {
    let object = try PropertyListSerialization.propertyList(from: sweepData(url), format: nil)
    guard let plist = object as? [String: Any] else { throw CleanupError.refused("無法確認描述檔") }
    return plist
}

extension SweepPlan {
    var guidance: String {
        switch kind {
        case .archive: "請先匯出 App、備份簽章版本及唯一 dSYM，再到 Xcode → Organizer → Archives 核對。"
        case .iosCache: "僅重建系統快取。請先關機，裝置資料由 Xcode → Devices and Simulators 管理。"
        case .androidCache: "僅重建快取分割區。先關機、確認快照及備份，再到 Android Studio → Device Manager 管理。"
        default: ""
        }
    }

    func validateReview() throws {
        switch kind {
        case .archive: try validateArchive()
        case .iosCache, .androidCache:
            guard let device = project else { throw CleanupError.refused("無裝置識別資料") }
            for entry in try sweepChildren(device) {
                let name = entry.lastPathComponent.lowercased()
                guard !name.contains("snapshot"), !name.contains("lock"), !name.hasSuffix(".pid"),
                      !name.hasSuffix(".lck"), !name.hasPrefix("quickboot"),
                      !name.hasPrefix("cache.img.") else {
                    throw CleanupError.refused("裝置有快照、鎖定、快取差異檔或待回復狀態")
                }
            }
            if kind == .iosCache {
                let plist = try reviewPlist(guards[0])
                guard let id = plist["UDID"] as? String, let uuid = UUID(uuidString: id),
                      uuid == UUID(uuidString: device.lastPathComponent),
                      let runtime = plist["runtime"] as? String,
                      runtime.hasPrefix("com.apple.CoreSimulator.SimRuntime.iOS-"),
                      let state = plist["state"] as? NSNumber, CFGetTypeID(state) != CFBooleanGetTypeID(),
                      state == 1 else { throw CleanupError.refused("無法確認 iOS 裝置身分或關機狀態") }
            } else {
                try validateAndroid(device)
            }
        default: break
        }
    }

    private func validateAndroid(_ device: URL) throws {
        let invalid = CleanupError.refused("無法辨識 AVD 或獨立的 ext4 cache 映像")
        guard let config = String(data: try sweepData(guards[0]), encoding: .utf8) else { throw invalid }
        var fields = [String: String]()
        for line in config.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            let pair = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { throw invalid }
            let key = pair[0].trimmingCharacters(in: .whitespaces)
            guard fields[key] == nil else { throw invalid }
            fields[key] = pair[1].trimmingCharacters(in: .whitespaces)
        }
        guard fields["AvdId"] == device.deletingPathExtension().lastPathComponent,
              fields["image.sysdir.1"]?.hasPrefix("system-images/android-") == true,
              fields["disk.cachePartition"] != "no", fields["disk.cachePartition.path"] == nil,
              fields["snapshot.present"] != "yes", fields["disk.dataPartition.path"] == nil,
              fields["sdcard.path"] == nil else { throw invalid }
        try applicationValidateAncestors(url)
        let image = try applicationStat(url)
        guard applicationFileType(image) == S_IFREG, image.st_nlink == 1, image.st_size >= 2048 else { throw invalid }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: 1024)
        guard let bytes = try handle.read(upToCount: 136), bytes.count == 136,
              bytes[56] == 0x53, bytes[57] == 0xef,
              bytes[58] == 1, bytes[59] == 0, bytes[96] & 4 == 0, // clean, no pending journal replay
              bytes[120..<136].prefix(while: { $0 != 0 }).elementsEqual("cache".utf8) else { throw invalid }
    }

    private func validateArchive() throws {
        let invalid = CleanupError.refused("非標準 Xcode 封存或無法比對 App 身分")
        let plist = try reviewPlist(guards[0])
        guard plist["ArchiveVersion"] as? Int == 2,
              let created = plist["CreationDate"] as? Date, created < Date().addingTimeInterval(-30 * 86400),
              let properties = plist["ApplicationProperties"] as? [String: Any],
              let path = properties["ApplicationPath"] as? String,
              path.wholeMatch(of: /Applications\/[^\/]+\.app/) != nil, !path.contains("\0"),
              let id = properties["CFBundleIdentifier"] as? String, !id.isEmpty else { throw invalid }
        let products = url.appendingPathComponent("Products")
        let app = products.appendingPathComponent(path)
        guard try sweepChildren(products).map(\.lastPathComponent) == ["Applications"],
              try sweepChildren(products.appendingPathComponent("Applications")).map(\.lastPathComponent) == [app.lastPathComponent]
        else { throw invalid }
        let metadata = try reviewPlist(app.appendingPathComponent("Info.plist"))
        guard metadata["CFBundleIdentifier"] as? String == id, metadata["CFBundlePackageType"] as? String == "APPL",
              let name = metadata["CFBundleExecutable"] as? String, !name.isEmpty, !name.hasPrefix("."),
              !name.contains("/"), !name.contains("\0") else { throw invalid }
        let executable = app.appendingPathComponent(name)
        try applicationValidateAncestors(executable)
        let info = try applicationStat(executable)
        guard applicationFileType(info) == S_IFREG, info.st_size >= 32, try machO(executable) else { throw invalid }
    }

    private func machO(_ file: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 4)
        return header == Data([0xcf, 0xfa, 0xed, 0xfe]) || header == Data([0xca, 0xfe, 0xba, 0xbe])
    }

    func verifyArchiveMember(_ file: URL, info: stat) throws {
        let parts = file.standardizedFileURL.pathComponents.dropFirst(url.standardizedFileURL.pathComponents.count)
        guard let first = parts.first else { return }
        let invalid = CleanupError.refused("封存含額外資料、非標準備份或不明內容")
        let ext = file.pathExtension.lowercased()
        let folder = applicationFileType(info) == S_IFDIR
        if !folder {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            if let prefix = try handle.read(upToCount: 1024), prefix.range(of: Data("PRIVATE KEY".utf8)) != nil {
                throw invalid
            }
        }
        switch first {
        case "Info.plist": guard parts.count == 1, !folder else { throw invalid }
        case "Products":
            if folder { return }
            if ext.isEmpty, try machO(file) { return }
            guard ["plist", "car", "nib", "strings", "stringsdict", "dylib", "metallib", "png", "privacy",
                   "xcprivacy", "storyboardc", "mobileprovision"].contains(ext) ||
                    file.lastPathComponent == "CodeResources"
            else { throw invalid }
        case "dSYMs":
            if let bundle = parts.dropFirst().first, !bundle.hasSuffix(".dSYM") { throw invalid }
            if !folder && file.lastPathComponent != "Info.plist" {
                guard parts.dropLast().suffix(3).elementsEqual(["Contents", "Resources", "DWARF"]), ext.isEmpty
                else { throw invalid }
            }
        case "BCSymbolMaps": guard parts.count == 1 ? folder : ext == "bcsymbolmap" else { throw invalid }
        case "SwiftSupport": guard folder || ext == "dylib" else { throw invalid }
        default: throw invalid
        }
    }
}

// Retained devices are informational only. Count each inode once, excluding
// separately listed cache candidates, and never traverse links or mount points.
func retainedSize(_ root: URL, excluding: Set<String>) -> Int64? {
    do {
        try applicationValidateAncestors(root)
        let device = try applicationStat(root).st_dev
        var total: Int64 = 0
        let cacheKeys = Set(excluding.map { CenterMerge.key(URL(fileURLWithPath: $0)) })
        var seen = Set<ino_t>()
        var pending = [root]
        while let item = pending.popLast() {
            try Task.checkCancellation()
            guard item.lastPathComponent.lowercased() != ".codegraph",
                  cacheKeys.isEmpty || !cacheKeys.contains(CenterMerge.key(item)) else { continue }
            let info = try applicationStat(item)
            guard info.st_dev == device, seen.insert(info.st_ino).inserted else { continue }
            switch applicationFileType(info) {
            case S_IFDIR: pending += try FileManager.default.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)
            case S_IFREG: total += info.st_blocks * 512
            default: continue
            }
        }
        return total
    } catch { return nil }
}
