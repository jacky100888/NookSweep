import Foundation
import Testing
@testable import NookSweep
@testable import NookSweepCore

@Test @MainActor func historyDateFiltersUseInclusiveFifteenThirtyAndSixtyDayBoundaries() async throws {
    let engine = FakeCenterEngine()
    func historyItem(_ name: String, age: TimeInterval?, state: ItemState = .eligible) -> CenterItem {
        makeCenterItem(
            source: .ai,
            safety: state == .eligible ? .review : .protected,
            title: name,
            path: "/History/\(name)",
            bytes: age == nil ? nil : 1_024,
            modified: age.map { centerReferenceDate.addingTimeInterval(-$0) },
            state: state,
            category: .aiHistory,
            aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: name)
        )
    }

    let entries = [
        historyItem("future", age: -1, state: .recent),
        historyItem("before15", age: 15 * centerDay - 1, state: .recent),
        historyItem("at15", age: 15 * centerDay, state: .recent),
        historyItem("before30", age: 30 * centerDay - 1, state: .recent),
        historyItem("at30", age: 30 * centerDay),
        historyItem("before60", age: 60 * centerDay - 1),
        historyItem("at60", age: 60 * centerDay),
        historyItem("unknown", age: nil, state: .blocked("未取得日期"))
    ]
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: entries, warnings: [], inspectedCount: entries.count)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.sourceFilter = .ai
    model.aiKindFilter = .history
    #expect(model.historyAgeDays == 0)
    #expect(Set(model.visibleItems.map(\.title)) == Set(entries.map(\.title)))

    let expected: [(Int, Set<String>)] = [
        (15, ["at15", "before30", "at30", "before60", "at60"]),
        (30, ["at30", "before60", "at60"]),
        (60, ["at60"])
    ]
    for (days, names) in expected {
        model.historyAgeDays = days
        #expect(Set(model.visibleItems.map(\.title)) == names)
    }

    model.historyAgeDays = 15
    #expect(model.visibleItems.first { $0.title == "at15" }?.state == .recent)
    #expect(CleanupCategory.aiHistory.minimumDays == 30)
}

@Test @MainActor func historyDateFiltersDoNotHideRecentDataInOtherScopes() async throws {
    let engine = FakeCenterEngine()
    let recentHistory = makeCenterItem(
        source: .ai,
        safety: .protected,
        title: "recent-history",
        path: "/Scope/recent-history",
        modified: centerReferenceDate.addingTimeInterval(-2 * centerDay),
        state: .recent,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "recent-history")
    )
    let oldHistory = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "old-history",
        path: "/Scope/old-history",
        modified: centerReferenceDate.addingTimeInterval(-90 * centerDay),
        state: .eligible,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "old-history")
    )
    let recentCache = makeCenterItem(
        source: .ai,
        safety: .protected,
        title: "recent-cache",
        path: "/Scope/recent-cache",
        modified: centerReferenceDate.addingTimeInterval(-2 * centerDay),
        state: .recent,
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .cache, title: "recent-cache")
    )
    let ordinaryLog = makeCenterItem(
        source: .application,
        safety: .protected,
        title: "ordinary-log",
        path: "/Scope/ordinary-log",
        modified: centerReferenceDate.addingTimeInterval(-2 * centerDay),
        state: .recent,
        category: .logs
    )

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [recentHistory, oldHistory, recentCache, ordinaryLog], warnings: [], inspectedCount: 4)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.sourceFilter = .ai
    model.aiKindFilter = .history
    model.historyAgeDays = 60
    #expect(model.visibleItems.map(\.id) == [oldHistory.id])

    // 離開歷史子類後，60 天條件不得隱藏其他近期 AI 資料
    model.aiKindFilter = .all
    #expect(Set(model.visibleItems.map(\.id)) == [recentHistory.id, oldHistory.id, recentCache.id])

    // 切到全部來源或應用程式規則，近期日誌亦不受歷史日期條件隱藏
    model.sourceFilter = nil
    #expect(Set(model.visibleItems.map(\.id)) == [recentHistory.id, oldHistory.id, recentCache.id, ordinaryLog.id])
    model.aiKindFilter = .history
    model.sourceFilter = .application
    #expect(model.visibleItems.map(\.id) == [ordinaryLog.id])
}

