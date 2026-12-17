import Foundation
import Testing
@testable import NookSweepCore

private final class RaceCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }

    var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

@Test func layeredDeepProtectedInsertionAfterInspectionMustBlockMove() async throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent("daybreak-layered-" + UUID().uuidString)
    defer { try? fm.removeItem(at: home) }

    let root = home.appendingPathComponent("Library/Caches/Google/Chrome/Default/Code Cache")
    let deep = root.appendingPathComponent("level1/level2")
    try fm.createDirectory(at: deep, withIntermediateDirectories: true)
    let payload = deep.appendingPathComponent("payload.bin")
    try Data("cache".utf8).write(to: payload)

    let old = Date().addingTimeInterval(-40 * 86400)
    for url in [payload, deep, deep.deletingLastPathComponent(), root] {
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
    }

    let protected = deep.appendingPathComponent("session.sqlite")
    let trash = home.appendingPathComponent("isolated-trash")
    let calls = RaceCounter()
    let engine = LayeredEngine(home: home, activity: {
        if calls.next() == 3 {
            try Data("personal-data".utf8).write(to: protected)
        }
        return .init()
    }, trashOperation: { url in
        try FileManager.default.moveItem(at: url, to: trash)
        return trash
    })

    let preview = try await engine.preview(scope: .init())
    let item = try #require(preview.items.first(where: { $0.isEligible }))
    let report = await engine.move(ids: [item.id], confirmedReview: false)

    #expect(calls.current == 3)
    #expect(report.moved.isEmpty, "post-inspection protected insertion was accepted and moved")
    #expect(fm.fileExists(atPath: protected.path))
    #expect(!fm.fileExists(atPath: trash.appendingPathComponent("level1/level2/session.sqlite").path))
}

@Test(arguments: ["rewrite", "mode", "replacement", "link", "addition", "deletion"])
func layeredDeepChangesAfterInspection(_ mutation: String) async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let fm = FileManager.default
    let root = f.home.appendingPathComponent("Library/Caches/Google/Chrome/Default/Cache")
    let deep = try f.cache("Library/Caches/Google/Chrome/Default/Cache/level1/level2")
    let file = deep.appendingPathComponent("payload")
    let old = Date().addingTimeInterval(-40 * 86400)
    for url in [file, deep, deep.deletingLastPathComponent(), root] {
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
    }
    let calls = RaceCounter()
    let engine = LayeredEngine(home: f.home, activity: {
        if calls.next() == 3 {
            switch mutation {
            case "rewrite":
                try Data(repeating: 66, count: 4096).write(to: file)
                try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
            case "mode":
                let prior = try applicationStat(file).st_mode & 0o777
                try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: prior ^ 0o100)], ofItemAtPath: file.path)
                #expect(try applicationStat(file).st_mode & 0o777 != prior)
            case "replacement":
                try Data(repeating: 65, count: 4096).write(to: file, options: .atomic)
                try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
            case "link":
                try FileManager.default.createSymbolicLink(at: deep.appendingPathComponent("link"), withDestinationURL: f.home)
            case "addition": try Data("more".utf8).write(to: deep.appendingPathComponent("extra.bin"))
            default: try FileManager.default.moveItem(at: file, to: f.home.appendingPathComponent("saved"))
            }
        }
        return .init()
    }, trashOperation: { $0 })
    let preview = try await engine.preview(scope: .init())
    let item = try #require(preview.items.first { $0.isEligible })
    let report = await engine.move(ids: [item.id], confirmedReview: false)
    #expect(calls.current == 3)
    #expect(report.moved.isEmpty && report.failures.count == 1)
}

