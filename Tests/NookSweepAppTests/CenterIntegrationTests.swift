import Foundation
import Testing
@testable import NookSweep
@testable import NookSweepCore

@Test @MainActor func centerRoundTripMovesSyntheticFixtureToTempTrashAndInvalidatesPreview() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("NookSweep-Center-" + UUID().uuidString).resolvingSymlinksInPath()
    let workspace = root.appendingPathComponent("work")
    let target = workspace.appendingPathComponent("target/classes")
    let classFile = target.appendingPathComponent("Example.class")
    let pom = workspace.appendingPathComponent("pom.xml")
    let larkLog = root.appendingPathComponent("lark/old.log")
    let fixtureTrash = root.appendingPathComponent("fixture-trash")

    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    try fm.createDirectory(at: larkLog.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.createDirectory(at: fixtureTrash, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    try Data("<project/>".utf8).write(to: pom)
    try Data(repeating: 65, count: 4_096).write(to: classFile)
    try Data(repeating: 66, count: 2_048).write(to: larkLog)

    let targetItem = makeCenterItem(
        source: .development,
        safety: .safe,
        title: "Maven target/classes",
        detail: "標準建置產物",
        path: target.path,
        bytes: 4_096,
        tier: .priority
    )
    let larkItem = makeCenterItem(
        source: .application,
        safety: .review,
        title: "Lark old.log",
        detail: "超過 30 天舊日誌",
        path: larkLog.path,
        bytes: 2_048,
        tier: .lark
    )
    let protectedIndex = makeCenterItem(
        source: .index,
        safety: .protected,
        title: "CodeGraph .codegraph",
        detail: "受保護索引（只讀引導）",
        path: workspace.appendingPathComponent(".codegraph").path,
        bytes: nil,
        modified: nil,
        fileCount: nil,
        state: .blocked("索引受保護")
    )

    let engine = FakeCenterEngine()
    await engine.setScanHandler { scope, _, _, progress in
        #expect(scope.sweep.workspaces == [workspace.standardizedFileURL])
        progress(ScanProgress(path: target.path, fileCount: 2))
        return CenterPreview(items: [targetItem, larkItem, protectedIndex], warnings: [], inspectedCount: 3)
    }
    await engine.setMoveHandler { ids, reviewed, _, _ in
        var moved: [TrashedItem] = []
        var failures: [String] = []
        let candidates = [targetItem, larkItem]
        for candidate in candidates where ids.contains(candidate.id) {
            if candidate.safety == .review && !reviewed.contains(candidate.id) {
                failures.append("\(candidate.title)：未完成逐項覆核")
                continue
            }
            let destination = fixtureTrash.appendingPathComponent(candidate.id.uuidString + "-" + candidate.url.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: candidate.url, to: destination)
                moved.append(TrashedItem(
                    originalURL: candidate.url,
                    trashURL: destination,
                    bytes: candidate.bytes ?? 0
                ))
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        return CleanupReport(moved: moved, failures: failures)
    }

    let model = makeTestCenterModel(engine: engine)
    #expect(model.section == .center)
    model.addWorkspaces([workspace])
    model.startScan()
    try await awaitCenterIdle(model)

    #expect(model.selectedItems.isEmpty)
    #expect(model.visibleRecommendedItems.map(\.id) == [targetItem.id])

    model.selectVisibleRecommended()
    model.toggleSelection(larkItem.id)
    model.toggleSelection(protectedIndex.id) // 不可選取
    #expect(model.selectedIDs == [targetItem.id, larkItem.id])

    model.openReview()
    try #require(model.showReviewSheet)
    #expect(!model.canExecuteMove)

    model.setReviewed(larkItem.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    #expect(model.canExecuteMove)

    model.confirmAndMove()
    try await awaitCenterIdle(model)

    let outcome = try #require(model.lastOutcome)
    #expect(outcome.movedCount == 2, "\(outcome.report.failures)")
    #expect(outcome.failureCount == 0)
    #expect(outcome.movedToTrashBytes == 6_144)
    #expect(outcome.actualFreedBytes == 0)
    #expect(model.preview == nil && model.selectedIDs.isEmpty)
    #expect(!fm.fileExists(atPath: target.path))
    #expect(!fm.fileExists(atPath: larkLog.path))
    #expect(fm.fileExists(atPath: pom.path))
}

// Explicit opt-in. Never expose other processes' names or paths in the test log.
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOOKSWEEP_ACTIVITY_TEST"] == "1"))
func layeredLiveActivityAgainstFixture() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("測試 data-" + UUID().uuidString).resolvingSymlinksInPath()
    try Data("fixture".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var activity = try SweepActivity.current()
    activity.processes.removeAll()
    #expect(activity.busy(SweepPlan(url: url, kind: .log, title: "fixture")) == true)
}