@Test @MainActor func sortingHandlesSizeDateSafetyStableTiesAndUnknownLast() async throws {
    let engine = FakeCenterEngine()
    let recent = makeCenterItem(
        source: .application,
        safety: .review,
        title: "recent",
        path: "/Sort/recent",
        bytes: 2_000,
        modified: centerReferenceDate.addingTimeInterval(-centerDay)
    )
    let tieZ = makeCenterItem(
        source: .development,
        safety: .safe,
        title: "z-tie",
        path: "/Sort/z-tie",
        bytes: 1_000,
        modified: centerReferenceDate.addingTimeInterval(-30 * centerDay)
    )
    let tieA = makeCenterItem(
        source: .development,
        safety: .safe,
        title: "a-tie",
        path: "/Sort/a-tie",
        bytes: 500,
        modified: centerReferenceDate.addingTimeInterval(-30 * centerDay)
    )
    let oldest = makeCenterItem(
        source: .release,
        safety: .review,
        title: "oldest",
        path: "/Sort/oldest",
        bytes: 3_000,
        modified: centerReferenceDate.addingTimeInterval(-60 * centerDay)
    )
    let unknown = makeCenterItem(
        source: .index,
        safety: .protected,
        title: "unknown",
        path: "/Sort/unknown",
        bytes: nil,
        modified: nil,
        state: .blocked("未取得日期與容量")
    )

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [tieZ, unknown, recent, oldest, tieA], warnings: [], inspectedCount: 5)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    // 預設大小由大到小，未知容量置底
    #expect(model.sortOption == .sizeDescending)
    #expect(model.visibleItems.map(\.id) == [oldest.id, recent.id, tieZ.id, tieA.id, unknown.id])

    // 大小由小到大，未知容量仍置底
    model.sortOption = .sizeAscending
    #expect(model.visibleItems.map(\.id) == [tieA.id, tieZ.id, recent.id, oldest.id, unknown.id])

    // 最近修改由舊到新，同日期依路徑穩定排序，未知日期置底
    model.sortOption = .dateOldest
    #expect(model.visibleItems.map(\.id) == [oldest.id, tieA.id, tieZ.id, recent.id, unknown.id])

    // 最近修改由新到舊，未知日期仍置底
    model.sortOption = .dateNewest
    #expect(model.visibleItems.map(\.id) == [recent.id, tieA.id, tieZ.id, oldest.id, unknown.id])

    // 安全分級：可回收 → 需覆核 → 受保護，同分級依大小由大到小
    model.sortOption = .safety
    #expect(model.visibleItems.map(\.id) == [tieZ.id, tieA.id, oldest.id, recent.id, unknown.id])
}

@Test @MainActor func kpiSourceReasonAndSearchFiltersComposeWhilePreservingSelections() async throws {
    let engine = FakeCenterEngine()
    let safeCache = makeCenterItem(
        source: .application,
        safety: .safe,
        title: "Chrome Cache",
        detail: "閒置 19 天可重建",
        path: "/Filter/Chrome/Cache",
        bytes: 1_000
    )
    let larkReview = makeCenterItem(
        source: .application,
        safety: .review,
        title: "Lark 舊更新包",
        detail: "早於已安裝版本",
        path: "/Filter/Lark/update.zip",
        bytes: 2_000,
        tier: .lark
    )
    let runningAI = makeCenterItem(
        source: .ai,
        safety: .protected,
        title: "Codex Log",
        path: "/Filter/codex/log",
        bytes: 3_000,
        state: .running,
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "codex", kind: .cache, title: "Codex Log")
    )
    let recentDev = makeCenterItem(
        source: .development,
        safety: .protected,
        title: "DerivedData",
        path: "/Filter/DerivedData",
        bytes: 4_000,
        state: .recent
    )
    let indexItem = makeCenterItem(
        source: .index,
        safety: .protected,
        title: "CodeGraph 索引",
        path: "/Filter/repo/.codegraph",
        bytes: nil,
        state: .blocked("索引受保護")
    )

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [safeCache, larkReview, runningAI, recentDev, indexItem], warnings: [], inspectedCount: 5)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    #expect(model.count(for: nil) == 5)
    #expect(model.count(for: .safe) == 1)
    #expect(model.count(for: .review) == 1)
    #expect(model.count(for: .protected) == 3)
    #expect(model.measuredBytes(for: .safe) == 1_000)
    #expect(model.measuredBytes(for: .review) == 2_000)
    #expect(model.measuredBytes(for: .protected) == 7_000)
    #expect(model.hasUnmeasuredItems(for: .protected))

    model.toggleSelection(safeCache.id)
    model.toggleSelection(larkReview.id)

    model.safetyFilter = .protected
    #expect(model.visibleItems.count == 3)
    #expect(model.selectedIDs == [safeCache.id, larkReview.id])
    #expect(model.hiddenSelectionCount == 2)

    model.safetyFilter = nil
    model.reasonFilter = .running
    #expect(model.visibleItems.map(\.id) == [runningAI.id])

    model.reasonFilter = .recent
    #expect(model.visibleItems.map(\.id) == [recentDev.id])

    model.reasonFilter = .protectedOrIndex
    #expect(model.visibleItems.map(\.id) == [indexItem.id])

    model.reasonFilter = .all
    model.query = "早於已安裝"
    #expect(model.visibleItems.map(\.id) == [larkReview.id])

    model.resetFilters()
    #expect(model.visibleItems.count == 5)
    #expect(model.hiddenSelectionCount == 0)
}

