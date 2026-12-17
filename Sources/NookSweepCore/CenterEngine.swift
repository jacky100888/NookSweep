import Foundation

public actor CenterEngine: CenterCleaning {
    private struct Batch {
        let scope: CenterScope
        let inventory: CleanupEngine
        let specialized: LayeredEngine
        let tickets: [UUID: CenterRule]
        let review: Set<UUID>
    }

    private let home: URL
    private let applications: URL
    private let activity: @Sendable () throws -> SweepActivity
    private let aiActivity: @Sendable () -> Set<String>
    private let trash: @Sendable (URL) throws -> URL
    private var generation = UUID()
    private var batch: Batch?
    private var moving = false

    public init() {
        self.init(home: FileManager.default.homeDirectoryForCurrentUser,
                  applications: URL(fileURLWithPath: "/Applications"), activity: SweepActivity.current,
                  aiActivity: { AIProcessActivity.runningToolIDs() }, trashOperation: systemTrash)
    }

    init(home: URL, applications: URL? = nil, activity: @escaping @Sendable () throws -> SweepActivity,
         aiActivity: @escaping @Sendable () -> Set<String> = { [] },
         trashOperation: @escaping @Sendable (URL) throws -> URL) {
        self.home = home.standardizedFileURL
        self.applications = applications ?? home.appendingPathComponent("Applications")
        self.activity = activity
        self.aiActivity = aiActivity
        trash = trashOperation
    }

    private func check(_ token: UUID) throws {
        try Task.checkCancellation()
        guard generation == token else { throw CancellationError() }
    }

    public func scan(scope: CenterScope, runningBundleIDs: Set<String> = [], runningAITools: Set<String> = [],
                     progress: @Sendable (ScanProgress) -> Void = { _ in }) async throws -> CenterPreview {
        guard !moving else { throw CleanupError.refused("正在搬移，請稍後重新掃描") }
        let token = UUID()
        generation = token
        batch = nil
        try check(token)
        // Each generation owns fresh actors. A superseded scan can never replace
        // the child ticket store of a newer preview across an await.
        let inventory = CleanupEngine(centerHome: home, activity: aiActivity,
                                      centerActivity: activity, trashOperation: trash)
        let specialized = LayeredEngine(home: home, applications: applications, activity: activity, trashOperation: trash)
        let general = try await inventory.scan(includeAIHistory: scope.includeAIHistory, inventoryAIHistory: true,
            manualWorktreeReview: scope.manualWorktreeReview, runningBundleIDs: runningBundleIDs,
            runningAITools: runningAITools.union(aiActivity()).union(AIProcessActivity.bundleTools(runningBundleIDs)),
            progress: progress)
        try check(token)
        let precise = try await specialized.preview(scope: scope.sweep) {
            progress(ScanProgress(path: $0.path, fileCount: general.inspectedCount + $0.fileCount))
        }
        let snapshot = await specialized.lastActivity
        let indexes = await specialized.indexes
        let count = await specialized.inspectedCount
        try check(token)
        let rules = general.items.map(CenterRule.inventory) + precise.items.map(CenterRule.specialized)
            + indexes.map(CenterRule.index)
        var rows = [CenterItem]()
        var operations = [UUID: CenterRule]()
        var exclusions = [UUID: Set<String>]()
        for rule in rules {
            try Task.checkCancellation()
            var row = rule.row(snapshot: snapshot, manual: scope.manualWorktreeReview)
            if case .specialized(let item) = rule, !item.excludedCaches.isEmpty {
                exclusions[row.id] = item.excludedCaches
            }
            if row.selectable && rule.running(runningBundleIDs) {
                row = row.protecting("應用程式執行中，請結束後重新掃描", running: true)
            }
            rows.append(row)
            if row.selectable { operations[row.id] = rule }
        }
        let items = try CenterMerge.resolve(rows, exclusions: exclusions)
        let selectable = items.filter(\.selectable)
        let allowed = Set(selectable.map(\.id))
        try check(token)
        batch = Batch(scope: scope, inventory: inventory, specialized: specialized,
                      tickets: operations.filter { allowed.contains($0.key) },
                      review: Set(selectable.filter { $0.safety == .review }.map(\.id)))
        return CenterPreview(items: items, warnings: general.warnings + precise.warnings,
                             inspectedCount: general.inspectedCount + count)
    }

    public func move(ids: Set<UUID>, reviewed: Set<UUID>, runningBundleIDs: Set<String> = [],
                     runningAITools: Set<String> = []) async -> CleanupReport {
        let invalid = CleanupReport(moved: [], failures: ["選取已失效、正在搬移或尚未逐項覆核，請重新掃描"])
        guard !moving, let current = batch else { return invalid }
        batch = nil
        guard !Task.isCancelled, !ids.isEmpty, ids.isSubset(of: current.tickets.keys),
              reviewed == current.review.intersection(ids) else { return invalid }
        moving = true
        defer { moving = false }
        var general = [CleanupItem]()
        var precise = Set<UUID>()
        var failures = [String]()
        for id in ids {
            guard let rule = current.tickets[id] else { return invalid }
            switch rule {
            case .inventory(let item): general.append(item)
            case .specialized(let item):
                if rule.running(runningBundleIDs) { failures.append("\(item.url.path) — 應用程式執行中") }
                else { precise.insert(id) }
            case .index: return invalid
            }
        }
        let inventoryReport = await current.inventory.trash(general.sorted { $0.url.path < $1.url.path },
            runningBundleIDs: runningBundleIDs,
            runningAITools: runningAITools.union(AIProcessActivity.bundleTools(runningBundleIDs)),
            allowAIHistory: current.scope.includeAIHistory, allowAIWorktrees: true,
            manualWorktreeReview: current.scope.manualWorktreeReview)
        var moved = inventoryReport.moved
        failures += inventoryReport.failures
        if !precise.isEmpty {
            let report = await current.specialized.moveFromCenter(ids: precise, reviewed: reviewed.intersection(precise))
            moved += report.moved
            failures += report.failures
        }
        return CleanupReport(moved: moved, failures: failures, recoveryReferences: inventoryReport.recoveryReferences)
    }
}

private extension CenterRule {
    func running(_ bundles: Set<String>) -> Bool {
        guard case .specialized(let item) = self else { return false }
        return bundles.contains {
            let name = $0.lowercased()
            switch item.kind {
            case .larkCache, .log, .update: return name.contains("lark") || name.contains("feishu")
            case .chrome: return name.hasPrefix("com.google.chrome") || name.contains("chromium")
            case .idea: return name.hasPrefix("com.jetbrains.intellij")
            case .derived, .archive, .iosCache: return name == "com.apple.dt.xcode" || name.contains("iphonesimulator")
            case .androidCache: return name.contains("android.studio")
            default: return false
            }
        }
    }
}
