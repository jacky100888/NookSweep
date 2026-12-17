import Foundation
import SwiftUI
import Testing
@testable import NookSweep
@testable import NookSweepCore

@Test @MainActor func defaultNavigationStartsInCleaningCenterWithThreeEntriesOnly() {
    #expect(AppSection.allCases == [.center, .status, .applications])
    let model = makeTestCenterModel()
    #expect(model.section == .center)
    #expect(!model.busy)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.scope == CenterScope())
}

@Test @MainActor func initialStateDoesNotAutoScanAndScanStartsWithEmptySelection() async throws {
    let engine = FakeCenterEngine()
    let item = makeCenterItem(
        source: .development,
        safety: .safe,
        title: "Maven target 產物",
        detail: "保留自訂腳本與受 Git 追蹤檔",
        path: "/CenterFixture/ws/app/target",
        bytes: 8_192,
        tier: .priority
    )
    await engine.setScanHandler { _, _, _, progress in
        progress(ScanProgress(path: "/CenterFixture/ws/app/target", fileCount: 12))
        return CenterPreview(
            items: [item],
            warnings: ["已略過受保護的 .codegraph 目錄"],
            inspectedCount: 12
        )
    }

    let model = makeTestCenterModel(engine: engine, runningBundleIDs: ["com.example.app"], runningAITools: ["codex"])
    #expect(await engine.scanCalls.isEmpty)

    model.startScan()
    try await awaitCenterIdle(model)

    let calls = await engine.scanCalls
    try #require(calls.count == 1)
    #expect(calls[0].runningBundleIDs == ["com.example.app"])
    #expect(calls[0].runningAITools == ["codex"])
    #expect(model.preview?.items.count == 1)
    #expect(model.inspectedCount == 12)
    #expect(model.warnings == ["已略過受保護的 .codegraph 目錄"])
    #expect(model.selectedIDs.isEmpty)
    #expect(model.selectedItems.isEmpty)
    #expect(model.scannedAt == centerReferenceDate)
}

