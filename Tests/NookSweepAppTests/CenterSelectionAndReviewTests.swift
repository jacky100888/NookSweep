import Foundation
import Testing
@testable import NookSweep
@testable import NookSweepCore

@Test @MainActor func manualSelectionRejectsProtectedIndexIneligibleZeroAndUnknownItems() async throws {
    let engine = FakeCenterEngine()
    let safeEligible = makeCenterItem(source: .development, safety: .safe, title: "Maven target", path: "/Sel/p1", bytes: 1_000)
    let reviewEligible = makeCenterItem(source: .application, safety: .review, title: "Lark 舊日誌", path: "/Sel/l1", bytes: 2_000, tier: .lark)
    let protectedItem = makeCenterItem(source: .application, safety: .protected, title: "Lark 聊天資料庫", path: "/Sel/l2", bytes: 3_000, state: .blocked("受保護"))
    let indexItem = makeCenterItem(source: .index, safety: .protected, title: "CodeGraph", path: "/Sel/.codegraph", bytes: 4_000, state: .eligible)
    let runningItem = makeCenterItem(source: .ai, safety: .safe, title: "執行中快取", path: "/Sel/ai1", bytes: 5_000, state: .running)
    let recentItem = makeCenterItem(source: .application, safety: .safe, title: "近期快取", path: "/Sel/c1", bytes: 6_000, state: .recent)
    let zeroItem = makeCenterItem(source: .development, safety: .safe, title: "空目錄", path: "/Sel/z1", bytes: 0)
    let unknownItem = makeCenterItem(source: .development, safety: .safe, title: "未知大小", path: "/Sel/u1", bytes: nil)

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(
            items: [safeEligible, reviewEligible, protectedItem, indexItem, runningItem, recentItem, zeroItem, unknownItem],
            warnings: [],
            inspectedCount: 8
        )
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    for forbidden in [protectedItem, indexItem, runningItem, recentItem, zeroItem, unknownItem] {
        #expect(!forbidden.selectable)
        model.toggleSelection(forbidden.id)
    }
    #expect(model.selectedIDs.isEmpty)

    model.toggleSelection(safeEligible.id)
    model.toggleSelection(reviewEligible.id)
    #expect(model.selectedIDs == [safeEligible.id, reviewEligible.id])
}

@Test @MainActor func batchSelectionIsStrictlyRestrictedToVisibleSafeRecommendedItems() async throws {
    let engine = FakeCenterEngine()
    let chromeSafe = makeCenterItem(source: .application, safety: .safe, title: "Chrome Cache", path: "/Batch/chrome", bytes: 1_024, tier: .priority)
    let mavenSafe = makeCenterItem(source: .development, safety: .safe, title: "Maven target", path: "/Batch/maven", bytes: 2_048, tier: .priority)
    let larkReview = makeCenterItem(source: .application, safety: .review, title: "Lark 舊更新包", path: "/Batch/lark", bytes: 3_072, tier: .lark)
    let nodeModulesReview = makeCenterItem(source: .development, safety: .review, title: "node_modules", path: "/Batch/node_modules", bytes: 4_096, tier: .advanced)
    let historyReview = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "Claude 舊對話",
        path: "/Batch/history.jsonl",
        bytes: 5_120,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "Claude 舊對話")
    )
    let worktreeReview = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "Codex 工作副本",
        path: "/Batch/wt",
        bytes: 6_144,
        category: .aiWorktrees,
        aiMetadata: AIItemMetadata(toolID: "codex", kind: .worktree, title: "Codex 工作副本")
    )
    let apkReview = makeCenterItem(source: .release, safety: .review, title: "app-release.apk", path: "/Batch/app.apk", bytes: 7_168, tier: .review)
    let codeGraphIndex = makeCenterItem(source: .index, safety: .protected, title: "CodeGraph", path: "/Batch/.codegraph", bytes: nil, state: .blocked("索引受保護"))

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(
            items: [chromeSafe, mavenSafe, larkReview, nodeModulesReview, historyReview, worktreeReview, apkReview, codeGraphIndex],
            warnings: [],
            inspectedCount: 8
        )
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    // 有搜尋條件時，批選只選目前可見的 .safe 建議項
    model.query = "Maven"
    model.selectVisibleRecommended()
    #expect(model.selectedIDs == [mavenSafe.id])

    // 清除搜尋後批選，仍只加入 .safe 建議項，絕不批選任何需覆核或受保護項目
    model.query = ""
    model.selectVisibleRecommended()
    #expect(model.selectedIDs == [chromeSafe.id, mavenSafe.id])
    #expect(model.selectedReviewItems.isEmpty)

    // 切到只顯示需覆核時，不可批選
    model.clearSelection()
    model.safetyFilter = .review
    #expect(!model.canBatchSelectRecommended)
    model.selectVisibleRecommended()
    #expect(model.selectedIDs.isEmpty)
}

