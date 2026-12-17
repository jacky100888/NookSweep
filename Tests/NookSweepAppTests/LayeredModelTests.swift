import Foundation
import SwiftUI
import Testing
@testable import NookSweep
@testable import NookSweepCore


private final class SyncFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func signal() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var isSignaled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func waitUntilSignaled(timeout: TimeInterval = 5) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !isSignaled && Date() < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(isSignaled, "等待同步訊號逾時")
    }
}

private struct FakeMoveCall: Sendable {
    let ids: Set<UUID>
    let confirmedReview: Bool
}

private actor FakeLayeredEngine: LayeredCleaning {
    var previewHandler: (@Sendable (SweepScope, @Sendable (ScanProgress) -> Void) throws -> SweepPreview)?
    var moveHandler: (@Sendable (Set<UUID>, Bool) -> CleanupReport)?

    private(set) var previewScopes: [SweepScope] = []
    private(set) var moveCalls: [FakeMoveCall] = []

    func setPreviewHandler(
        _ handler: @escaping @Sendable (SweepScope, @Sendable (ScanProgress) -> Void) throws -> SweepPreview
    ) {
        previewHandler = handler
    }

    func setMoveHandler(_ handler: @escaping @Sendable (Set<UUID>, Bool) -> CleanupReport) {
        moveHandler = handler
    }

    func preview(scope: SweepScope, progress: @Sendable (ScanProgress) -> Void) throws -> SweepPreview {
        previewScopes.append(scope)
        if let previewHandler {
            return try previewHandler(scope, progress)
        }
        return SweepPreview(items: [], warnings: [])
    }

    func move(ids: Set<UUID>, confirmedReview: Bool) -> CleanupReport {
        moveCalls.append(FakeMoveCall(ids: ids, confirmedReview: confirmedReview))
        if let moveHandler {
            return moveHandler(ids, confirmedReview)
        }
        return CleanupReport(moved: [], failures: [])
    }
}

private func makeCandidate(
    id: UUID = UUID(),
    path: String,
    title: String,
    tier: SweepTier,
    bytes: Int64? = 4_096,
    state: ItemState = .eligible,
    detail: String = ""
) -> SweepCandidate {
    SweepCandidate(
        id: id,
        url: URL(fileURLWithPath: path),
        title: title,
        tier: tier,
        bytes: bytes,
        state: state,
        detail: detail
    )
}

@MainActor
private func awaitIdle(_ model: LayeredModel) async throws {
    let deadline = Date().addingTimeInterval(30)
    while model.busy && Date() < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(!model.busy, "分層清理模型未於時限內完成操作")
}

@Test @MainActor func initialStateDoesNotAutoScanAndStartsWithEmptySelection() async throws {
    let engine = FakeLayeredEngine()
    let item = makeCandidate(
        path: "/LayeredFixture/workspace/app/target",
        title: "Maven target 產物",
        tier: .priority,
        bytes: 8_192,
        detail: "保留自訂腳本與受 Git 追蹤檔"
    )
    await engine.setPreviewHandler { _, progress in
        progress(ScanProgress(path: "/LayeredFixture/workspace/app/target", fileCount: 12))
        return SweepPreview(items: [item], warnings: ["已略過受保護的 .codegraph 目錄"])
    }

    let model = LayeredModel(engine: engine)
    #expect(!model.busy)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.scope == SweepScope())
    #expect(await engine.previewScopes.isEmpty)

    model.startScan()
    try await awaitIdle(model)

    #expect(await engine.previewScopes.count == 1)
    #expect(model.preview?.items.count == 1)
    #expect(model.warnings == ["已略過受保護的 .codegraph 目錄"])
    #expect(model.selectedIDs.isEmpty)
    #expect(model.selectedItems.isEmpty)
}

