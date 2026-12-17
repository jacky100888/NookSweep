import Testing
@testable import NookSweep
@testable import NookSweepCore

@Test @MainActor func centerMoveRequiresOpenReviewEvenForSafeItems() async throws {
    let item = makeCenterItem(title: "測試快取", path: "/Fixture/demo")
    let engine = FakeCenterEngine()
    await engine.setScanHandler { _, _, _, _ in
        CenterPreview(items: [item], warnings: [], inspectedCount: 1)
    }
    let model = makeTestCenterModel(engine: engine)
    model.startScan()
    try await awaitCenterIdle(model)
    model.selectVisibleRecommended()
    #expect(!model.canExecuteMove)
    model.openReview()
    #expect(model.canExecuteMove)
    model.cancelReview()
    #expect(!model.canExecuteMove)
    model.confirmAndMove()
    #expect(!model.isMoving)
    try await awaitCenterIdle(model)
    #expect(model.preview != nil && model.lastOutcome == nil)
}
