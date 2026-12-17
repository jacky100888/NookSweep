import Foundation
import Testing
@testable import NookSweepCore

private func insertWorktreeFile(_ file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("fixture".utf8).write(to: file)
}

private var manualScope: CenterScope {
    var scope = CenterScope()
    scope.manualWorktreeReview = true
    return scope
}

private func rejectMove(_ source: URL) throws -> URL {
    Issue.record("受保護項目不應進入搬移階段：\(source.lastPathComponent)")
    throw CleanupError.refused("不得搬移")
}

@Test(arguments: ["ignored/chat.sqlite", "ignored/deep/PG_VERSION", "ignored/.git/config", "ignored/.env.local"])
func centerWorktreeRejectsInsertionAfterPreview(_ relative: String) async throws {
    let value = try WorktreeFixture()
    defer { try? value.fixture.dispose() }
    let engine = CenterEngine(home: value.fixture.home, activity: { .init() }, trashOperation: rejectMove)
    let row = try #require(try await engine.scan(scope: manualScope).items.first { $0.category == .aiWorktrees })
    try #require(row.selectable && row.safety == .review)
    let file = value.worktree.appendingPathComponent(relative)
    try insertWorktreeFile(file)
    let result = await engine.move(ids: [row.id], reviewed: [row.id])
    #expect(result.moved.isEmpty && result.failures.count == 1)
    #expect(result.recoveryReferences.isEmpty)
    #expect(try Data(contentsOf: file) == Data("fixture".utf8))
}

@Test(arguments: ["chat.db", "deep/.git/config", "ignored/PG_VERSION", "nested/chat.sqlite-wal"])
func centerWorktreeRegistrationCannotHideSensitiveData(_ relative: String) async throws {
    let value = try WorktreeFixture()
    defer { try? value.fixture.dispose() }
    let admin = try GitInspection(repository: value.worktree).administrationDirectory
    let file = admin.appendingPathComponent(relative)
    try insertWorktreeFile(file)
    let engine = CenterEngine(home: value.fixture.home, activity: { .init() }, trashOperation: rejectMove)
    let row = try #require(try await engine.scan(scope: manualScope).items.first { $0.category == .aiWorktrees })
    #expect(row.safety == .protected && !row.selectable)
    #expect(await engine.move(ids: [row.id], reviewed: [row.id]).moved.isEmpty)
    #expect(try Data(contentsOf: file) == Data("fixture".utf8))
}

@Test func centerWorktreeRejectsInsertionAfterPin() async throws {
    let value = try WorktreeFixture()
    defer { try? value.fixture.dispose() }
    let file = value.worktree.appendingPathComponent("ignored/deep/messages.sqlite")
    let refs = value.primary.appendingPathComponent(".git/refs/nooksweep/recovery")
    let engine = CenterEngine(home: value.fixture.home, activity: {
        if FileManager.default.fileExists(atPath: refs.path) { try insertWorktreeFile(file) }
        return .init()
    }, trashOperation: rejectMove)
    let row = try #require(try await engine.scan(scope: manualScope).items.first { $0.category == .aiWorktrees })
    try #require(row.selectable)
    let result = await engine.move(ids: [row.id], reviewed: [row.id])
    #expect(result.moved.isEmpty && result.failures.count == 1)
    let ref = try #require(result.recoveryReferences.first)
    try WorktreeFixture.git(["show-ref", "--verify", ref.refName], at: value.primary)
    #expect(try Data(contentsOf: file) == Data("fixture".utf8))
}

@Test(arguments: [true, false])
func centerWorktreeRegistrationRecheckedAndRestorable(_ inject: Bool) async throws {
    let value = try WorktreeFixture()
    defer { try? value.fixture.dispose() }
    let root = value.worktree
    let home = value.fixture.home
    let admin = try GitInspection(repository: root).administrationDirectory
    let sensitive = admin.appendingPathComponent("nested/chat.sqlite")
    let engine = CenterEngine(home: home, activity: { .init() }, trashOperation: { source in
        let destination = home.appendingPathComponent("trash-\(UUID())")
        if inject && source.path == admin.path { Issue.record("不應搬移已改變的登記目錄") }
        try FileManager.default.moveItem(at: source, to: destination)
        if inject { try insertWorktreeFile(sensitive) }
        return destination
    })
    let row = try #require(try await engine.scan(scope: manualScope).items.first { $0.category == .aiWorktrees })
    try #require(row.selectable && row.relatedURLs.count == 1)
    let report = await engine.move(ids: [row.id], reviewed: [row.id])
    let pin = try #require(report.recoveryReferences.first)
    if inject {
        #expect(report.moved.isEmpty && report.failures.count == 1)
        #expect(try Data(contentsOf: sensitive) == Data("fixture".utf8))
    } else {
        #expect(report.failures.isEmpty)
        let moved = try #require(report.moved.first)
        let registration = try #require(moved.relatedMoves.first)
        #expect(registration.originalURL.path == admin.path)
        try FileManager.default.moveItem(at: registration.trashURL, to: registration.originalURL)
        try FileManager.default.moveItem(at: moved.trashURL, to: moved.originalURL)
    }
    let restored = try String(contentsOf: root.appendingPathComponent("source.txt"), encoding: .utf8)
    #expect(restored == "initial")
    try WorktreeFixture.git(["show-ref", "--verify", pin.refName], at: value.primary)
    try WorktreeFixture.git(["status", "--porcelain"], at: root)
}
