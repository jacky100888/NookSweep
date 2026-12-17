import CryptoKit
import Darwin
import Foundation

private let unsupported = CleanupError.refused("無法確認類型、擁有者、權限或連結狀態，已保留")

private func validateEntry(_ url: URL, _ info: stat) throws {
    let type = applicationFileType(info)
    guard type == S_IFDIR || (type == S_IFREG && info.st_nlink == 1),
          info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) == 0,
          access(url.path, type == S_IFDIR ? R_OK | X_OK : R_OK) == 0 else { throw unsupported }
    var fresh = url
    fresh.removeAllCachedResourceValues()
    let values = try fresh.resourceValues(forKeys: [.isAliasFileKey, .isUbiquitousItemKey])
    guard values.isAliasFile != true, values.isUbiquitousItem != true else { throw unsupported }
}

func sweepData(_ url: URL, limit: Int = 8 << 20) throws -> Data {
    guard !containsIndex(url) else { throw unsupported }
    try applicationValidateAncestors(url)
    let info = try applicationStat(url)
    try validateEntry(url, info)
    guard applicationFileType(info) == S_IFREG, info.st_size > 0, info.st_size <= limit else { throw unsupported }
    let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw unsupported }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    guard let data = try handle.read(upToCount: limit + 1), data.count == info.st_size else { throw unsupported }
    return data
}

func identity(_ path: String, _ info: stat, full: Bool = true) -> Data {
    var record = "\(path)\0\(info.st_dev):\(info.st_ino):\(info.st_mode):\(info.st_uid):\(info.st_gid):\(info.st_flags)"
    if full {
        record += ":\(info.st_nlink):\(info.st_gen):\(info.st_blocks)"
        record += ":\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec)"
        record += ":\(info.st_ctimespec.tv_sec):\(info.st_ctimespec.tv_nsec)"
    }
    return Data((record + "\0").utf8)
}

private let protectedNames: Set<String> = [".git", ".hg", ".svn", ".worktrees", "_wt", ".codegraph", ".ssh", ".gnupg",
        ".env", ".aws", ".npmrc", "pg_version", "pgdata", "pg_wal", "pg_data", "pg_ctl", "initdb", "database", "databases", "keychains", "pg_hba.conf", "data_directory", "personal", "private", "postmaster.pid",
        "downloads", "documents", "簽章", "下載", "個人資料", "photos", "chat", "chats", "cookies", "login data", "local storage",
        "indexeddb", "accounts", "session storage", "wallet", "id_rsa", "id_ed25519", "lock", "backup"]
private let protectedExtensions: Set<String> = ["db", "db3", "sqlite", "sqlite3", "sql", "dump", "realm", "mdb", "bak", "backup",
        "pem", "key", "p12", "pfx", "jks", "keystore", "mobileprovision", "cer", "keychain", "keychain-db",
        "kdbx", "xcarchive", "lock", "lck", "doc", "docx", "pages", "xls", "xlsx", "numbers", "pdf", "heic",
        "photoslibrary", "avd", "dmgpart", "part", "download", "crdownload"]

func sweepProtected(_ url: URL) -> Bool {
    let name = url.lastPathComponent.lowercased()
    let ext = url.pathExtension.lowercased()
    return protectedNames.contains(name) || protectedExtensions.contains(ext) || name.hasPrefix(".env.") ||
        ["postgres", "embedded-pg", "backup", "備份", "private_key", "secrets", "credential", "password",
         "keystore", "sqlite", ".db-", "benchmark", "baseline", "基準", "jmh"].contains(where: name.contains)
}

extension SweepPlan {
    var explanation: String {
        switch kind {
        case .archive, .iosCache, .androidCache: guidance
        case .modules: "已比對 npm 清單與鎖檔。請確認可重新下載，且套件內沒有手動修改。"
        case .release: "請另存可用的簽章版本、符號檔及發佈備份，再逐項覆核。"
        case .update: "更新包版本低於本機版本，未發現其他更新任務。"
        case .log: "已超過 30 天的日誌"
        default: "至少 7 天未修改，移入垃圾桶後可能需要重建或重新下載。"
        }
    }

