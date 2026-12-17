import CryptoKit
import Foundation

struct Measurement: Equatable {
    let bytes: Int64
    let fileCount: Int
    let modified: Date
    let fingerprint: String
}

func measure(_ url: URL, protectGeneric: Bool = false, worktree: Bool = false,
             progress: (Int) -> Void = { _ in }) throws -> Measurement {
    let manager = FileManager.default
    guard !containsIndex(url) else { throw CleanupError.refused("CodeGraph 索引受保護") }
    try applicationValidateAncestors(url)
    let parent = url.deletingLastPathComponent()
    let volume = try applicationStat(parent).st_dev
    // GitInspection validates the linked worktree pointer and its backlink.
    // Only the primary root may contain this exact regular file.
    let pointer = worktree ? url.appendingPathComponent(".git").standardizedFileURL.path : nil
    var pending = [url]
    var bytes: Int64 = 0
    var fileCount = 0
    var inspected = 0
    var modified = Date.distantPast
    var digest = SHA256()
    var ancestor = parent
    while ancestor.path != "/" {
        digest.update(data: identity(ancestor.path, try applicationStat(ancestor), full: false))
        ancestor.deleteLastPathComponent()
    }
    let keys: Set<URLResourceKey> = [
        .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .contentModificationDateKey,
        .fileSizeKey, .fileAllocatedSizeKey, .isUbiquitousItemKey, .isAliasFileKey
    ]
    while var current = pending.popLast() {
        try Task.checkCancellation()
        let name = current.lastPathComponent.lowercased()
        let rootPointer = current.lastPathComponent == ".git" && pointer == current.standardizedFileURL.path
        if name == "lock" || name.hasSuffix(".lock") || name.hasSuffix(".lck") ||
            ((protectGeneric || worktree) && !rootPointer && sweepProtected(current)) {
            throw CleanupError.refused("包含受保護資料，無法整包清理")
        }
        // URL 可能保留上次掃描的中繼資料，重新驗證前必須清除快取。
        current.removeAllCachedResourceValues()
        let values = try current.resourceValues(forKeys: keys)
        guard values.isSymbolicLink != true, values.isAliasFile != true,
              values.isUbiquitousItem != true else {
            throw CleanupError.refused("包含連結或雲端項目，已略過")
        }
        guard let date = values.contentModificationDate else {
            throw CleanupError.refused("無法確認修改時間，已略過")
        }
        modified = max(modified, date)
        let info = try applicationStat(current)
        guard !rootPointer || applicationFileType(info) == S_IFREG,
              info.st_dev == volume, info.st_uid == getuid(), info.st_mode & 0o400 != 0,
              info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND) == 0,
              applicationFileType(info) == S_IFDIR || (applicationFileType(info) == S_IFREG && info.st_nlink == 1)
        else { throw CleanupError.refused("擁有者、權限或連結狀態不明") }
        digest.update(data: identity(current.path, info))
        if values.isDirectory == true {
            guard name != ".codegraph", applicationFileType(info) == S_IFDIR else {
                throw CleanupError.refused("索引或目錄已變更，保留原狀")
            }
            let children = try manager.contentsOfDirectory(at: current,
                includingPropertiesForKeys: Array(keys)).sorted { $0.path < $1.path }
            pending.append(contentsOf: children.reversed())
        } else if values.isRegularFile == true {
            bytes += Int64(values.fileAllocatedSize ?? values.fileSize ?? 0)
            fileCount += 1
        } else {
            throw CleanupError.refused("包含非一般檔案，已略過")
        }
        inspected += 1
        if inspected.isMultiple(of: 128) { progress(fileCount) }
    }
    return Measurement(bytes: bytes, fileCount: fileCount, modified: modified,
                       fingerprint: digest.finalize().map { String(format: "%02x", $0) }.joined())
}
