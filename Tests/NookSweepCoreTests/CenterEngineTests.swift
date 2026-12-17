import Foundation
import Testing
@testable import NookSweepCore

private let chromePath = "Library/Caches/Google/Chrome/Default/Cache"
private let larkPath = "Library/Caches/LarkInternational/aha/users/123/profile_main/Code Cache"
private let historyPath = ".gemini/tmp/project/chats/session-old.json"

private extension Fixture {
    func center(_ activity: @escaping @Sendable () throws -> SweepActivity = { .init() }) -> CenterEngine {
        CenterEngine(home: home, activity: activity, trashOperation: moveToFixture)
    }

    func moveToFixture(_ source: URL) throws -> URL {
        guard source.standardizedFileURL.pathComponents.starts(with: home.standardizedFileURL.pathComponents)
        else { throw CleanupError.refused("越界") }
        let destination = home.appendingPathComponent("trash-\(UUID())")
        try FileManager.default.moveItem(at: source, to: destination)
        return destination
    }
}

@Test func centerMixedSourcesConsumeOnePreview() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    for path in ["Library/Caches/example", chromePath, larkPath, ".npm/_cacache/content-v2",
                 "Library/Caches/Codex/Cache"] { try f.cache(path) }
    try f.aiFile(historyPath)
    let engine = f.center()
    var scope = CenterScope()
    scope.includeAIHistory = true
    let rows = try await engine.scan(scope: scope).items
    #expect(rows.count == 6)
    #expect(rows.filter(\.recommended).count == 4)
    let ids = Set(rows.map(\.id))
    let reviews = Set(rows.filter { $0.safety == .review }.map(\.id))
    #expect(reviews.count == 2)
    let report = await engine.move(ids: ids, reviewed: reviews)
    #expect(report.failures.isEmpty, "\(report.failures)")
    #expect(report.moved.count == 6)
    #expect(report.bytes == rows.compactMap(\.bytes).reduce(0, +))
    #expect(await engine.move(ids: ids, reviewed: reviews).moved.isEmpty)
}

@Test(arguments: ["empty", "missing", "extra", "foreign", "stale"])
func centerRejectsInvalidBatch(_ mode: String) async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let lark = try f.cache(larkPath)
    try f.cache()
    try f.aiFile(historyPath)
    let engine = f.center()
    let old = try await engine.scan(scope: .init())
    #expect(old.items.first { $0.category == .aiHistory }?.selectable == false)
    var scope = CenterScope()
    scope.includeAIHistory = true
    let rows = try await engine.scan(scope: scope).items
    let ids = Set(rows.map(\.id))
    let reviews = Set(rows.filter { $0.safety == .review }.map(\.id))
    var selected = ids, reviewed = reviews
    switch mode {
    case "empty": selected = []; reviewed = []
    case "missing": reviewed.removeFirst()
    case "extra": reviewed = ids
    case "foreign": selected.insert(UUID())
    default: selected.insert(old.items[0].id)
    }
    let result = await engine.move(ids: selected, reviewed: reviewed)
    #expect(result.moved.isEmpty && !result.failures.isEmpty)
    #expect(await engine.move(ids: ids, reviewed: reviews).moved.isEmpty)
    #expect(FileManager.default.fileExists(atPath: lark.path))
}

@Test func centerIndexesAreDiscoveredOnlyInsideSelectedRoots() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let index = try f.cache("work/demo/.CodeGraph")
    try f.cache("other/.codegraph")
    try f.cache("Library/Caches/example/.codegraph")
    let engine = f.center()
    #expect(try await engine.scan(scope: .init()).items.allSatisfy { $0.source != .index })
    var scope = CenterScope()
    scope.sweep.workspaces = ["work", "work/demo"].map { f.home.appendingPathComponent($0) }
    let rows = try await engine.scan(scope: scope).items
    let indexes = rows.filter { $0.source == .index }
    #expect(indexes.count == 1)
    #expect(indexes.first?.url.path == index.standardizedFileURL.path)
    #expect(rows.allSatisfy { $0.bytes == nil && !$0.selectable })
    #expect(await engine.move(ids: Set(indexes.map(\.id)), reviewed: []).moved.isEmpty)
}

