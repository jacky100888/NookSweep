import Foundation
import Testing
@testable import NookSweep
@testable import NookSweepCore

@MainActor
private func finishLayered(_ model: LayeredModel) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(45))
    while model.busy && clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    try #require(!model.busy)
}

@Test @MainActor func layeredNavigationAndCoreRoundTrip() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
    let workspace = root.appendingPathComponent("work")
    let target = workspace.appendingPathComponent("target/classes")
    let file = target.appendingPathComponent("Example.class")
    let pom = workspace.appendingPathComponent("pom.xml")
    let trash = root.appendingPathComponent("fixture-trash")
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try Data("<project/>".utf8).write(to: pom)
    try Data(repeating: 65, count: 4096).write(to: file)
    for item in [file, target] {
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -864000)], ofItemAtPath: item.path)
    }
    let engine = LayeredEngine(home: root, activity: { .init() }, trashOperation: { url in
        guard url.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path else { throw CleanupError.refused("超出測試目錄") }
        try FileManager.default.moveItem(at: url, to: trash)
        return trash
    })
    let app = AppModel(engine: CleanupEngine(home: root, activity: { [] }))
    app.selected = ["old"]
    app.scope = .layered
    app.scopeDidChange()
    #expect(app.scope?.title == "分層清理")
    #expect(app.selected.isEmpty)
    let model = LayeredModel(engine: engine)
    model.addWorkspaces([workspace])
    model.startScan()
    try await finishLayered(model)
    try #require(model.selectedItems.isEmpty && model.visibleRecommendedItems.count == 1)
    model.selectRecommended()
    model.openReview()
    try #require(model.showReviewSheet)
    model.confirmAndMove()
    try await finishLayered(model)
    let outcome = try #require(model.lastOutcome)
    #expect(outcome.movedCount == 1, "\(outcome.report.failures)")
    #expect(outcome.actualFreedBytes == 0)
    #expect(model.preview == nil && model.selectedIDs.isEmpty)
    #expect(fm.fileExists(atPath: trash.appendingPathComponent("Example.class").path))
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