@Test @MainActor func cancelledScanAndLateReturningTaskCannotOverwriteState() async throws {
    let engine = FakeCenterEngine()
    let started = CenterSyncFlag()
    let releaseLate = CenterSyncFlag()
    let lateItem = makeCenterItem(title: "遲到結果", path: "/CenterFixture/late", bytes: 2_048)

    await engine.setScanHandler { _, _, _, progress in
        progress(ScanProgress(path: "/CenterFixture/scanning", fileCount: 3))
        started.signal()
        try await releaseLate.waitUntilSignaled(timeout: 5)
        // 故意不檢查 Task.isCancelled，驗證遲到結果不可覆寫模型狀態。
        return CenterPreview(items: [lateItem], warnings: ["遲到警告"], inspectedCount: 99)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    #expect(model.isScanning)
    #expect(model.busy)

    try await started.waitUntilSignaled()

    model.cancelScan()
    #expect(!model.isScanning)
    #expect(!model.busy)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.status.contains("取消"))

    releaseLate.signal()
    try await Task.sleep(for: .milliseconds(50))

    #expect(model.preview == nil)
    #expect(model.allItems.isEmpty)
    #expect(model.warnings.isEmpty)
    #expect(model.status.contains("取消"))
}

@Test @MainActor func scopeAndAIAuthorizationMutationsClearPreviewSelectionsConfirmationsAndOutcome() async throws {
    let engine = FakeCenterEngine()
    let safeItem = makeCenterItem(source: .development, safety: .safe, title: "target", path: "/CenterFixture/ws-a/target", bytes: 2_048)
    let reviewItem = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "舊對話",
        path: "/CenterFixture/ai/history.jsonl",
        bytes: 4_096,
        category: .aiHistory,
        aiMetadata: AIItemMetadata(toolID: "claude", kind: .conversation, title: "舊對話")
    )
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [safeItem, reviewItem], warnings: [], inspectedCount: 2)
    }
    await engine.setMoveHandler { _, _, _, _ in
        CleanupReport(moved: [
            TrashedItem(
                originalURL: safeItem.url,
                trashURL: URL(fileURLWithPath: "/CenterFixture/.Trash/target"),
                bytes: 2_048
            )
        ], failures: [])
    }

    let model = makeTestCenterModel(engine: engine)
    let wsA = URL(fileURLWithPath: "/CenterFixture/ws-a")
    let wsB = URL(fileURLWithPath: "/CenterFixture/ws-b")
    let relA = URL(fileURLWithPath: "/CenterFixture/release-a")

    model.addWorkspaces([wsA, wsA, wsB])
    #expect(model.scope.sweep.workspaces == [wsA.standardizedFileURL, wsB.standardizedFileURL])
    #expect(model.scope.sweep.releaseProjects.isEmpty)

    model.addReleaseProjects([relA, relA])
    #expect(model.scope.sweep.releaseProjects == [relA.standardizedFileURL])
    #expect(model.scope.sweep.workspaces.count == 2)

    // 先做一次搬移產生 lastOutcome，再掃描並勾選與覆核，確認後續變更範圍／授權全部清空。
    model.startScan()
    try await awaitCenterIdle(model)
    model.toggleSelection(safeItem.id)
    model.openReview()
    model.confirmAndMove()
    try await awaitCenterIdle(model)
    #expect(model.lastOutcome != nil)

    model.startScan()
    try await awaitCenterIdle(model)
    model.toggleSelection(reviewItem.id)
    model.openReview()
    model.setReviewed(reviewItem.id, reviewed: true)
    model.confirmedSensitiveConsent = true

    // 重複加入既有工作根不應視為異動
    model.addWorkspaces([wsA])
    #expect(model.preview != nil)
    #expect(model.selectedIDs == [reviewItem.id])

    // 移除工作根會立即清空預覽、選取、確認與舊結果
    model.removeWorkspace(wsB)
    #expect(model.scope.sweep.workspaces == [wsA.standardizedFileURL])
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)
    #expect(!model.showReviewSheet)
    #expect(model.lastOutcome == nil)

    // 測試各高風險與 AI 授權開關皆會作廢預覽與選取
    let mutations: [() -> Void] = [
        { model.setArchives(true) },
        { model.setIOSDevices(true) },
        { model.setAndroidDevices(true) },
        { model.setIncludeAIHistory(true) },
        { model.setManualWorktreeReview(true) },
        { model.removeReleaseProject(relA) }
    ]
    for mutate in mutations {
        model.startScan()
        try await awaitCenterIdle(model)
        model.toggleSelection(safeItem.id)
        #expect(model.preview != nil && !model.selectedIDs.isEmpty)
        mutate()
        #expect(model.preview == nil)
        #expect(model.selectedIDs.isEmpty)
        #expect(model.reviewedIDs.isEmpty)
        #expect(!model.confirmedSensitiveConsent)
    }
    #expect(model.scope.sweep.archives)
    #expect(model.scope.sweep.iosDevices)
    #expect(model.scope.sweep.androidDevices)
    #expect(model.scope.includeAIHistory)
    #expect(model.scope.manualWorktreeReview)
    #expect(model.scope.sweep.releaseProjects.isEmpty)
}

