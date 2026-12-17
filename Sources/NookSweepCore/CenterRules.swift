import Foundation

func containsIndex(_ url: URL) -> Bool {
    url.pathComponents.contains { $0.lowercased() == ".codegraph" }
}

// Each rule supplies a display row and the original operation, never a path-based capability.
enum CenterRule {
    case inventory(CleanupItem)
    case specialized(SweepCandidate)
    case index(URL)

    var source: CenterSource {
        switch self {
        case .inventory(let item): return item.category.isAI ? .ai : .application
        case .specialized(let item):
            switch item.tier {
            case .review: return .release
            case .lark: return .application
            default: return item.kind == .chrome ? .application : .development
            }
        case .index: return .index
        }
    }

    func row(snapshot: SweepActivity?, manual: Bool) -> CenterItem {
        switch self {
        case .inventory(let item):
            var state = item.state
            if state == .eligible {
                if let snapshot {
                    if snapshot.busy(paths: [item.url] + item.relatedURLs) || snapshot.usesAI(item, manual: manual) {
                        state = .running
                    }
                } else { state = .blocked("無法確認程序與開檔狀態") }
            }
            let review = item.isAIHistory || item.category == .aiWorktrees
            let detail = state.reason ?? item.aiMetadata?.note ??
                "至少 \(item.category.minimumDays) 天未修改，請確認不再需要。"
            return CenterItem(id: UUID(), source: source,
                safety: state != .eligible ? .protected : (review ? .review : .safe),
                title: item.name, detail: detail, url: item.url, relatedURLs: item.relatedURLs,
                bytes: item.measurementAvailable ? item.bytes : nil,
                modified: item.measurementAvailable ? item.modified : nil,
                fileCount: item.measurementAvailable ? item.fileCount : nil, state: state,
                category: item.category, tier: nil, aiMetadata: item.aiMetadata)
        case .specialized(let item):
            return CenterItem(id: item.id, source: source,
                safety: !item.isEligible ? .protected : (item.tier == .priority ? .safe : .review),
                title: item.title, detail: item.detail, url: item.url, relatedURLs: [], bytes: item.bytes,
                modified: item.measurement?.modified, fileCount: item.measurement?.fileCount,
                state: item.state, category: nil, tier: item.tier, aiMetadata: nil)
        case .index(let url):
            let reason = "CodeGraph 索引僅提供唯讀引導，不量測、移動或重建。"
            return CenterItem(id: UUID(), source: .index, safety: .protected, title: "CodeGraph 索引",
                detail: reason, url: url, relatedURLs: [], bytes: nil, modified: nil, fileCount: nil,
                state: .blocked(reason), category: nil, tier: nil, aiMetadata: nil)
        }
    }
}

extension CenterItem {
    func protecting(_ reason: String, countSize: Bool = true, running: Bool = false) -> CenterItem {
        CenterItem(id: id, source: source, safety: .protected, title: title,
            detail: state == .eligible ? reason : detail + " " + reason, url: url, relatedURLs: relatedURLs,
            bytes: countSize ? bytes : nil, modified: modified, fileCount: countSize ? fileCount : nil,
            state: running ? .running : (state == .eligible ? .blocked(reason) : state), category: category, tier: tier, aiMetadata: aiMetadata)
    }
}

enum CenterMerge {
    private struct Claim {
        let path: [String]
        let owner: Int
        let primary: Bool
    }

    static func key(_ url: URL) -> [String] {
        var parts = url.standardizedFileURL.pathComponents.map {
            $0.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
                .precomposedStringWithCanonicalMapping
        }
        if parts.count > 2, parts[1] == "private", ["var", "tmp", "etc"].contains(parts[2]) {
            parts.remove(at: 1)
        }
        return parts
    }