@Test @MainActor func previewCancelAndReenterNeverReusesConfirmationState() async throws {
    let engine = FakeCenterEngine()
    let lark = makeCenterItem(source: .application, safety: .review, title: "Lark 舊更新包", path: "/Review/lark", bytes: 2_000, tier: .lark)
    let worktree = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "Codex 工作副本",
        path: "/Review/wt",
        bytes: 3_000,
        category: .aiWorktrees,
        aiMetadata: AIItemMetadata(toolID: "codex", kind: .worktree, title: "Codex 工作副本")
    )
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [lark, worktree], warnings: [], inspectedCount: 2)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.toggleSelection(lark.id)
    model.toggleSelection(worktree.id)

    model.openReview()
    #expect(model.showReviewSheet)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)
    #expect(!model.canExecuteMove)

    model.setReviewed(lark.id, reviewed: true)
    model.setReviewed(worktree.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    #expect(model.canExecuteMove)

    // 取消預覽後重進：保留原選取清單，但絕不沿用先前逐項覆核與確認勾選
    model.cancelReview()
    #expect(!model.showReviewSheet)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)
    #expect(model.selectedIDs == [lark.id, worktree.id])

    model.openReview()
    #expect(model.showReviewSheet)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)
    #expect(!model.canExecuteMove)

    // 取消任一需覆核項目勾選也會重置總同意勾選
    model.setReviewed(lark.id, reviewed: true)
    model.setReviewed(worktree.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    #expect(model.canExecuteMove)
    model.setReviewed(lark.id, reviewed: false)
    #expect(!model.confirmedSensitiveConsent)
    #expect(!model.canExecuteMove)
}

@Test @MainActor func switchingNavigationClearsConfirmationAndCancelsInFlightScan() async throws {
    let engine = FakeCenterEngine()
    let reviewItem = makeCenterItem(source: .release, safety: .review, title: "app.ipa", path: "/Nav/app.ipa", bytes: 4_000, tier: .review)
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [reviewItem], warnings: [], inspectedCount: 1)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.toggleSelection(reviewItem.id)
    model.openReview()
    model.setReviewed(reviewItem.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    #expect(model.showReviewSheet && model.canExecuteMove)

    model.selectSection(.status)
    #expect(model.section == .status)
    #expect(!model.showReviewSheet)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)

    model.selectSection(.center)
    #expect(model.section == .center)
    #expect(!model.canExecuteMove)

    // 掃描中切換導覽會取消進行中掃描
    let started = CenterSyncFlag()
    await engine.setScanHandler { _, _, _, _ in
        started.signal()
        try await Task.sleep(for: .seconds(5))
        return CenterPreview(items: [], warnings: [], inspectedCount: 0)
    }
    model.startScan()
    try await started.waitUntilSignaled()
    #expect(model.isScanning)

    model.selectSection(.applications)
    #expect(model.section == .applications)
    #expect(!model.isScanning)
    #expect(model.preview == nil)
}

@Test @MainActor func aiGroupSelectionAndHiddenSelectionCountRespectFiltersAndSafety() async throws {
    let engine = FakeCenterEngine()
    let claudeCacheMatch = makeCenterItem(
        source: .ai,
        safety: .safe,
        title: "match-cache",
        path: "/AI/claude/match-cache",
        bytes: 1_024,
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .cache, title: "match-cache")
    )
    let claudeCacheOther = makeCenterItem(
        source: .ai,
        safety: .safe,
        title: "other-cache",
        path: "/AI/claude/other-cache",
        bytes: 1_024,
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .cache, title: "other-cache")
    )
    let claudeVersion = makeCenterItem(
        source: .ai,
        safety: .safe,
        title: "old-version",
        path: "/AI/claude/old-version",
        bytes: 2_048,
        category: .aiVersions,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .oldVersion, title: "old-version")
    )
    let claudeHistory = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "match-history",
        path: "/AI/claude/match-history",
        bytes: 3_072,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "match-history")
    )
    let codexCache = makeCenterItem(
        source: .ai,
        safety: .safe,
        title: "match-codex",
        path: "/AI/codex/match-codex",
        bytes: 1_024,
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "codex", kind: .cache, title: "match-codex")
    )
    let runningAI = makeCenterItem(
        source: .ai,
        safety: .safe,
        title: "match-running",
        path: "/AI/claude/match-running",
        bytes: 1_024,
        state: .running,
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .cache, title: "match-running")
    )

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(
            items: [claudeCacheMatch, claudeCacheOther, claudeVersion, claudeHistory, codexCache, runningAI],
            warnings: [],
            inspectedCount: 6
        )
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    // 手選需覆核歷史，切換篩選到快取並搜尋 "match"
    model.toggleSelection(claudeHistory.id)
    model.sourceFilter = .ai
    model.aiKindFilter = .cache
    model.query = "match"

    model.selectVisibleRecommendedAI(toolID: "claude", kind: .cache)
    #expect(model.selectedIDs == [claudeCacheMatch.id, claudeHistory.id])
    #expect(model.hiddenSelectionCount == 1)

    // 搜尋無符合項目時，兩筆已選項目皆在篩選外
    model.query = "no-matches"
    #expect(model.hiddenSelectionCount == 2)

    // 清除篩選後，批次選取整個 claude 群組僅加入 .safe（快取與舊版本），絕不批選需覆核或執行中項目
    model.resetFilters()
    model.clearSelection()
    model.selectVisibleRecommendedAI(toolID: "claude")
    #expect(model.selectedIDs == [claudeCacheMatch.id, claudeCacheOther.id, claudeVersion.id])
    #expect(!model.selectedIDs.contains(claudeHistory.id))
    #expect(!model.selectedIDs.contains(runningAI.id))
    #expect(model.hiddenSelectionCount == 0)
}