private func claim(_ path: String, _ safety: CenterSafety = .safe, related: [String] = []) -> CenterItem {
    CenterItem(id: UUID(), source: safety == .safe ? .development : .ai, safety: safety,
        title: "fixture", detail: "fixture", url: URL(fileURLWithPath: path),
        relatedURLs: related.map { URL(fileURLWithPath: $0) }, bytes: 4096, modified: nil, fileCount: 1,
        state: safety == .protected ? .blocked("保留") : .eligible, category: nil, tier: nil, aiMetadata: nil)
}

@Test func centerTransitiveOwnershipAndOrder() throws {
    let input = [claim("/private/tmp/CAFÉ"), claim("/tmp/cafe\u{301}/item", .review, related: ["/tmp/B"]),
                 claim("/tmp/b/child", related: ["/tmp/c"]), claim("/tmp/C", .protected),
                 claim("/tmp/beta"), claim("/tmp/paired", related: ["/tmp/paired/child"])]
    for rows in [input, Array(input.reversed())] {
        let output = try CenterMerge.resolve(rows)
        #expect(output.filter(\.selectable).map(\.id) == [input[4].id])
        #expect(output.filter { !$0.selectable }.allSatisfy { $0.safety == .protected })
    }
}

@Test func centerDuplicateOwnershipCannotDoubleCount() throws {
    let rows = [claim("/tmp/parent"), claim("/tmp/PARENT", .protected),
                claim("/tmp/parent/child"), claim("/tmp/parent/CHILD", .review)]
    for input in [rows, Array(rows.reversed())] {
        let result = try CenterMerge.resolve(input)
        #expect(result.count == 2)
        #expect(result.contains { $0.id == rows[1].id })
        #expect(result.allSatisfy { !$0.selectable })
        #expect(result.compactMap(\.bytes).reduce(0, +) == 4096)
    }
}

@Test func centerProtectedRepositoryBlocksNestedProject() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let folder = ".local/share/opencode/repos/sample"
    let pom = try f.aiFile(folder + "/pom.xml")
    try Data("<project/>".utf8).write(to: pom)
    try f.aiFile(folder + "/target/classes/Example.class")
    try ageFixtureData([f.home])
    var scope = CenterScope()
    scope.sweep.workspaces = [f.home.appendingPathComponent(folder)]
    let rows = try await f.center().scan(scope: scope).items
    #expect(Set(rows.map(\.source)) == [.ai, .development])
    #expect(rows.allSatisfy { $0.safety == .protected })
    #expect(rows.compactMap(\.bytes).count == 1)
}

@Test func centerGroupMovesAndRelatedActivity() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let root = ".local/share/opencode/storage"
    try f.aiFile(root + "/session/project/ses_example.json")
    let message = try f.aiFile(root + "/message/ses_example/msg_example.json")
    try f.aiFile(root + "/part/msg_example/prt_example.json")
    try ageFixtureData([f.home])
    var scope = CenterScope()
    scope.includeAIHistory = true
    let busy = f.center { SweepActivity(openPaths: [message.path]) }
    #expect(try await busy.scan(scope: scope).items.first?.state == .running)
    let engine = f.center()
    let row = try #require(try await engine.scan(scope: scope).items.first)
    #expect(row.relatedURLs.count == 2 && row.safety == .review)
    let report = await engine.move(ids: [row.id], reviewed: [row.id])
    #expect(report.moved.first?.relatedMoves.count == 2, "\(report.failures)")
}

@Test func centerPartialFailureAndBundleActivity() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.cache(larkPath)
    try f.cache(chromePath)
    let cache = try f.cache()
    let engine = f.center()
    let rows = try await engine.scan(scope: .init()).items
    try Data("changed".utf8).write(to: cache.appendingPathComponent("payload"))
    let report = await engine.move(ids: Set(rows.map(\.id)), reviewed: Set(rows.filter { !$0.recommended }.map(\.id)),
                                   runningBundleIDs: ["com.larksuite.larkApp"])
    #expect(report.moved.count == 1 && report.failures.count == 2)
    #expect(report.moved.first?.originalURL.path.hasSuffix(chromePath) == true)
}

