import Foundation

extension CleanupEngine {
    public func trash(_ items: [CleanupItem], runningBundleIDs: Set<String> = [],
                      runningAITools: Set<String> = [], allowAIHistory: Bool = false,
                      allowAIWorktrees: Bool = false, manualWorktreeReview: Bool = false) -> CleanupReport {
        var moved: [TrashedItem] = []
        var failures: [String] = []
        var recoveryReferences: [WorktreeRecoveryReference] = []
        var seen = Set<String>()
        for item in items where seen.insert(item.id).inserted {
            do {
                try Task.checkCancellation()
                let entry = try catalogEntry(for: item.url, manualWorktreeReview: manualWorktreeReview)
                let root = try validatedRoot(for: item.url, knownEntry: entry)
                guard item.isEligible, item.category == root.category,
                      !reservedForLayered(item.url, category: root.category) else {
                    throw CleanupError.refused("項目不符合清理規則，請重新掃描")
                }
                guard !item.isAIHistory || allowAIHistory else {
                    throw CleanupError.refused("對話紀錄需另外確認，未移動任何對話")
                }
                guard item.category != .aiWorktrees || allowAIWorktrees else {
                    throw CleanupError.refused("工作副本與 Git 登記需另外確認")
                }
                guard item.aiMetadata == inventoryMetadata(for: item.url, category: root.category, entry: entry),
                      Set(item.relatedURLs.map { $0.standardizedFileURL.path }) ==
                        Set((entry?.relatedURLs ?? []).map { $0.standardizedFileURL.path }) else {
                    throw CleanupError.refused("資料類型、使用版本或關聯內容已改變，請重新掃描")
                }
                let current = try measureGroup(item.url, relatedURLs: entry?.relatedURLs ?? [], protectGeneric: !root.category.isAI,
                    centerCategory: centerActivity == nil ? nil : root.category)
                guard current.total.fingerprint == item.fingerprint else {
                    throw CleanupError.refused("掃描後內容已改變，請重新掃描")
                }
                let freshEntry = try catalogEntry(for: item.url, manualWorktreeReview: manualWorktreeReview)
                guard item.aiMetadata == inventoryMetadata(for: item.url, category: root.category, entry: freshEntry),
                      Set(item.relatedURLs.map { $0.standardizedFileURL.path }) ==
                        Set((freshEntry?.relatedURLs ?? []).map { $0.standardizedFileURL.path }) else {
                    throw CleanupError.refused("驗證期間資料類型、使用版本或關聯內容已改變，請重新掃描")
                }
                guard try state(for: item.url, category: root.category, bytes: current.total.bytes,
                            modified: current.total.modified,
                            runningBundleIDs: runningBundleIDs, runningAITools: runningAITools,
                            knownEntry: freshEntry, manualWorktreeReview: manualWorktreeReview) == .eligible else {
                    throw CleanupError.refused("項目最近有使用或應用程式執行中，已保留")
                }
                _ = try validatedRoot(for: item.url, knownEntry: freshEntry)
                if let tool = item.aiToolID, activity().contains(tool),
                   !(item.category == .aiWorktrees && manualWorktreeReview) {
                    throw CleanupError.refused("AI 工具執行中，請結束後重新掃描")
                }
                if item.category == .aiWorktrees && manualWorktreeReview {
                    guard let expected = freshEntry?.metadata.worktreeReview else {
                        throw CleanupError.refused("缺少工作副本風險預覽，請重新掃描")
                    }
                    if let centerActivity, try centerActivity().busy(paths: [item.url] + item.relatedURLs) {
                        throw CleanupError.refused("工作副本或 Git 管理目錄使用中")
                    }
                    let git = try GitInspection(repository: item.url)
                    guard try git.review() == expected else { throw CleanupError.refused("HEAD 或工作副本狀態已改變") }
                    let recovery = try git.createRecoveryReference(expectedHead: expected.headOID)
                    recoveryReferences.append(recovery)
                    try Task.checkCancellation()
                    let finalEntry = try catalogEntry(for: item.url, manualWorktreeReview: true)
                    guard finalEntry?.preservationReason == nil, finalEntry?.metadata == freshEntry?.metadata,
                          Set(finalEntry?.relatedURLs.map(\.path) ?? []) == Set(item.relatedURLs.map(\.path)),
                          try measureGroup(item.url, relatedURLs: item.relatedURLs,
                                           centerCategory: .aiWorktrees).total.fingerprint == item.fingerprint else {
                        throw CleanupError.refused("建立復原參照後工作副本已改變，已保留參照並停止搬移")
                    }
                }
                let destinations = try trashGroup(current.paths) { target in
                    if let centerActivity {
                        let snapshot = try centerActivity()
                        let paths = target == item.url ? [item.url] + item.relatedURLs : [target]
                        guard !snapshot.busy(paths: paths),
                              !snapshot.usesAI(item, manual: manualWorktreeReview) else {
                            throw CleanupError.refused("檔案或工具使用中，已保留")
                        }
                        if target == item.url {
                            let latest = try catalogEntry(for: target, manualWorktreeReview: manualWorktreeReview)
                            guard latest?.preservationReason == nil, latest?.metadata == freshEntry?.metadata,
                                  latest?.relatedURLs == freshEntry?.relatedURLs,
                                  try validatedRoot(for: target, knownEntry: latest).category == item.category,
                                  try measureGroup(target, relatedURLs: item.relatedURLs,
                                      protectGeneric: !item.category.isAI, centerCategory: item.category).total == current.total else {
                                throw CleanupError.refused("占用檢查後項目或關聯已改變")
                            }
                        } else {
                            if item.category != .aiWorktrees { try validateInventoryPath(target) }
                            guard try measure(target, protectGeneric: item.category == .aiWorktrees) == current.measurements[target] else {
                                throw CleanupError.refused("關聯檔案在搬移期間已改變")
                            }
                        }
                        try Task.checkCancellation()
                    }
                    return try trashOperation(target)
                }
                if let primary = destinations.first {
                    moved.append(TrashedItem(originalURL: item.url, trashURL: primary.trashURL,
                        bytes: current.total.bytes, relatedMoves: Array(destinations.dropFirst())))
                }
            } catch let error as GroupTrashFailure {
                failures.append("\(item.name)：\(error.localizedDescription)")
                moved += error.remaining.map { TrashedItem(originalURL: $0.originalURL, trashURL: $0.trashURL, bytes: $0.bytes) }
            } catch { failures.append("\(item.name)：\(error.localizedDescription)") }
        }
        return CleanupReport(moved: moved, failures: failures, recoveryReferences: recoveryReferences)
    }
}