@Test @MainActor func selectionMutationsResetPendingReviewConfirmations() async throws {
    let engine = FakeCenterEngine()
    let r1 = makeCenterItem(source: .release, safety: .review, title: "one.apk", path: "/Mut/one.apk", bytes: 3_000, tier: .review)
    let r2 = makeCenterItem(source: .release, safety: .review, title: "two.ipa", path: "/Mut/two.ipa", bytes: 4_000, tier: .review)
    let safe = makeCenterItem(source: .development, safety: .safe, title: "npm", path: "/Mut/npm", bytes: 1_000)

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [r1, r2, safe], warnings: [], inspectedCount: 3)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.toggleSelection(r1.id)
    model.openReview()
    model.setReviewed(r1.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    #expect(model.canExecuteMove)

    // 新增選取任何項目都會重置逐項覆核與總同意勾選
    model.toggleSelection(r2.id)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)
    #expect(!model.canExecuteMove)

    // 批選可回收建議項亦重置先前的確認狀態
    model.setReviewed(r1.id, reviewed: true)
    model.setReviewed(r2.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    #expect(model.canExecuteMove)
    model.selectVisibleRecommended()
    #expect(model.selectedIDs == [r1.id, r2.id, safe.id])
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)
}

@Test @MainActor func filteredHistorySelectionKeepsExistingSelectionsAndProtectsIndexedConversations() async throws {
    let engine = FakeCenterEngine()
    let recent = makeCenterItem(
        source: .ai,
        safety: .protected,
        title: "recent",
        path: "/HistSel/recent",
        bytes: 1_024,
        modified: centerReferenceDate.addingTimeInterval(-20 * centerDay),
        state: .recent,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "recent")
    )
    let middle = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "middle",
        path: "/HistSel/middle",
        bytes: 2_048,
        modified: centerReferenceDate.addingTimeInterval(-45 * centerDay),
        state: .eligible,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "middle")
    )
    let oldest = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "oldest",
        path: "/HistSel/oldest",
        bytes: 4_096,
        modified: centerReferenceDate.addingTimeInterval(-90 * centerDay),
        state: .eligible,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "oldest")
    )
    let indexedCodex = makeCenterItem(
        source: .ai,
        safety: .protected,
        title: "indexed",
        path: "/HistSel/codex",
        bytes: 8_192,
        modified: centerReferenceDate.addingTimeInterval(-120 * centerDay),
        state: .blocked("Codex 對話受資料庫索引管理"),
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "codex", kind: .conversation, title: "indexed")
    )

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [recent, middle, oldest, indexedCodex], warnings: [], inspectedCount: 4)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.sourceFilter = .ai
    model.aiKindFilter = .history
    model.historyAgeDays = 30
    // 歷史對話屬於需覆核，批選不可勾選，須手動選取；Codex 索引對話永遠不可選。
    model.selectVisibleRecommended()
    #expect(model.selectedIDs.isEmpty)

    model.toggleSelection(middle.id)
    model.toggleSelection(oldest.id)
    model.toggleSelection(indexedCodex.id)
    #expect(model.selectedIDs == [middle.id, oldest.id])

    model.historyAgeDays = 60
    #expect(Set(model.visibleItems.map(\.id)) == [oldest.id, indexedCodex.id])
    #expect(Set(model.selectedItems.map(\.id)) == [middle.id, oldest.id])
    #expect(model.hiddenSelectionCount == 1)
}