@Test func centerConcurrentMoveHasOneWinner() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.cache()
    let engine = f.center()
    let item = try #require(try await engine.scan(scope: .init()).items.first)
    async let a = engine.move(ids: [item.id], reviewed: [])
    async let b = engine.move(ids: [item.id], reviewed: [])
    let reports = await [a, b]
    #expect(reports.flatMap(\.moved).count == 1)
    #expect(reports.flatMap(\.failures).count == 1)
}

@Test func centerCancelledScanRevokesPreview() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.cache()
    let engine = f.center()
    let item = try #require(try await engine.scan(scope: .init()).items.first)
    let task = Task {
        try await engine.scan(scope: .init()) { _ in withUnsafeCurrentTask { $0?.cancel() } }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(await engine.move(ids: [item.id], reviewed: []).moved.isEmpty)
}

@Test func centerManualWorktreeRecovery() async throws {
    let value = try WorktreeFixture()
    defer { try? value.fixture.dispose() }
    var scope = CenterScope()
    scope.manualWorktreeReview = true
    let engine = value.fixture.center()
    let row = try #require(try await engine.scan(scope: scope).items.first)
    #expect(row.safety == .review && row.relatedURLs.count == 1)
    let report = await engine.move(ids: [row.id], reviewed: [row.id])
    #expect(report.recoveryReferences.count == 1)
    #expect(report.moved.first?.relatedMoves.count == 1, "\(report.failures)")
}

@Test func centerRetainedDeviceExcludesOnlyItsCache() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let base = ".android/avd/Test.avd"
    let config = try f.aiFile(base + "/config.ini")
    try Data("AvdId=Test\nimage.sysdir.1=system-images/android-35/default/arm64-v8a/".utf8).write(to: config)
    try f.aiFile(base + "/userdata.img")
    let cache = try f.aiFile(base + "/cache.img")
    var data = Data(repeating: 0, count: 8192)
    data[1080] = 0x53
    data[1081] = 0xef
    data[1082] = 1
    data.replaceSubrange(1144..<1149, with: "cache".utf8)
    try data.write(to: cache)
    try ageFixtureData([f.home])
    var scope = CenterScope()
    scope.sweep.androidDevices = true
    let rows = try await f.center().scan(scope: scope).items
    #expect(rows.count == 2)
    #expect(rows.first { $0.selectable }?.safety == .review)
    #expect(rows.compactMap(\.bytes).reduce(0, +) == retainedSize(cache.deletingLastPathComponent(), excluding: []))
}

@Test(arguments: ["open", "git", "changed", "link", "lock", "activityFailure"])
func centerLastActivityRecheck(_ mode: String) async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let cache = try f.cache()
    let file = cache.appendingPathComponent("payload")
    let trigger = f.home.appendingPathComponent("trigger")
    let engine = f.center {
        if FileManager.default.fileExists(atPath: trigger.path) {
            switch mode {
            case "open": return .init(openPaths: [file.path])
            case "git": try Data().write(to: cache.deletingLastPathComponent().appendingPathComponent(".git"))
            case "link": try FileManager.default.linkItem(at: file, to: f.home.appendingPathComponent("copy"))
            case "changed": try Data(repeating: 7, count: 4096).write(to: file)
            case "lock": try Data().write(to: cache.appendingPathComponent("active.lock"))
            default: throw CleanupError.refused("查詢失敗")
            }
        }
        return .init()
    }
    let row = try #require(try await engine.scan(scope: .init()).items.first)
    #expect(row.selectable)
    try Data().write(to: trigger)
    let report = await engine.move(ids: [row.id], reviewed: [])
    #expect(report.moved.isEmpty && report.failures.count == 1)
    #expect(FileManager.default.fileExists(atPath: file.path))
}

@Test func centerRelatedChangeBetweenMovesRollsBackPrimary() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let base = ".local/share/opencode/storage"
    let session = try f.aiFile(base + "/session/project/ses_demo.json")
    let message = try f.aiFile(base + "/message/ses_demo/msg_demo.json")
    try ageFixtureData([f.home])
    let engine = CenterEngine(home: f.home, activity: { .init() }, trashOperation: { url in
        let dest = try f.moveToFixture(url)
        try Data("changed".utf8).write(to: message)
        return dest
    })
    var scope = CenterScope()
    scope.includeAIHistory = true
    let row = try #require(try await engine.scan(scope: scope).items.first)
    #expect(row.selectable)
    let result = await engine.move(ids: [row.id], reviewed: [row.id])
    #expect(result.moved.isEmpty && result.failures.count == 1)
    #expect(FileManager.default.fileExists(atPath: session.path))
    #expect(try Data(contentsOf: message) == Data("changed".utf8))
}