@Test @MainActor func mixedSourceMoveSendsSingleUnifiedRequestAndBlocksReplay() async throws {
    let engine = FakeCenterEngine()
    let appCache = makeCenterItem(
        source: .application,
        safety: .safe,
        title: "Chrome Cache",
        path: "/CenterFixture/Caches/Chrome",
        bytes: 10_000,
        tier: .priority
    )
    let worktreeRelated = URL(fileURLWithPath: "/CenterFixture/repo/.git/worktrees/wt-1")
    let worktree = makeCenterItem(
        source: .ai,
        safety: .review,
        title: "AI 工作副本 wt-1",
        detail: "含未合併提交",
        path: "/CenterFixture/.codex/worktrees/wt-1",
        relatedURLs: [worktreeRelated],
        bytes: 20_000,
        category: .aiWorktrees,
        aiMetadata: AIItemMetadata(
            toolID: "codex",
            kind: .worktree,
            title: "AI 工作副本 wt-1",
            worktreeReview: AIWorktreeReview(
                headOID: "abc1234",
                commonGitDirectory: URL(fileURLWithPath: "/CenterFixture/repo/.git"),
                trackedChanges: 1,
                untrackedItems: 2,
                ignoredItems: 0,
                unmergedCommitCount: 3,
                comparisonBranch: "main"
            )
        )
    )
    let apk = makeCenterItem(
        source: .release,
        safety: .review,
        title: "app-release.apk",
        path: "/CenterFixture/release/app-release.apk",
        bytes: 30_000,
        tier: .review
    )

    let recoveryRef = WorktreeRecoveryReference(
        worktreeURL: worktree.url,
        commonGitDirectory: URL(fileURLWithPath: "/CenterFixture/repo/.git"),
        refName: "refs/nooksweep/recovery/11111111-2222-3333-4444-555555555555",
        headOID: "abc1234"
    )

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [appCache, worktree, apk], warnings: [], inspectedCount: 3)
    }
    await engine.setMoveHandler { ids, reviewed, _, _ in
        var moved: [TrashedItem] = []
        if ids.contains(appCache.id) {
            moved.append(TrashedItem(
                originalURL: appCache.url,
                trashURL: URL(fileURLWithPath: "/CenterFixture/.Trash/Chrome"),
                bytes: 10_000
            ))
        }
        if ids.contains(worktree.id), reviewed.contains(worktree.id) {
            moved.append(TrashedItem(
                originalURL: worktree.url,
                trashURL: URL(fileURLWithPath: "/CenterFixture/.Trash/wt-1"),
                bytes: 20_000,
                relatedMoves: [
                    CleanupMovedPath(
                        originalURL: worktreeRelated,
                        trashURL: URL(fileURLWithPath: "/CenterFixture/.Trash/wt-1-git"),
                        bytes: 512
                    )
                ]
            ))
        }
        let failures = ids.contains(apk.id) ? ["\(apk.url.path)：檔案被佔用，已保留"] : []
        return CleanupReport(moved: moved, failures: failures, recoveryReferences: [recoveryRef])
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.toggleSelection(appCache.id)
    model.toggleSelection(worktree.id)
    model.toggleSelection(apk.id)
    #expect(model.selectedEstimatedBytes == 60_000)
    #expect(model.requiresExtraConfirmation)

    model.openReview()
    #expect(!model.canExecuteMove)

    // 只覆核其中一項不可送出
    model.setReviewed(worktree.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    #expect(!model.allReviewItemsConfirmed)
    #expect(!model.canExecuteMove)

    // 兩項需覆核皆勾選且完成總確認才允許送出
    model.setReviewed(apk.id, reviewed: true)
    #expect(model.allReviewItemsConfirmed)
    #expect(model.canExecuteMove)

    model.confirmAndMove()
    try await awaitCenterIdle(model)

    let calls = await engine.moveCalls
    try #require(calls.count == 1)
    #expect(calls[0].ids == [appCache.id, worktree.id, apk.id])
    #expect(calls[0].reviewed == [worktree.id, apk.id])

    let outcome = try #require(model.lastOutcome)
    #expect(outcome.requestedCount == 3)
    #expect(outcome.sources == [.application, .ai, .release])
    #expect(outcome.estimatedMovedBytes == 60_000)
    #expect(outcome.movedToTrashBytes == 30_000)
    #expect(outcome.actualFreedBytes == 0)
    #expect(outcome.hasRelatedMoves)
    #expect(outcome.hasRecoveryReferences)
    #expect(outcome.report.failures == ["\(apk.url.path)：檔案被佔用，已保留"])
    #expect(model.showReport)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.reviewedIDs.isEmpty)
    #expect(!model.confirmedSensitiveConsent)
    #expect(model.status.contains("尚未釋放"))

    // 不可重播舊預覽
    model.confirmedSensitiveConsent = true
    model.confirmAndMove()
    try await awaitCenterIdle(model)
    #expect(await engine.moveCalls.count == 1)
}

@Test @MainActor func safeOnlyMovePassesEmptyReviewedSet() async throws {
    let engine = FakeCenterEngine()
    let cache = makeCenterItem(source: .development, safety: .safe, title: "npm cache", path: "/CenterFixture/npm", bytes: 5_000)
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [cache], warnings: [], inspectedCount: 1)
    }
    await engine.setMoveHandler { _, _, _, _ in
        CleanupReport(moved: [
            TrashedItem(
                originalURL: cache.url,
                trashURL: URL(fileURLWithPath: "/CenterFixture/.Trash/npm"),
                bytes: 5_000
            )
        ], failures: [])
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)
    model.selectVisibleRecommended()
    #expect(!model.requiresExtraConfirmation)
    #expect(!model.canExecuteMove)

    model.openReview()
    #expect(model.canExecuteMove)
    model.confirmAndMove()
    try await awaitCenterIdle(model)

    let calls = await engine.moveCalls
    try #require(calls.count == 1)
    #expect(calls[0].ids == [cache.id])
    #expect(calls[0].reviewed.isEmpty)
}