@Test @MainActor func scanCanBeCancelledAndLeavesNoStalePreview() async throws {
    let engine = FakeLayeredEngine()
    let started = SyncFlag()
    await engine.setPreviewHandler { _, progress in
        progress(ScanProgress(path: "/LayeredFixture/scanning", fileCount: 3))
        started.signal()
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if Task.isCancelled {
                throw CancellationError()
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return SweepPreview(items: [
            makeCandidate(path: "/LayeredFixture/late", title: "延遲結果", tier: .priority)
        ])
    }

    let model = LayeredModel(engine: engine)
    model.startScan()
    #expect(model.isScanning)
    #expect(model.busy)

    try await started.waitUntilSignaled()

    model.cancelScan()
    try await awaitIdle(model)

    #expect(!model.isScanning)
    #expect(!model.busy)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.status.contains("取消"))
}

@Test @MainActor func scopeMutationsSeparateWorkspacesFromReleaseProjectsAndClearPreview() async throws {
    let engine = FakeLayeredEngine()
    let priorityItem = makeCandidate(
        path: "/LayeredFixture/ws-a/target",
        title: "target",
        tier: .priority,
        bytes: 2_048
    )
    await engine.setPreviewHandler { _, _ in
        SweepPreview(items: [priorityItem])
    }

    let model = LayeredModel(engine: engine)
    let wsA = URL(fileURLWithPath: "/LayeredFixture/ws-a")
    let wsB = URL(fileURLWithPath: "/LayeredFixture/ws-b")
    let relA = URL(fileURLWithPath: "/LayeredFixture/release-a")

    model.addWorkspaces([wsA, wsA, wsB])
    #expect(model.scope.workspaces == [wsA.standardizedFileURL, wsB.standardizedFileURL])
    #expect(model.scope.releaseProjects.isEmpty)

    model.addReleaseProjects([relA, relA])
    #expect(model.scope.releaseProjects == [relA.standardizedFileURL])
    #expect(model.scope.workspaces.count == 2)

    model.startScan()
    try await awaitIdle(model)
    model.toggleSelection(priorityItem.id)
    #expect(model.selectedIDs == [priorityItem.id])

    model.addWorkspaces([wsA])
    #expect(model.preview != nil)
    #expect(model.selectedIDs == [priorityItem.id])

    model.removeWorkspace(wsB)
    #expect(model.scope.workspaces == [wsA.standardizedFileURL])
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)

    model.startScan()
    try await awaitIdle(model)
    model.toggleSelection(priorityItem.id)
    model.setArchives(true)
    #expect(model.scope.archives)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)

    model.startScan()
    try await awaitIdle(model)
    model.setIOSDevices(true)
    #expect(model.scope.iosDevices)
    #expect(model.preview == nil)

    model.startScan()
    try await awaitIdle(model)
    model.setAndroidDevices(true)
    #expect(model.scope.androidDevices)
    #expect(model.preview == nil)

    model.startScan()
    try await awaitIdle(model)
    model.removeReleaseProject(relA)
    #expect(model.scope.releaseProjects.isEmpty)
    #expect(model.preview == nil)
}

@Test @MainActor func singleTierSelectionClearsOnTierSwitchAndRejectsIneligibleOrCrossTierItems() async throws {
    let engine = FakeLayeredEngine()
    let pEligible = makeCandidate(path: "/LayeredFixture/p1", title: "Maven target", tier: .priority, bytes: 1_000)
    let pBlocked = makeCandidate(
        path: "/LayeredFixture/p2",
        title: "受保護快取",
        tier: .priority,
        bytes: 2_000,
        state: .blocked("偵測到受 Git 追蹤檔案")
    )
    let pZero = makeCandidate(path: "/LayeredFixture/p3", title: "空目錄", tier: .priority, bytes: 0)
    let pUnknown = makeCandidate(path: "/LayeredFixture/p4", title: "未知大小", tier: .priority, bytes: nil)
    let aEligible = makeCandidate(path: "/LayeredFixture/a1", title: "node_modules", tier: .advanced, bytes: 3_000)
    let lRunning = makeCandidate(path: "/LayeredFixture/l1", title: "Lark Cache", tier: .lark, bytes: 4_000, state: .running)
    let lEligible = makeCandidate(path: "/LayeredFixture/l2", title: "Lark 舊日誌", tier: .lark, bytes: 5_000)
    let rEligible = makeCandidate(path: "/LayeredFixture/r1", title: "app-release.apk", tier: .review, bytes: 6_000)

    await engine.setPreviewHandler { _, _ in
        SweepPreview(items: [pEligible, pBlocked, pZero, pUnknown, aEligible, lRunning, lEligible, rEligible])
    }

    let model = LayeredModel(engine: engine)
    model.startScan()
    try await awaitIdle(model)

    model.toggleSelection(pBlocked.id)
    model.toggleSelection(pZero.id)
    model.toggleSelection(pUnknown.id)
    model.toggleSelection(aEligible.id)
    model.toggleSelection(lRunning.id)
    model.toggleSelection(rEligible.id)
    #expect(model.selectedIDs.isEmpty)

    model.toggleSelection(pEligible.id)
    #expect(model.selectedIDs == [pEligible.id])

    model.selectTier(.advanced)
    #expect(model.activeTier == .advanced)
    #expect(model.selectedIDs.isEmpty)

    model.toggleSelection(pEligible.id)
    #expect(model.selectedIDs.isEmpty)
    model.toggleSelection(aEligible.id)
    #expect(model.selectedIDs == [aEligible.id])

    model.selectTier(.lark)
    #expect(model.selectedIDs.isEmpty)
    model.toggleSelection(lRunning.id)
    #expect(model.selectedIDs.isEmpty)
    model.toggleSelection(lEligible.id)
    #expect(model.selectedIDs == [lEligible.id])

    model.focusedID = lEligible.id
    model.openReview()
    #expect(model.showReviewSheet)
    model.resetSelection()
    #expect(model.selectedIDs.isEmpty)
    #expect(model.focusedID == nil)
    #expect(!model.showReviewSheet)
    #expect(!model.reviewConfirmed)
    #expect(model.preview != nil)
}