@Test @MainActor func reviewRecordingAndMoveRequireOpenReviewInCenterSection() async throws {
    let engine = FakeCenterEngine()
    let reviewItem = makeCenterItem(source: .application, safety: .review, title: "Lark 舊更新包", path: "/Gate/lark", bytes: 2_000, tier: .lark)
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [reviewItem], warnings: [], inspectedCount: 1)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)
    model.toggleSelection(reviewItem.id)

    // 未開啟預覽頁時不得記錄覆核或執行搬移
    model.setReviewed(reviewItem.id, reviewed: true)
    model.toggleReviewed(reviewItem.id)
    model.confirmedSensitiveConsent = true
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.canExecuteMove)
    model.confirmAndMove()
    #expect(await engine.moveCalls.isEmpty)

    // 非清理中心分頁時不得開啟預覽、記錄覆核或執行搬移
    model.selectSection(.status)
    model.openReview()
    #expect(!model.showReviewSheet)
    model.setReviewed(reviewItem.id, reviewed: true)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.canExecuteMove)

    // 即使外部手動改 showReviewSheet，不在清理中心仍不可記錄覆核或搬移
    model.showReviewSheet = true
    model.setReviewed(reviewItem.id, reviewed: true)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.canExecuteMove)
    model.confirmAndMove()
    #expect(await engine.moveCalls.isEmpty)
}

@Test func isLarkDependsStrictlyOnTierRatherThanPathStrings() {
    let spoofedPathItem = makeCenterItem(
        source: .application,
        safety: .safe,
        title: "lark-demo-cache",
        path: "/Fixture/Library/Caches/LarkInternational/feishu/sample",
        tier: .priority
    )
    let actualLarkItem = makeCenterItem(
        source: .application,
        safety: .review,
        title: "舊日誌",
        path: "/Fixture/Library/Caches/generic/old.log",
        tier: .lark
    )

    #expect(!spoofedPathItem.isLark)
    #expect(spoofedPathItem.sourceBadgeLabel == CenterSource.application.rawValue)
    #expect(actualLarkItem.isLark)
    #expect(actualLarkItem.sourceBadgeLabel == "應用程式規則 · Lark")
}