@Test @MainActor func busyStateBlocksScopeAuthorizationAndReentry() async throws {
    let engine = FakeCenterEngine()
    let started = CenterSyncFlag()
    let release = CenterSyncFlag()
    await engine.setScanHandler { _, _, _, _ in
        started.signal()
        try await release.waitUntilSignaled(timeout: 5)
        return CenterPreview(items: [], warnings: [], inspectedCount: 0)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await started.waitUntilSignaled()

    #expect(model.busy)
    model.startScan()
    model.addWorkspaces([URL(fileURLWithPath: "/CenterFixture/ignored-ws")])
    model.addReleaseProjects([URL(fileURLWithPath: "/CenterFixture/ignored-rel")])
    model.setArchives(true)
    model.setIOSDevices(true)
    model.setAndroidDevices(true)
    model.setIncludeAIHistory(true)
    model.setManualWorktreeReview(true)

    #expect(model.scope == CenterScope())
    #expect(await engine.scanCalls.count == 1)

    release.signal()
    try await awaitCenterIdle(model)
}

@Test @MainActor func scanFailureClearsPreviewAndExposesErrorMessage() async throws {
    let engine = FakeCenterEngine()
    await engine.setScanHandler { _, _, _, _ in
        throw CleanupError.refused("模擬權限拒絕或偵測失敗")
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    #expect(!model.busy)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.errorMessage?.contains("模擬權限拒絕") == true)
    #expect(model.status.contains("失敗"))
}

@Test @MainActor func indexGuideOpensWithoutScannedEntitiesAndNeverFabricatesItems() async throws {
    let engine = FakeCenterEngine()
    let detectedIndex = makeCenterItem(
        source: .index,
        safety: .protected,
        title: "CodeGraph 語意索引",
        detail: "受保護開發索引，只讀引導",
        path: "/CenterFixture/repo/.codegraph",
        bytes: nil,
        modified: nil,
        fileCount: nil,
        state: .blocked("索引受保護，不自動清理")
    )

    let guide = IndexGuideCatalog.profile(for: IndexGuideProfile.codeGraph.id)
    let guideText = guide.steps.map { $0.title + " " + $0.detail }.joined(separator: "\n")
    #expect(guideText.contains("停止"))
    #expect(guideText.contains("舊索引"))
    #expect(guideText.contains("_wt"))
    #expect(guideText.contains(".worktrees"))
    #expect(guideText.contains("worktree"))
    #expect(guideText.contains("獨立位置"))
    #expect(guideText.contains("回退"))

    let model = makeTestCenterModel(engine: engine)
    // 尚未掃描或沒有偵測到實體時仍可開啟引導，且不捏造項目。
    model.openIndexGuide()
    #expect(model.showIndexGuide)
    #expect(model.activeIndexGuideID == IndexGuideProfile.codeGraph.id)
    #expect(model.indexGuideFocusedURL == nil)
    #expect(model.allItems.isEmpty)

    model.setIndexStepChecked(1, checked: true)
    #expect(model.isIndexStepChecked(1))
    #expect(model.indexGuideCheckedCount() == 1)
    model.resetIndexGuideChecks()
    #expect(model.indexGuideCheckedCount() == 0)

    // 掃到索引實體時，永遠不可選，但可指向該受保護路徑開啟只讀引導。
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [detectedIndex], warnings: [], inspectedCount: 1)
    }
    model.startScan()
    try await awaitCenterIdle(model)
    #expect(!detectedIndex.selectable)
    model.toggleSelection(detectedIndex.id)
    model.selectVisibleRecommended()
    #expect(model.selectedIDs.isEmpty)

    model.openIndexGuide(item: detectedIndex)
    #expect(model.showIndexGuide)
    #expect(model.indexGuideFocusedURL == detectedIndex.url)
}