@Test @MainActor func batchSelectionIsStrictlyRestrictedToPriorityRecommendedItems() async throws {
    let engine = FakeLayeredEngine()
    let pRec1 = makeCandidate(path: "/LayeredFixture/chrome-cache", title: "Chrome Cache", tier: .priority, bytes: 1_024)
    let pRec2 = makeCandidate(path: "/LayeredFixture/maven-target", title: "Maven target", tier: .priority, bytes: 2_048)
    let pRecent = makeCandidate(path: "/LayeredFixture/active", title: "活躍快取", tier: .priority, bytes: 4_096, state: .recent)
    let adv = makeCandidate(path: "/LayeredFixture/ws/node_modules", title: "node_modules", tier: .advanced, bytes: 8_192)
    let lark = makeCandidate(path: "/LayeredFixture/lark/old.log", title: "Lark old.log", tier: .lark, bytes: 512)
    let review = makeCandidate(path: "/LayeredFixture/rel/app.ipa", title: "app.ipa", tier: .review, bytes: 16_384)

    await engine.setPreviewHandler { _, _ in
        SweepPreview(items: [pRec1, pRec2, pRecent, adv, lark, review])
    }

    let model = LayeredModel(engine: engine)
    model.startScan()
    try await awaitIdle(model)

    #expect(model.activeTier == .priority)
    #expect(model.canBatchSelectRecommended)
    model.selectRecommended()
    #expect(model.selectedIDs == [pRec1.id, pRec2.id])
    #expect(!model.selectedIDs.contains(pRecent.id))

    for nonBatchTier in [SweepTier.advanced, .lark, .review] {
        model.selectTier(nonBatchTier)
        #expect(!model.canBatchSelectRecommended)
        model.selectRecommended()
        #expect(model.selectedIDs.isEmpty)
    }
}

