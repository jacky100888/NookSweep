import Foundation
import Testing
@testable import NookSweepCore

@Test(arguments: ["ignored/chat.sqlite", "ignored/.git/config", "ignored/PG_VERSION", "ignored/.codegraph/index"])
func centerManualReviewCannotMoveSensitiveWorktree(_ relative: String) async throws {
    let value = try WorktreeFixture()
    defer { try? value.fixture.dispose() }
    let file = value.worktree.appendingPathComponent(relative)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("fixture".utf8).write(to: file)
    var scope = CenterScope()
    scope.manualWorktreeReview = true
    let engine = CenterEngine(home: value.fixture.home, activity: { .init() }, trashOperation: { _ in
        Issue.record("不得嘗試搬移受保護資料")
        throw CleanupError.refused("不搬移")
    })
    let row = try #require(try await engine.scan(scope: scope).items.first { $0.category == .aiWorktrees })
    #expect(!row.selectable && row.safety == .protected)
    #expect(FileManager.default.fileExists(atPath: file.path))
}