    func state(_ value: Measurement) -> ItemState {
        guard value.bytes > 0 else { return .blocked("沒有可回收的內容") }
        let days = [.log, .archive].contains(kind) ? 30 : 7
        return value.modified > Date().addingTimeInterval(-Double(days) * 86400) ? .recent : .eligible
    }

    func inspect(git: SweepGit, indexFound: (URL) -> Void = { _ in }, progress: (Int) -> Void) throws -> Measurement {
        try measureTree(git: git, finalPass: false, indexFound: indexFound, progress: progress)
    }

    // After the last process query, enumerate again instead of trusting the root
    // mtime. Compare the same ordered identities, including nested directories.
    // Avoid per-file resource lookups, archive parsing and package graph work.
    func recheckAfterActivity(_ expected: Measurement, git: SweepGit) throws {
        let latest = try measureTree(git: git, finalPass: true) { _ in }
        guard latest == expected else {
            throw CleanupError.refused("占用檢查期間目錄內容、檔案身分或權限已變更，請重新掃描")
        }
    }

    private func measureTree(git: SweepGit, finalPass: Bool, indexFound: (URL) -> Void = { _ in }, progress: (Int) -> Void) throws -> Measurement {
        try applicationValidateAncestors(url)
        let parent = url.deletingLastPathComponent()
        let volume = try applicationStat(parent).st_dev
        guard access(parent.path, W_OK | X_OK) == 0 else { throw unsupported }
        let top = try applicationStat(url)
        let regular = [.release, .log, .update, .androidCache].contains(kind) ||
            (kind == .maven && (splitMaven ? url.pathExtension == "class" :
                ["jar", "war", "ear"].contains(url.pathExtension)))
        guard applicationFileType(top) == (regular ? S_IFREG : S_IFDIR) else { throw unsupported }
        if kind == .maven && !splitMaven && !regular &&
            !["classes", "test-classes", "maven-archiver", "maven-status", "surefire-reports",
              "failsafe-reports", "generated-sources", "generated-test-sources"].contains(url.lastPathComponent) {
            throw CleanupError.refused("非標準 Maven 產物，保留腳本與自訂輸出")
        }
        if splitMaven {
            let name = url.lastPathComponent
            guard !name.hasPrefix("."), !sweepExcluded(name), !sweepProtected(url),
                  regular || name.wholeMatch(of: /[A-Za-z_$][A-Za-z0-9_$]*/) != nil else {
                throw CleanupError.refused("非標準 Maven 套件，保留資源與自訂內容")
            }
        }
        var digest = SHA256()
        var ancestor = parent
        while ancestor.path != "/" {
            digest.update(data: identity(ancestor.path, try applicationStat(ancestor), full: false))
            ancestor.deleteLastPathComponent()
        }
        try git.verify(url, digest: &digest, reuseOnly: finalPass)
        try validateEntry(url, top)
        var markers = [Data]()
        for marker in guards {
            digest.update(data: try sweepData(marker, limit: 32 << 20))
            let stamp = identity(marker.path, try applicationStat(marker))
            markers.append(stamp)
            digest.update(data: stamp)
        }
        if !finalPass {
            try validateContext()
            try validateReview()
        }
        var pending = [url]
        var bytes: Int64 = 0
        var count = 0
        var newest = Date.distantPast
        while let current = pending.popLast() {
            try Task.checkCancellation()
            if current.lastPathComponent.lowercased() == ".codegraph" {
                if applicationFileType(try applicationStat(current)) == S_IFDIR { indexFound(current) }
                throw CleanupError.refused("CodeGraph 索引受保護")
            }
            let info = try applicationStat(current)
            guard info.st_dev == volume, info.st_uid == getuid(), info.st_mode & 0o400 != 0 else { throw unsupported }
            if kind == .modules, applicationFileType(info) == S_IFLNK {
                // Read link text only. The target must be a regular file also inspected in this tree.
                let bin = current.deletingLastPathComponent()
                let raw = try FileManager.default.destinationOfSymbolicLink(atPath: current.path)
                let parts = raw.components(separatedBy: "/")
                guard bin.lastPathComponent == ".bin", bin.deletingLastPathComponent().standardizedFileURL.path == url.standardizedFileURL.path,
                      parts.count >= 3, parts.first == "..", parts.dropFirst().allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }),
                      info.st_nlink == 1 else { throw unsupported }
                let target = parts.dropFirst().reduce(url) { $0.appendingPathComponent($1, isDirectory: false) }
                try applicationValidateAncestors(target)
                guard applicationFileType(try applicationStat(target)) == S_IFREG else { throw unsupported }
                digest.update(data: identity(current.path, info))
                digest.update(data: Data((raw + "\0").utf8))
                continue
            }
            if finalPass {
                let type = applicationFileType(info)
                guard type == S_IFDIR || (type == S_IFREG && info.st_nlink == 1) else { throw unsupported }
            } else {
                try validateEntry(current, info)
                if kind == .maven, splitMaven || !regular, applicationFileType(info) == S_IFREG {
                    try validateMavenFile(current, info)
                }
                if kind == .modules, applicationFileType(info) == S_IFREG, !packageFileRecognized(current) {
                    throw CleanupError.refused("相依套件內有不明檔案，請先確認備份與重裝方式")
                }
                if kind == .iosCache, applicationFileType(info) == S_IFREG {
                    guard info.st_mode & 0o111 == 0,
                          ["metallib", "metallibcache", "cache", "bin", "map", "icons"].contains(current.pathExtension)
                    else { throw CleanupError.refused("模擬器快取中含不明檔案") }
                }
                if kind == .archive { try verifyArchiveMember(current, info: info) }
                let standardArchive = kind == .archive && (
                    (current.path == url.path && !sweepProtected(current.deletingPathExtension())) ||
                    current.lastPathComponent == "embedded.mobileprovision")
                if (sweepProtected(current) && !standardArchive) || (kind == .modules && current.lastPathComponent.lowercased() == "data") {
                    throw CleanupError.refused("含受保護資料或自訂檔案（\(current.lastPathComponent)）")
                }
            }
            digest.update(data: identity(current.path, info))
            newest = max(newest, Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)))
            if applicationFileType(info) == S_IFDIR {
                let children = try FileManager.default.contentsOfDirectory(at: current, includingPropertiesForKeys: nil)
                pending.append(contentsOf: children.sorted { $0.path > $1.path })
            } else {
                bytes += info.st_blocks > 0 ? info.st_blocks * 512 : info.st_size
                count += 1
                if count.isMultiple(of: 128) { progress(count) }
            }
        }
        if finalPass {
            try git.revalidateInputs()
            if kind == .update { try validateContext() }
            if kind == .modules { try rejectOtherLockfiles() }
            try validateReview()
        }
        for (marker, initial) in zip(guards, markers) {
            try applicationValidateAncestors(marker)
            guard initial == identity(marker.path, try applicationStat(marker)) else { throw unsupported }
        }
        guard identity(url.path, top) == identity(url.path, try applicationStat(url)) else { throw unsupported }
        return Measurement(bytes: bytes, fileCount: count, modified: newest,
                           fingerprint: Data(digest.finalize()).base64EncodedString())
    }
}

extension SweepPlan {
    // Last check immediately before trashing. No further recursive work or process launches.
    func pathStamp() throws -> Data {
        try applicationValidateAncestors(url)
        var digest = SHA256()
        var item = url
        while item.path != "/" {
            try Task.checkCancellation()
            digest.update(data: identity(item.path, try applicationStat(item),
                                         full: item.path == url.path || item.path == project?.path))
            if item.path != url.path {
                let marker = item.appendingPathComponent(".git")
                if let info = try sweepStat(marker) {
                    guard applicationFileType(info) == S_IFDIR else { throw unsupported }
                    digest.update(data: identity(marker.path, info))
                    for name in ["index", "HEAD", "index.lock", "packed-refs"] {
                        let file = marker.appendingPathComponent(name)
                        if let info = try sweepStat(file) { digest.update(data: identity(file.path, info)) }
                    }
                }
            }
            item.deleteLastPathComponent()
        }
        for file in guards {
            try applicationValidateAncestors(file)
            digest.update(data: identity(file.path, try applicationStat(file)))
        }
        guard access(url.deletingLastPathComponent().path, W_OK | X_OK) == 0 else { throw unsupported }
        return Data(digest.finalize())
    }
}