@Test @MainActor func highRiskReviewRequiresExplicitConfirmationAndInvalidatesPreviewAfterMove() async throws {
    let engine = FakeLayeredEngine()
    let apk = makeCandidate(
        path: "/LayeredFixture/release-proj/build/app-release.apk",
        title: "app-release.apk",
        tier: .review,
        bytes: 10_000,
        detail: "發佈輸出產物"
    )
    let ipa = makeCandidate(
        path: "/LayeredFixture/release-proj/build/app-release.ipa",
        title: "app-release.ipa",
        tier: .review,
        bytes: 20_000,
        detail: "含簽章封裝"
    )
    await engine.setPreviewHandler { _, _ in
        SweepPreview(items: [apk, ipa])
    }
    await engine.setMoveHandler { ids, _ in
        let moved = ids.contains(apk.id) ? [
            TrashedItem(
                originalURL: apk.url,
                trashURL: URL(fileURLWithPath: "/LayeredFixture/.Trash/app-release.apk"),
                bytes: 10_000
            )
        ] : []
        let failures = ids.contains(ipa.id) ? ["\(ipa.url.path)：檔案被佔用，已保留"] : []
        return CleanupReport(moved: moved, failures: failures)
    }

    let model = LayeredModel(engine: engine)
    model.selectTier(.review)
    model.startScan()
    try await awaitIdle(model)

    model.toggleSelection(apk.id)
    model.toggleSelection(ipa.id)
    #expect(model.requiresHighRiskConfirmation)
    #expect(model.selectedEstimatedBytes == 30_000)

    model.openReview()
    #expect(model.showReviewSheet)
    #expect(!model.reviewConfirmed)
    #expect(!model.canExecuteMove)

    model.confirmAndMove()
    try await awaitIdle(model)
    #expect(await engine.moveCalls.isEmpty)
    #expect(model.preview != nil)

    model.reviewConfirmed = true
    #expect(model.canExecuteMove)
    model.confirmAndMove()
    try await awaitIdle(model)

    let calls = await engine.moveCalls
    try #require(calls.count == 1)
    #expect(calls[0].ids == [apk.id, ipa.id])
    #expect(calls[0].confirmedReview == true)

    let outcome = try #require(model.lastOutcome)
    #expect(outcome.tier == .review)
    #expect(outcome.requestedCount == 2)
    #expect(outcome.estimatedMovedBytes == 30_000)
    #expect(outcome.movedToTrashBytes == 10_000)
    #expect(outcome.actualFreedBytes == 0)
    #expect(outcome.report.moved.first?.originalURL == apk.url)
    #expect(outcome.report.moved.first?.trashURL == URL(fileURLWithPath: "/LayeredFixture/.Trash/app-release.apk"))
    #expect(outcome.report.failures == ["\(ipa.url.path)：檔案被佔用，已保留"])
    #expect(model.showReport)

    #expect(model.selectedIDs.isEmpty)
    #expect(model.preview == nil)
    #expect(!model.reviewConfirmed)

    model.reviewConfirmed = true
    model.confirmAndMove()
    try await awaitIdle(model)
    #expect(await engine.moveCalls.count == 1)
}

@Test @MainActor func nonReviewTierMovePassesConfirmedReviewFalse() async throws {
    let engine = FakeLayeredEngine()
    let cache = makeCandidate(
        path: "/LayeredFixture/caches/npm",
        title: "npm cache",
        tier: .priority,
        bytes: 5_000
    )
    await engine.setPreviewHandler { _, _ in
        SweepPreview(items: [cache])
    }
    await engine.setMoveHandler { _, _ in
        CleanupReport(moved: [
            TrashedItem(
                originalURL: cache.url,
                trashURL: URL(fileURLWithPath: "/LayeredFixture/.Trash/npm"),
                bytes: 5_000
            )
        ], failures: [])
    }

    let model = LayeredModel(engine: engine)
    model.startScan()
    try await awaitIdle(model)
    model.selectRecommended()
    #expect(!model.requiresHighRiskConfirmation)
    #expect(model.canExecuteMove)

    model.confirmAndMove()
    try await awaitIdle(model)

    let calls = await engine.moveCalls
    try #require(calls.count == 1)
    #expect(calls[0].ids == [cache.id])
    #expect(calls[0].confirmedReview == false)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.status.contains("尚未釋放"))
}

@Test @MainActor func busyStateBlocksScopeAndTierMutations() async throws {
    let engine = FakeLayeredEngine()
    let started = SyncFlag()
    let release = SyncFlag()
    await engine.setPreviewHandler { _, _ in
        started.signal()
        let deadline = Date().addingTimeInterval(5)
        while !release.isSignaled && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        return SweepPreview(items: [])
    }

    let model = LayeredModel(engine: engine)
    model.startScan()
    try await started.waitUntilSignaled()

    #expect(model.busy)
    model.addWorkspaces([URL(fileURLWithPath: "/LayeredFixture/ignored-while-busy")])
    model.addReleaseProjects([URL(fileURLWithPath: "/LayeredFixture/ignored-rel")])
    model.setArchives(true)
    model.setIOSDevices(true)
    model.setAndroidDevices(true)
    model.selectTier(.review)

    #expect(model.scope == SweepScope())
    #expect(model.activeTier == .priority)

    release.signal()
    try await awaitIdle(model)
}