    // Component ordering makes every subtree contiguous. Mark both endpoints of each
    // nearest-ancestor edge. Every member of a nontrivial component then has a mark,
    // including bridges through related paths. No pairwise component expansion.
    static func resolve(_ rows: [CenterItem], exclusions: [UUID: Set<String>] = [:]) throws -> [CenterItem] {
        try Task.checkCancellation()
        var claims = [Claim]()
        var conflicts = Set<Int>()
        var unknown = Set<Int>()
        let keys = rows.map { key($0.url) }
        for (i, row) in rows.enumerated() {
            try Task.checkCancellation()
            for (offset, url) in ([row.url] + row.relatedURLs).enumerated() {
                let path = key(url)
                claims.append(Claim(path: path, owner: i, primary: offset == 0))
                if !url.isFileURL || !(url.host ?? "").isEmpty || containsIndex(url) {
                    if row.source != .index { conflicts.insert(i); unknown.insert(i) }
                    continue
                }
                let physical = key(url.resolvingSymlinksInPath())
                if physical != path {
                    unknown.insert(i)
                    conflicts.insert(i)
                    claims.append(Claim(path: physical, owner: i, primary: false))
                }
            }
        }
        claims.sort { $0.path.lexicographicallyPrecedes($1.path) }
        var stack = [Claim]()
        var nested = Set<[String]>()
        var pendingCaches = [(device: Int, cache: Int)]()
        for claim in claims {
            try Task.checkCancellation()
            while let last = stack.last, !claim.path.starts(with: last.path) { stack.removeLast() }
            if let prior = stack.last {
                // Only the outermost device remainder can grant an exception.
                // A related path, another device or an equal path never qualifies.
                let device = rows[prior.owner]
                let cache = rows[claim.owner]
                if stack.count == 1, prior.primary, claim.primary, prior.path != claim.path,
                   device.source == .release, device.tier == .review, device.safety == .protected,
                   cache.source == .release, cache.tier == .review, cache.safety != .safe,
                   device.relatedURLs.isEmpty, cache.relatedURLs.isEmpty, exclusions[cache.id] == nil,
                   exclusions[device.id]?.contains(cache.url.standardizedFileURL.path) == true {
                    pendingCaches.append((prior.owner, claim.owner))
                } else {
                    if prior.path != claim.path { nested.insert(claim.path) }
                    conflicts.insert(prior.owner)
                    conflicts.insert(claim.owner)
                }
                if prior.path == claim.path { stack.removeLast() }
            }
            stack.append(claim)
        }
        // An equal claim may have been popped, or a later claim may overlap
        // a cache. Each pending edge goes from a root to a leaf, so two linear
        // passes suffice to revoke every exception in a disputed device.
        for pair in pendingCaches {
            try Task.checkCancellation()
            if conflicts.contains(pair.cache) { conflicts.insert(pair.device) }
        }
        for pair in pendingCaches {
            try Task.checkCancellation()
            if conflicts.contains(pair.device) {
                conflicts.insert(pair.cache)
                nested.insert(keys[pair.cache])
            }
        }
        // Keep distinct locations visible, coalesce identical primary paths. A
        // composite measurement cannot be apportioned across conflicting claims.
        let groups = Dictionary(grouping: rows.indices, by: { keys[$0] })
        var result = [CenterItem]()
        for group in groups.values {
            try Task.checkCancellation()
            let first = group.min { a, b in
                func rank(_ row: CenterItem) -> Int {
                    if row.source == .index { return 0 }
                    switch row.safety { case .protected: return 1; case .review: return 2; case .safe: return 3 }
                }
                let x = rows[a], y = rows[b]
                let sources = CenterSource.allCases
                return (rank(x), sources.firstIndex(of: x.source)!, x.url.path, x.id.uuidString) <
                       (rank(y), sources.firstIndex(of: y.source)!, y.url.path, y.id.uuidString)
            }!
            let row = rows[first]
            if conflicts.contains(first) {
                let sameMeasurement = !nested.contains(keys[first]) && group.allSatisfy {
                    !unknown.contains($0) && rows[$0].relatedURLs.isEmpty && rows[$0].bytes == row.bytes
                }
                result.append(row.protecting("路徑或關聯範圍重疊，整組保留。", countSize: sameMeasurement))
            } else { result.append(row) }
        }
        return result.sorted { $0.url.path < $1.url.path }
    }
}
