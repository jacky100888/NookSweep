import Foundation
import Testing
@testable import NookSweep
@testable import NookSweepCore

@Test @MainActor func centerModelAndProductionEngineShareReviewedInventory() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    let project = root.appendingPathComponent("work")
    let classes = project.appendingPathComponent("target/classes")
    let index = project.appendingPathComponent(".codegraph")
    let lark = root.appendingPathComponent("Library/Caches/LarkInternational/aha/users/123/profile_main/Code Cache")
    let general = root.appendingPathComponent("Library/Caches/Sample")
    let allowed = Set([classes, lark, general].map(CenterMerge.key))
    defer { try? fm.removeItem(at: root) }
    for directory in [classes, index, lark, general] {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(directory == classes ? "Example.class" : "data")
        try Data(repeating: 42, count: 8192).write(to: file)
        for url in [file, directory] {
            try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -45 * 86400)], ofItemAtPath: url.path)
        }
    }
    try Data("<project/>".utf8).write(to: project.appendingPathComponent("pom.xml"))
    let engine = CenterEngine(home: root, activity: { .init() }, trashOperation: { source in
        guard allowed.contains(CenterMerge.key(source)) else { throw CleanupError.refused("非測試目標") }
        let destination = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
    })
    let model = CenterModel(engine: engine, runningBundleIDsProvider: { [] }, runningAIToolsProvider: { _ in [] })
    model.addWorkspaces([project])
    model.startScan()
    try await awaitCenterIdle(model)
    #expect(model.selectedIDs.isEmpty)
    let guide = try #require(model.allItems.first { $0.source == .index })
    model.toggleSelection(guide.id)
    model.selectVisibleRecommended()
    #expect(Set(model.selectedItems.map { CenterMerge.key($0.url) }) == [CenterMerge.key(general), CenterMerge.key(classes)])
    let log = try #require(model.allItems.first { CenterMerge.key($0.url) == CenterMerge.key(lark) })
    model.toggleSelection(log.id)
    model.openReview()
    #expect(!model.canExecuteMove)
    model.setReviewed(log.id, reviewed: true)
    model.confirmedSensitiveConsent = true
    try #require(model.canExecuteMove)
    model.confirmAndMove()
    try await awaitCenterIdle(model)
    let outcome = try #require(model.lastOutcome)
    #expect(outcome.report.failures.isEmpty, "\(outcome.report.failures)")
    #expect(Set(outcome.report.moved.map { CenterMerge.key($0.originalURL) }) == allowed)
    #expect(outcome.actualFreedBytes == 0 && model.preview == nil && model.selectedIDs.isEmpty)
    #expect(fm.fileExists(atPath: index.appendingPathComponent("data").path))
    #expect(fm.fileExists(atPath: project.appendingPathComponent("pom.xml").path))
}