@Test @MainActor func metadataAndCodeGraphProtectedGuideCoverRequiredSafeguardsAndViewsInitialize() {
    for tier in SweepTier.allCases {
        let info = LayeredTierInfo.info(for: tier)
        #expect(!info.shortSummary.isEmpty)
        #expect(!info.coveredScope.isEmpty)
        #expect(!info.riskNotice.isEmpty)
        #expect(info.allowsBatchSelect == (tier == .priority))
        #expect(info.isHighRisk == (tier == .review))
    }

    let guideText = CodeGraphGuideStep.allSteps
        .map { $0.title + " " + $0.detail }
        .joined(separator: "\n")
    #expect(guideText.contains("停止"))
    #expect(guideText.contains("舊索引"))
    #expect(guideText.contains("_wt"))
    #expect(guideText.contains(".worktrees"))
    #expect(guideText.contains("worktree"))
    #expect(guideText.contains("獨立位置"))
    #expect(guideText.contains("回退"))

    let engine = FakeLayeredEngine()
    let model = LayeredModel(engine: engine)
    _ = LayeredView(model: model)
    _ = LayeredReviewSheet(model: model)
    _ = LayeredReportSheet(model: model)
    _ = LayeredCodeGraphGuideSheet(checkedSteps: .constant([]))
    _ = LayeredWarningsSheet(warnings: ["測試警告"], copyAction: { _ in })
}

@Test @MainActor func scanFailureClearsPreviewAndExposesErrorMessage() async throws {
    let engine = FakeLayeredEngine()
    await engine.setPreviewHandler { _, _ in
        throw CleanupError.refused("模擬權限拒絕或偵測失敗")
    }

    let model = LayeredModel(engine: engine)
    model.startScan()
    try await awaitIdle(model)

    #expect(!model.busy)
    #expect(model.preview == nil)
    #expect(model.selectedIDs.isEmpty)
    #expect(model.errorMessage?.contains("模擬權限拒絕") == true)
    #expect(model.status.contains("失敗"))
}

@Test @MainActor func searchFilterAndSelectionMutationResetHighRiskConfirmation() async throws {
    let engine = FakeLayeredEngine()
    let p1 = makeCandidate(
        path: "/LayeredFixture/ws/maven-a/target",
        title: "Maven A target",
        tier: .priority,
        bytes: 1_000,
        detail: "一般建置產物"
    )
    let p2 = makeCandidate(
        path: "/LayeredFixture/ws/chrome/Cache",
        title: "Chrome Cache",
        tier: .priority,
        bytes: 2_000,
        detail: "瀏覽器網頁快取"
    )
    let r1 = makeCandidate(
        path: "/LayeredFixture/rel/one.apk",
        title: "one.apk",
        tier: .review,
        bytes: 3_000
    )
    let r2 = makeCandidate(
        path: "/LayeredFixture/rel/two.ipa",
        title: "two.ipa",
        tier: .review,
        bytes: 4_000
    )

    await engine.setPreviewHandler { _, _ in
        SweepPreview(items: [p1, p2, r1, r2])
    }

    let model = LayeredModel(engine: engine)
    model.startScan()
    try await awaitIdle(model)

    // 篩選條件下批次選取僅選可見的建議項
    model.query = "Maven"
    #expect(model.visibleItems.map(\.id) == [p1.id])
    model.selectRecommended()
    #expect(model.selectedIDs == [p1.id])

    // 改變搜尋隱藏已選取項目時，hiddenSelectionCount 正確統計
    model.query = "Chrome"
    #expect(model.hiddenSelectionCount == 1)
    model.query = ""
    #expect(model.hiddenSelectionCount == 0)

    // 高風險層改變選取會自動重設 reviewConfirmed
    model.selectTier(.review)
    model.toggleSelection(r1.id)
    model.reviewConfirmed = true
    #expect(model.canExecuteMove)

    model.toggleSelection(r2.id)
    #expect(!model.reviewConfirmed)
    #expect(!model.canExecuteMove)
}
