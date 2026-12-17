import Foundation
import CryptoKit

// Cache only during a single preview. Movement always takes a fresh snapshot.
final class SweepGit {
    private struct Index {
        let paths: Set<String>
        let digest: Data
    }
    private var snapshots: [String: Index] = [:]

    func verify(_ url: URL, digest: inout SHA256, reuseOnly: Bool = false) throws {
        var parent = url.deletingLastPathComponent()
        while parent.path != "/" {
            try Task.checkCancellation()
            let marker = parent.appendingPathComponent(".git")
            if let info = try sweepStat(marker) {
                guard applicationFileType(info) == S_IFDIR else {
                    throw CleanupError.refused("工作副本或不明 Git 登記，已保留")
                }
                if !reuseOnly, snapshots[marker.path] == nil { snapshots[marker.path] = try index(marker) }
                guard let snapshot = snapshots[marker.path] else { throw CleanupError.refused("Git 索引不明") }
                let relative = url.standardizedFileURL.pathComponents.dropFirst(parent.standardizedFileURL.pathComponents.count).joined(separator: "/").lowercased()
                guard !snapshot.paths.contains(relative) else { throw CleanupError.refused("含 Git 追蹤項目") }
                digest.update(data: snapshot.digest)
            }
            parent.deleteLastPathComponent()
        }
    }

    // Re-read the exact index bytes and the resolved HEAD (including loose
    // branch refs). Identical inputs reuse the previously verified file list.
    func revalidateInputs() throws {
        for (path, snapshot) in snapshots {
            try Task.checkCancellation()
            let marker = URL(fileURLWithPath: path, isDirectory: true)
            try applicationValidateAncestors(marker)
            guard try inputs(marker).digest == snapshot.digest else {
                throw CleanupError.refused("檢查期間 Git 索引或 HEAD 已改變")
            }
        }
    }

    private func inputs(_ marker: URL) throws -> (data: Data, head: String, digest: Data) {
        let invalid = CleanupError.refused("無法安全確認 Git 索引或 HEAD，已保留")
        guard try sweepStat(marker.appendingPathComponent("index.lock")) == nil,
              try sweepStat(marker.appendingPathComponent("commondir")) == nil else { throw invalid }
        let data = try sweepData(marker.appendingPathComponent("index"), limit: 128 << 20)
        guard data.count >= 32, data.starts(with: "DIRC".utf8),
              data.suffix(20).elementsEqual(Insecure.SHA1.hash(data: data.dropLast(20))) else { throw invalid }
        func read(_ url: URL) throws -> String {
            let content = try sweepData(url, limit: 4096)
            guard let text = String(data: content, encoding: .utf8) else { throw invalid }
            return text.trimmingCharacters(in: .newlines)
        }
        var head = try read(marker.appendingPathComponent("HEAD"))
        guard !head.isEmpty else { throw invalid }
        if head.hasPrefix("ref: ") {
            let ref = String(head.dropFirst(5))
            guard ref.hasPrefix("refs/heads/"), !ref.contains(".."), !ref.contains("\\"),
                  !ref.contains("\0") else { throw invalid }
            let pointer = marker.appendingPathComponent(ref)
            if try sweepStat(pointer) != nil {
                head = try read(pointer)
                guard !head.isEmpty else { throw invalid }
            }
            else if try sweepStat(marker.appendingPathComponent("packed-refs")) != nil {
                let packed = try sweepData(marker.appendingPathComponent("packed-refs"), limit: 16 << 20)
                let lines = String(decoding: packed, as: UTF8.self).split(separator: "\n")
                guard let line = lines.first(where: { $0.hasSuffix(" " + ref) }) else { throw invalid }
                head = String(line.prefix(40))
            } else {
                guard try sweepStat(marker.appendingPathComponent("logs/HEAD")) == nil else { throw invalid }
                head = ""
            }
        }
        if !head.isEmpty {
            let objects = marker.appendingPathComponent("objects")
            try applicationValidateAncestors(objects)
            guard head.wholeMatch(of: /[0-9a-f]{40}/) != nil,
                  try sweepStat(objects.appendingPathComponent("info/alternates")) == nil else { throw invalid }
        }
        var digest = SHA256()
        digest.update(data: data)
        digest.update(data: Data(head.utf8))
        return (data, head, Data(digest.finalize()))
    }

    // Never let Git discover the working repository, its .git/config, hooks or fsmonitor.
    // Read the copied index and pinned HEAD tree from a private, config-free bare repository.
    private func index(_ marker: URL) throws -> Index {
        let fm = FileManager.default
        let (data, head, fingerprint) = try inputs(marker)
        let temp = fm.temporaryDirectory.appendingPathComponent("sweep-\(UUID())")
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temp) }
        for folder in ["refs", "objects"] {
            try fm.createDirectory(at: temp.appendingPathComponent(folder), withIntermediateDirectories: false)
        }
        try Data("ref: refs/heads/unused\n".utf8).write(to: temp.appendingPathComponent("HEAD"))
        try data.write(to: temp.appendingPathComponent("index"))
        func git(_ args: [String], objects: URL? = nil) throws -> String {
            var env = ["GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_OPTIONAL_LOCKS": "0",
                       "GIT_NO_REPLACE_OBJECTS": "1", "GIT_ALLOW_PROTOCOL": "", "GIT_TERMINAL_PROMPT": "0",
                       "GIT_NO_LAZY_FETCH": "1"]
            if let objects { env["GIT_OBJECT_DIRECTORY"] = objects.path }
            return try sweepCommand("/usr/bin/git",
                ["--git-dir=.", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null"] + args,
                directory: temp, environment: env)
        }
        var listing = try git(["ls-files", "--cached", "-z"])
        if !head.isEmpty {
            let objects = marker.appendingPathComponent("objects")
            listing += try git(["ls-tree", "-r", "-z", "--name-only", head], objects: objects)
        }
        var paths = Set<String>()
        for file in listing.split(separator: "\0") {
            try Task.checkCancellation()
            var prefix = ""
            for component in file.lowercased().split(separator: "/") {
                prefix += (prefix.isEmpty ? "" : "/") + component
                paths.insert(prefix)
            }
        }
        return Index(paths: paths, digest: fingerprint)
    }
}