@Test @MainActor func centerViewsAndHelpInitializeCleanly() {
    let model = makeTestCenterModel()
    let updates = AppUpdateModel(currentVersion: nil)
    let help = HelpModel()

    for topic in HelpTopic.allCases {
        #expect(!topic.introduction.isEmpty)
        if topic != .updates {
            #expect(!topic.sections.isEmpty)
        }
    }

    _ = SidebarView(model: model)
    _ = CenterView(model: model)
    _ = CenterInspectorView(model: model)
    _ = CenterScopeSheet(model: model)
    _ = CenterReviewSheet(model: model)
    _ = CenterReportSheet(model: model)
    _ = CenterWarningsSheet(warnings: ["測試警告"], copyAction: { _ in })
    _ = IndexGuideSheet(model: model)
    _ = HelpView(model: help, updates: updates)
}

@Test @MainActor func movingStateBlocksSectionSwitchScopeMutationsAndDuplicateMove() async throws {
    let engine = FakeCenterEngine()
    let started = CenterSyncFlag()
    let release = CenterSyncFlag()
    let safeItem = makeCenterItem(source: .development, safety: .safe, title: "Gradle cache", path: "/Moving/gradle", bytes: 4_096)

    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [safeItem], warnings: [], inspectedCount: 1)
    }
    await engine.setMoveHandler { _, _, _, _ in
        started.signal()
        try? await release.waitUntilSignaled(timeout: 5)
        return CleanupReport(moved: [
            TrashedItem(
                originalURL: safeItem.url,
                trashURL: URL(fileURLWithPath: "/Moving/.Trash/gradle"),
                bytes: 4_096
            )
        ], failures: [])
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)

    model.toggleSelection(safeItem.id)
    model.openReview()
    model.confirmAndMove()
    try await started.waitUntilSignaled()

    #expect(model.isMoving)
    #expect(model.busy)
    model.selectSection(.status)
    #expect(model.section == .center)
    model.addWorkspaces([URL(fileURLWithPath: "/Moving/ignored")])
    model.setIncludeAIHistory(true)
    model.confirmAndMove()
    #expect(model.scope == CenterScope())

    release.signal()
    try await awaitCenterIdle(model)
    #expect(await engine.moveCalls.count == 1)
    #expect(model.lastOutcome?.movedCount == 1)
}

@Test @MainActor func lateScanAfterStartingNewerScanCannotOverwriteNewerPreview() async throws {
    let engine = FakeCenterEngine()
    let firstStarted = CenterSyncFlag()
    let releaseFirst = CenterSyncFlag()
    let firstItem = makeCenterItem(title: "舊掃描項目", path: "/Race/old", bytes: 1_000)
    let secondItem = makeCenterItem(title: "新掃描項目", path: "/Race/new", bytes: 2_000)

    await engine.setScanHandler { scope, _, _, _ in
        if scope.sweep.archives == false {
            firstStarted.signal()
            try await releaseFirst.waitUntilSignaled(timeout: 5)
            return CenterPreview(items: [firstItem], warnings: ["舊警告"], inspectedCount: 1)
        }
        return CenterPreview(items: [secondItem], warnings: [], inspectedCount: 2)
    }

    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await firstStarted.waitUntilSignaled()

    model.cancelScan()
    model.setArchives(true)
    model.startScan()
    try await awaitCenterIdle(model)
    #expect(model.allItems.map(\.id) == [secondItem.id])

    releaseFirst.signal()
    try await Task.sleep(for: .milliseconds(50))

    #expect(model.allItems.map(\.id) == [secondItem.id])
    #expect(model.warnings.isEmpty)
}