@Test func layeredMixedMavenKeepsResourcesAndTrackedClasses() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let fm = FileManager.default
    let work = f.home.appendingPathComponent("work")
    let classes = work.appendingPathComponent("target/classes")
    let old = Date().addingTimeInterval(-40 * 86400)
    let binary = Data([0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 61, 0, 4, 0, 0])
    let safe = ["App.class", "pkg/Main.class", "mixed/Other.class"]
    let preserve = ["application.properties", "Fake.class", "Manual.java", "mixed/script", "mixed/config.yml"]
    for path in safe + preserve + ["Tracked.class"] {
        let file = classes.appendingPathComponent(path)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (preserve.contains(path) ? Data("keep this file".utf8) : binary).write(to: file)
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
    }
    for dir in [classes.appendingPathComponent("pkg"), classes.appendingPathComponent("mixed"), classes] {
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: dir.path)
    }
    try Data("<project/>".utf8).write(to: work.appendingPathComponent("pom.xml"))
    try WorktreeFixture.git(["init"], at: work)
    try WorktreeFixture.git(["add", "target/classes/Tracked.class"], at: work)
    var scope = SweepScope()
    scope.workspaces = [work]
    let engine = LayeredEngine(home: f.home, activity: { .init() }, trashOperation: { url in
        let dest = f.home.appendingPathComponent(UUID().uuidString)
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
    })
    let items = try await engine.preview(scope: scope).items
    let eligible = items.filter(\.isEligible)
    #expect(!sweepOverlap(items.map(\.url)))
    #expect(eligible.count == 3)
    let report = await engine.move(ids: Set(eligible.map(\.id)), confirmedReview: false)
    #expect(report.moved.count == 3)
    for path in safe { #expect(!fm.fileExists(atPath: classes.appendingPathComponent(path).path)) }
    for path in preserve + ["Tracked.class"] {
        #expect(fm.fileExists(atPath: classes.appendingPathComponent(path).path))
    }
}

@Test func layeredLateUpdateTaskStopsMove() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let fm = FileManager.default
    let update = f.home.appendingPathComponent("Library/Application Support/LarkInternational/update")
    let archive = update.appendingPathComponent("update.noindex/LarkSuite-7.9.0.zip")
    let info = f.home.appendingPathComponent("Applications/LarkSuite.app/Contents/Info.plist")
    try fm.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(#"{ CFBundleIdentifier = "com.larksuite.larkApp"; CFBundleShortVersionString = "7.12.0"; }"#.utf8).write(to: info)
    let data = try #require(Data(base64Encoded: "UEsDBBQAAAAAABS+kV3uQOUFBwAAAAcAAAAhAAAATGFya1N1aXRlLmFwcC9Db250ZW50cy9JbmZvLnBsaXN0Zml4dHVyZVBLAQIUAxQAAAAAABS+kV3uQOUFBwAAAAcAAAAhAAAAAAAAAAAAAACAAQAAAABMYXJrU3VpdGUuYXBwL0NvbnRlbnRzL0luZm8ucGxpc3RQSwUGAAAAAAEAAQBPAAAARgAAAAAA"))
    try data.write(to: archive)
    try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -40 * 86400)], ofItemAtPath: archive.path)
    let calls = RaceCounter()
    let engine = LayeredEngine(home: f.home, activity: {
        if calls.next() == 3 { try Data("pending".utf8).write(to: update.appendingPathComponent("update.task")) }
        return .init()
    }, trashOperation: { $0 })
    let preview = try await engine.preview(scope: .init())
    let item = try #require(preview.items.first { $0.isEligible })
    let report = await engine.move(ids: [item.id], confirmedReview: false)
    #expect(calls.current == 3)
    #expect(report.moved.isEmpty)
    #expect(report.failures.first?.contains("更新任務") == true)
}

@Test func layeredLateGitRefChangeStopsMove() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let work = f.home.appendingPathComponent("work")
    let classes = work.appendingPathComponent("target/classes")
    try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
    try Data("<project/>".utf8).write(to: work.appendingPathComponent("pom.xml"))
    let file = classes.appendingPathComponent("Example.class")
    try Data([0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 61, 0, 4]).write(to: file)
    for path in [file, classes] {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -40 * 86400)],
                                              ofItemAtPath: path.path)
    }
    try WorktreeFixture.git(["init", "-b", "main"], at: work)
    try WorktreeFixture.git(["add", "."], at: work)
    try WorktreeFixture.git(["commit", "--no-gpg-sign", "-m", "tracked"], at: work)
    let ref = work.appendingPathComponent(".git/refs/heads/main")
    let tracked = try Data(contentsOf: ref)
    try WorktreeFixture.git(["rm", "--cached", "target/classes/Example.class"], at: work)
    try WorktreeFixture.git(["commit", "--no-gpg-sign", "-m", "untracked"], at: work)
    let calls = RaceCounter()
    let engine = LayeredEngine(home: f.home, activity: {
        if calls.next() == 3 { try tracked.write(to: ref) }
        return .init()
    }, trashOperation: { $0 })
    var scope = SweepScope()
    scope.workspaces = [work]
    let preview = try await engine.preview(scope: scope)
    let item = try #require(preview.items.first { $0.isEligible })
    let report = await engine.move(ids: [item.id], confirmedReview: false)
    #expect(calls.current == 3)
    #expect(report.moved.isEmpty && report.failures.count == 1)
}