@Test func centerWorkspaceModulesRequireReview() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    for (name, body) in [
        ("package.json", #"{"name":"sample","dependencies":{"tool":"1.0.0"}}"#),
        ("package-lock.json", #"{"lockfileVersion":3,"packages":{"":{"dependencies":{"tool":"1.0.0"}},"node_modules/tool":{"version":"1.0.0"}}}"#),
        ("node_modules/tool/package.json", #"{"name":"tool","version":"1.0.0"}"#)
    ] {
        let url = try f.aiFile("work/" + name)
        try Data(body.utf8).write(to: url)
    }
    try ageFixtureData([f.home])
    var scope = CenterScope()
    scope.sweep.workspaces = [f.home.appendingPathComponent("work")]
    let engine = f.center()
    let row = try #require(try await engine.scan(scope: scope).items.first)
    #expect(row.tier == .advanced && row.safety == .review)
    #expect(await engine.move(ids: [row.id], reviewed: []).moved.isEmpty)
}

@Test func centerAliasesAndRunningToolsProtectTargets() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let original = try f.cache()
    let link = f.home.appendingPathComponent("Library/Caches/linked")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
    try f.cache("Library/Caches/Codex/Cache")
    try f.cache(larkPath)
    let engine = f.center()
    let rows = try await engine.scan(scope: .init(), runningBundleIDs: ["com.larksuite.larkApp", "com.openai.codex"]).items
    #expect(rows.allSatisfy { !$0.selectable })
    #expect(rows.filter { $0.state == .running }.count == 2)
    #expect(rows.contains { $0.url.standardizedFileURL.path == original.standardizedFileURL.path && !$0.selectable })
}

@Test func centerLarkUpdateRevalidatedAfterPreview() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let root = "Library/Application Support/LarkInternational/update/"
    let plist = try f.aiFile("Applications/LarkSuite.app/Contents/Info.plist")
    try Data(#"{ CFBundleIdentifier = "com.larksuite.larkApp"; CFBundleShortVersionString = "7.12.0"; }"#.utf8).write(to: plist)
    let zip = try f.aiFile(root + "update.noindex/LarkSuite-7.9.0.zip")
    let payload = "UEsDBBQAAAAAABS+kV3uQOUFBwAAAAcAAAAhAAAATGFya1N1aXRlLmFwcC9Db250ZW50cy9JbmZvLnBsaXN0Zml4dHVyZVBLAQIUAxQAAAAAABS+kV3uQOUFBwAAAAcAAAAhAAAAAAAAAAAAAACAAQAAAABMYXJrU3VpdGUuYXBwL0NvbnRlbnRzL0luZm8ucGxpc3RQSwUGAAAAAAEAAQBPAAAARgAAAAAA"
    try Data(base64Encoded: payload)!.write(to: zip)
    try ageFixtureData([f.home])
    let engine = f.center()
    let row = try #require(try await engine.scan(scope: .init()).items.first)
    #expect(row.safety == .review && row.source == .application)
    try f.aiFile(root + "update.task")
    let report = await engine.move(ids: [row.id], reviewed: [row.id])
    #expect(report.moved.isEmpty && report.failures.count == 1)
    #expect(FileManager.default.fileExists(atPath: zip.path))
}

@Test func centerNewScanSupersedesLateCompletion() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.aiFile(historyPath)
    let engine = f.center()
    let (events, signal) = AsyncStream<Void>.makeStream()
    let gate = DispatchSemaphore(value: 0)
    let first = Task.detached {
        try await engine.scan(scope: .init()) { _ in
            signal.yield()
            signal.finish()
            _ = gate.wait(timeout: .now() + 5)
        }
    }
    for await _ in events { break }
    var scope = CenterScope()
    scope.includeAIHistory = true
    let latest = try await engine.scan(scope: scope)
    gate.signal()
    await #expect(throws: CancellationError.self) { try await first.value }
    let row = try #require(latest.items.first)
    #expect(await engine.move(ids: [row.id], reviewed: [row.id]).moved.count == 1)
}