@Test func aiDataKindKeepsMetadataAndFallsBackToCategory() {
    let localCenter = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "local",
        path: "/Kind/local",
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "cursor", kind: .localHistory, title: "local")
    )
    #expect(localCenter.aiDataKind == .localHistory)

    let categories: [(CleanupCategory, AIDataKind)] = [
        (.aiCaches, .cache),
        (.aiHistory, .conversation),
        (.aiVersions, .oldVersion),
        (.aiWorktrees, .worktree)
    ]
    for (category, expected) in categories {
        let centerItem = makeCenterItem(
            source: .ai,
            safety: .safe,
            title: "fallback",
            path: "/Kind/fallback",
            category: category
        )
        #expect(centerItem.aiDataKind == expected)

        let legacyItem = CleanupItem(
            url: URL(fileURLWithPath: "/Kind/legacy"),
            category: category,
            bytes: 1,
            fileCount: 1,
            modified: centerReferenceDate,
            state: .eligible,
            fingerprint: "fixture"
        )
        #expect(legacyItem.aiDataKind == expected)
    }
}

@Test @MainActor func searchMatchesTitlePathDetailReasonAIToolAndRelatedPaths() async throws {
    let engine = FakeCenterEngine()
    let worktree = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "feature-alpha",
        detail: "未合併分支工作副本",
        path: "/Search/worktrees/feature-alpha",
        relatedURLs: [URL(fileURLWithPath: "/Search/main-repo/.git/worktrees/git-admin-99")],
        bytes: 4_096,
        category: .aiWorktrees,
        aiMetadata: AIItemMetadata(toolID: "codex", kind: .worktree, title: "feature-alpha", note: "含本機未提交修正")
    )
    let other = makeCenterItem(
        source: .application,
        safety: .safe,
        title: "Safari Cache",
        detail: "一般快取",
        path: "/Search/Caches/Safari",
        bytes: 1_024
    )

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [worktree, other], warnings: [], inspectedCount: 2)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    for query in ["feature-alpha", "git-admin-99", "未合併分支", "Codex", "本機未提交修正"] {
        model.query = query
        #expect(model.visibleItems.map(\.id) == [worktree.id], "搜尋關鍵字「\(query)」應命中工作副本")
    }
}

@Test @MainActor func sourceFilterAndAIToolKindFiltersCoverAllSourcesAndRunningTools() async throws {
    let engine = FakeCenterEngine()
    let appItem = makeCenterItem(source: .application, safety: .safe, title: "App Cache", path: "/Src/app")
    let devItem = makeCenterItem(source: .development, safety: .safe, title: "Maven target", path: "/Src/dev")
    let aiClaude = makeCenterItem(
        source: .ai,
        safety: .safe,
        title: "Claude Debug",
        path: "/Src/ai/claude",
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .cache, title: "Claude Debug")
    )
    let aiCursorRunning = makeCenterItem(
        source: .ai,
        safety: .protected,
        title: "Cursor History",
        path: "/Src/ai/cursor",
        state: .running,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "cursor", kind: .localHistory, title: "Cursor History")
    )
    let releaseItem = makeCenterItem(source: .release, safety: .review, title: "Release APK", path: "/Src/rel.apk", tier: .review)
    let indexItem = makeCenterItem(source: .index, safety: .protected, title: "CodeGraph", path: "/Src/.codegraph", bytes: nil, state: .blocked("索引受保護"))

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [appItem, devItem, aiClaude, aiCursorRunning, releaseItem, indexItem], warnings: [], inspectedCount: 6)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    #expect(model.availableAITools.map(\.id) == ["claude", "cursor"])
    #expect(model.runningAIToolNames == ["Cursor"])

    let expectedBySource: [(CenterSource, [UUID])] = [
        (.application, [appItem.id]),
        (.development, [devItem.id]),
        (.ai, [aiClaude.id, aiCursorRunning.id]),
        (.release, [releaseItem.id]),
        (.index, [indexItem.id])
    ]
    for (source, expected) in expectedBySource {
        model.sourceFilter = source
        #expect(Set(model.visibleItems.map(\.id)) == Set(expected))
    }

    model.sourceFilter = .ai
    model.aiToolFilter = "cursor"
    model.aiKindFilter = .history
    #expect(model.visibleItems.map(\.id) == [aiCursorRunning.id])
    #expect(model.hasActiveFilters)

    model.resetFilters()
    #expect(!model.hasActiveFilters)
    #expect(model.visibleItems.count == 6)
}

@Test @MainActor func kpiByteTotalsIgnoreUnknownSizesAndFlagUnmeasuredItems() async throws {
    let engine = FakeCenterEngine()
    let measured = makeCenterItem(source: .development, safety: .safe, title: "Measured", path: "/Bytes/m", bytes: 12_345)
    let unmeasured = makeCenterItem(source: .index, safety: .protected, title: "Unmeasured", path: "/Bytes/u", bytes: nil, state: .blocked("不遞迴量測"))

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [measured, unmeasured], warnings: [], inspectedCount: 2)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    #expect(model.measuredBytes(for: nil) == 12_345)
    #expect(model.hasUnmeasuredItems(for: nil))
    #expect(!model.hasUnmeasuredItems(for: .safe))
    #expect(model.hasUnmeasuredItems(for: .protected))
    #expect(model.measuredBytes(for: .protected) == 0)
}
