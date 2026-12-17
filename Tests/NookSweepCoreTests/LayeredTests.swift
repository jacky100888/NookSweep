import Foundation
import Testing
@testable import NookSweepCore

private extension Fixture {
    func path(_ relative: String) -> URL { home.appendingPathComponent(relative) }

    @discardableResult
    func write(_ relative: String, _ value: String = "payload", days: Int = 40) throws -> URL {
        let url = path(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(value.utf8).write(to: url)
        try age(url, days: days)
        return url
    }

    func age(_ url: URL, days: Int = 40) throws {
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-Double(days) * 86400)],
                                              ofItemAtPath: url.path)
    }

    var layered: LayeredEngine {
        LayeredEngine(home: home, activity: { .init() }, trashOperation: { url in
            let destination = home.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        })
    }

    var scope: SweepScope {
        var result = SweepScope()
        result.workspaces = [path("work"), path("work/app")]
        return result
    }

    func archive(_ path: String, _ base64: String) throws {
        let url = try write(path)
        try Data(base64Encoded: base64)!.write(to: url)
        try age(url)
    }

    func package() throws {
        try write("work/app/package.json", #"{"name":"sample","dependencies":{"tool":"1.0.0"}}"#)
        try write("work/app/package-lock.json", """
        {"lockfileVersion":3,"packages":{"":{"dependencies":{"tool":"1.0.0"}},"node_modules/tool":{"version":"1.0.0"}}}
        """)
        try write("work/app/node_modules/tool/package.json", #"{"name":"tool","version":"1.0.0"}"#)
        try age(path("work/app/node_modules/tool"))
        try age(path("work/app/node_modules"))
    }
}

private let chrome = "Library/Caches/Google/Chrome/Default/Code Cache"

@Test func layeredLegacyBypass() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let old = CleanupEngine(home: f.home, activity: { [] }, trashOperation: { $0 })
    for path in ["Library/Caches/Google", "Library/Caches/JetBrains", "Library/Caches/com.larksuite.larkApp.helper",
                 "Library/Caches/LarkInternational", ".gradle/caches/8.7", ".npm/_cacache/content-v2",
                 ".cache/pip/http-v2", "Library/Developer/Xcode/DerivedData/Test"] {
        let url = try f.cache(path)
        let forged = CleanupItem(url: url, category: path.hasPrefix("Library/Caches/") ? .caches : .developer,
            bytes: 4096, fileCount: 1, modified: .distantPast, state: .eligible, fingerprint: try measure(url).fingerprint)
        #expect(await old.trash([forged]).moved.isEmpty)
    }
    #expect(try await old.scan().items.allSatisfy { !$0.isEligible })
}

@Test func layeredSelectionsExpireAndReviewIsSeparate() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.cache(chrome)
    try f.write("work/app/build.gradle")
    try f.archive("work/app/build/outputs/apk/release/app-release.apk",
                  "UEsDBBQAAAAAABS+kV3uQOUFBwAAAAcAAAATAAAAQW5kcm9pZE1hbmlmZXN0LnhtbGZpeHR1cmVQSwECFAMUAAAAAAAUvpFd7kDlBQcAAAAHAAAAEwAAAAAAAAAAAAAAgAEAAAAAQW5kcm9pZE1hbmlmZXN0LnhtbFBLBQYAAAAAAQABAEEAAAA4AAAAAAA=")
    var scope = f.scope
    let engine = f.layered
    let first = try await engine.preview(scope: scope)
    #expect(first.items.filter(\.isEligible).count == 1)
    scope.releaseProjects = [f.path("work/app")]
    let second = try await engine.preview(scope: scope)
    #expect(second.items.filter(\.isEligible).count == 2)
    #expect(await engine.move(ids: Set(first.items.map(\.id)), confirmedReview: true).moved.isEmpty)
    for mode in 0...3 {
        let items = try await engine.preview(scope: scope).items.filter(\.isEligible)
        let review = try #require(items.first { $0.tier == .review })
        #expect(!review.recommended)
        var ids: Set<UUID> = [review.id]
        if mode == 0 { ids.insert(UUID()) }
        if mode == 1 { ids.formUnion(items.map(\.id)) }
        let report = await engine.move(ids: ids, confirmedReview: mode != 2)
        #expect(report.moved.count == (mode == 3 ? 1 : 0))
        #expect(await engine.move(ids: ids, confirmedReview: true).moved.isEmpty)
    }
}

@Test func layeredGitAndMaven() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.write("work/app/pom.xml", "<project/>")
    try f.write("work/app/target/build.sh")
    try f.write("work/app/target/benchmark.jar")
    try f.write("work/app/target/tracked.jar")
    try f.cache("work/app/target/classes")
    let project = f.path("work/app")
    try WorktreeFixture.git(["init"], at: project)
    try WorktreeFixture.git(["add", "target/tracked.jar"], at: project)
    try WorktreeFixture.git(["config", "core.fsmonitor", "touch executed"], at: project)
    let engine = f.layered
    let items = try await engine.preview(scope: f.scope).items.filter(\.isEligible)
    #expect(items.map(\.url.lastPathComponent) == ["classes"])
    try WorktreeFixture.git(["add", "target/classes"], at: project)
    #expect(await engine.move(ids: Set(items.map(\.id)), confirmedReview: false).moved.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: project.appendingPathComponent("executed").path))
}

@Test func layeredModulesLockAndData() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.package()
    let engine = f.layered
    let first = try await engine.preview(scope: f.scope).items.filter(\.isEligible)
    #expect(first.map(\.tier) == [.advanced])
    try f.write("work/app/package-lock.json", "{}")
    #expect(await engine.move(ids: Set(first.map(\.id)), confirmedReview: false).moved.isEmpty)
    #expect(try await engine.preview(scope: f.scope).items.allSatisfy { !$0.isEligible })
    try f.package()
    try f.write("work/app/node_modules/tool/PG_VERSION")
    try f.age(f.path("work/app/node_modules/tool"))
    #expect(try await engine.preview(scope: f.scope).items.allSatisfy { !$0.isEligible })
}

@Test func layeredCancellationAndLinks() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let cache = try f.cache(chrome)
    let engine = f.layered
    let first = try await engine.preview(scope: SweepScope())
    let task = Task {
        try await engine.preview(scope: SweepScope()) { _ in withUnsafeCurrentTask { $0?.cancel() } }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(await engine.move(ids: Set(first.items.map(\.id)), confirmedReview: false).moved.isEmpty)
    try FileManager.default.createSymbolicLink(at: cache.appendingPathComponent("link"), withDestinationURL: f.home)
    try f.age(cache)
    #expect(try await engine.preview(scope: SweepScope()).items.allSatisfy { !$0.isEligible })
}

@Test func layeredOverlapAndOpenFiles() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let root = try f.cache(chrome)
    #expect(sweepOverlap([root, root.appendingPathComponent("payload")]))
    #expect(sweepOverlap([root, root]))
    #expect(!sweepOverlap([root, f.path(chrome + "2")]))
    let signal = f.path("occupied")
    let engine = LayeredEngine(home: f.home, activity: {
        FileManager.default.fileExists(atPath: signal.path) ?
            SweepActivity(openPaths: [root.appendingPathComponent("payload").path]) : SweepActivity()
    }, trashOperation: { $0 })
    let first = try await engine.preview(scope: .init())
    let item = try #require(first.items.first { $0.isEligible })
    try f.write("occupied")
    #expect(await engine.move(ids: [item.id], confirmedReview: false).moved.isEmpty)
    #expect(try await engine.preview(scope: .init()).items.first?.state == .running)
    let failed = LayeredEngine(home: f.home, activity: { throw CleanupError.refused("測試") }, trashOperation: { $0 })
    #expect(try await failed.preview(scope: .init()).items.allSatisfy { !$0.isEligible })
    let running = LayeredEngine(home: f.home, activity: { .init(processes: ["Google Chrome Helper"]) },
                                trashOperation: { $0 })
    #expect(try await running.preview(scope: .init()).items.first?.state == .running)
}

@Test func layeredPriorityLayoutsAndReplacement() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let paths = [chrome, "Library/Caches/Google/Chrome/Profile 2/Cache",
                 "Library/Caches/JetBrains/IntelliJIdea2026.1/index",
                 "Library/Developer/Xcode/DerivedData/Demo-abcdefghijklmnopqrstuvwxyzab/Build",
                 ".gradle/caches/8.7/transforms", ".gradle/caches/transforms-3", ".npm/_cacache/content-v2",
                 "Library/Caches/pip/http-v2", ".cache/uv/simple-v12"]
    for path in paths { try f.cache(path) }
    try f.cache("Library/Caches/Google/Chrome/Other/Cache")
    try f.cache("Library/Caches/JetBrains/IntelliJIdea2026.1/config")
    try f.cache(".gradle/caches/8.7/modules")
    try f.cache(".npm/_cacache/index-v5", days: 5)
    let engine = f.layered
    let preview = try await engine.preview(scope: .init())
    let items = preview.items.filter(\.recommended)
    #expect(items.count == paths.count)
    #expect(preview.items.filter { $0.state == .recent }.count == 1)
    try FileManager.default.moveItem(at: f.path(chrome), to: f.path("old"))
    try f.cache(chrome)
    let report = await engine.move(ids: Set(items.map(\.id)), confirmedReview: false)
    #expect(report.moved.count == paths.count - 1)
    #expect(report.failures.count == 1)
    #expect(FileManager.default.fileExists(atPath: f.path(chrome).path))
}

@Test func layeredLarkBoundariesAndPending() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let support = "Library/Application Support/LarkInternational/"
    let logs = support + "sdk_storage/log/"
    try f.write(logs + "one.log")
    try f.write(logs + "nested/two.alaudalog")
    try f.write(logs + "recent.log", days: 15)
    try f.write(logs + "chat.db")
    try f.cache("Library/Caches/LarkInternational/aha/users/123/profile_main/Code Cache")
    try f.cache("Library/Caches/LarkInternational/iron/users/abc/profile_explorer/Cache")
    try f.cache("Library/Caches/LarkInternational/iron/users/abc/profile_main/Local Storage")
    try f.cache("Library/Caches/com.larksuite.larkApp.helper/fsCachedData")
    try f.write("Applications/LarkSuite.app/Contents/Info.plist",
                "{ CFBundleIdentifier = \"com.larksuite.larkApp\"; CFBundleShortVersionString = \"7.12.0\"; }")
    try f.archive(support + "update/update.noindex/LarkSuite-7.9.0.zip",
                  "UEsDBBQAAAAAABS+kV3uQOUFBwAAAAcAAAAhAAAATGFya1N1aXRlLmFwcC9Db250ZW50cy9JbmZvLnBsaXN0Zml4dHVyZVBLAQIUAxQAAAAAABS+kV3uQOUFBwAAAAcAAAAhAAAAAAAAAAAAAACAAQAAAABMYXJrU3VpdGUuYXBwL0NvbnRlbnRzL0luZm8ucGxpc3RQSwUGAAAAAAEAAQBPAAAARgAAAAAA")
    let engine = f.layered
    let items = try await engine.preview(scope: .init()).items.filter(\.isEligible)
    #expect(items.count == 6)
    #expect(items.allSatisfy { $0.tier == .lark && !$0.recommended })
    try f.write(support + "update/update.task")
    let report = await engine.move(ids: Set(items.map(\.id)), confirmedReview: false)
    #expect(report.moved.count == 5)
    #expect(report.failures.count == 1)
    #expect(try await engine.preview(scope: .init()).items.allSatisfy { !$0.isEligible })
}

@Test func layeredProtectedDevicesOptIn() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.cache(".android/avd/test.avd")
    try f.cache("Library/Developer/CoreSimulator/Devices/" + UUID().uuidString)
    try f.cache("Library/Developer/Xcode/Archives/2025-02-03/test.xcarchive")
    let engine = f.layered
    for mask in 0...7 {
        var scope = SweepScope()
        scope.androidDevices = mask & 1 != 0
        scope.iosDevices = mask & 2 != 0
        scope.archives = mask & 4 != 0
        let items = try await engine.preview(scope: scope).items
        #expect(items.count == mask.nonzeroBitCount)
        #expect(items.allSatisfy { !$0.isEligible && !$0.detail.isEmpty && $0.tier == .review })
    }
}

@Test func layeredSkipsNestedWorktreesAndBackups() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    var scope = SweepScope()
    scope.workspaces = [f.path("work")]
    for name in ["_wt", ".worktrees", "tmp", "backup", ".codegraph", "linked"] {
        try f.write("work/\(name)/project/pom.xml", "<project/>")
        try f.cache("work/\(name)/project/target/classes")
        scope.workspaces.append(f.path("work/\(name)/project"))
    }
    try f.write("work/linked/.git", "gitdir: nowhere")
    #expect(try await f.layered.preview(scope: scope).items.isEmpty)
}

@Test func layeredHeadTreeProtectsStagedDeletion() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.write("work/app/pom.xml", "<project/>")
    try f.write("work/app/target/tracked.jar")
    try f.cache("work/app/target/classes")
    let dir = f.path("work/app")
    try WorktreeFixture.git(["init"], at: dir)
    try WorktreeFixture.git(["add", "target/tracked.jar", "pom.xml"], at: dir)
    try WorktreeFixture.git(["commit", "--no-gpg-sign", "-m", "fixture"], at: dir)
    try WorktreeFixture.git(["rm", "--cached", "target/tracked.jar"], at: dir)
    let result = try await f.layered.preview(scope: f.scope)
    #expect(result.items.filter(\.isEligible).map(\.url.lastPathComponent) == ["classes"])
    #expect(result.items.contains { $0.url.lastPathComponent == "tracked.jar" && $0.detail.contains("Git") })
}

@Test func layeredBinLinksAreStrictlyLocal() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let modules = f.path("work/app/node_modules")
    let bin = modules.appendingPathComponent(".bin")
    let link = bin.appendingPathComponent("tool")
    try f.package()
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: false)
    try f.write("work/app/node_modules/tool/cli.js")
    try f.age(modules.appendingPathComponent("tool"))
    try f.age(modules)
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../tool/cli.js")
    try f.age(bin)
    let engine = f.layered
    let items = try await engine.preview(scope: f.scope).items.filter(\.isEligible)
    #expect(items.count == 1)
    try FileManager.default.removeItem(at: link)
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../../package.json")
    try f.age(bin)
    #expect(await engine.move(ids: Set(items.map(\.id)), confirmedReview: false).moved.isEmpty)
    #expect(try await engine.preview(scope: f.scope).items.allSatisfy { !$0.isEligible })
}

@Test func layeredReplacedAncestorAndChangedManifest() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.package()
    let engine = f.layered
    let old = try await engine.preview(scope: f.scope).items.filter(\.isEligible)
    try f.write("work/app/package.json", #"{"name":"other","dependencies":{"tool":"1.0.0"}}"#)
    #expect(await engine.move(ids: Set(old.map(\.id)), confirmedReview: false).moved.isEmpty)
    let current = try await engine.preview(scope: f.scope).items.filter(\.isEligible)
    #expect(current.count == 1)
    try FileManager.default.moveItem(at: f.path("work/app"), to: f.path("saved"))
    try FileManager.default.createSymbolicLink(at: f.path("work/app"), withDestinationURL: f.path("saved"))
    #expect(await engine.move(ids: Set(current.map(\.id)), confirmedReview: false).moved.isEmpty)
    #expect(try await engine.preview(scope: f.scope).items.allSatisfy { !$0.isEligible })
}

@Test func layeredGenericPreservesNestedSecrets() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let generic = CleanupEngine(home: f.home, activity: { [] }, trashOperation: { $0 })
    for file in [".git", ".codegraph", "release.p12", "session.sqlite", "backup.zip"] {
        let dir = try f.cache("Library/Caches/folder-" + UUID().uuidString)
        try f.write("Library/Caches/\(dir.lastPathComponent)/\(file)")
        try f.age(dir)
        let forged = CleanupItem(url: dir, category: .caches, bytes: 4096, fileCount: 1,
                                 modified: .distantPast, state: .eligible, fingerprint: try measure(dir).fingerprint)
        #expect(await generic.trash([forged]).moved.isEmpty)
    }
    #expect(try await generic.scan().items.allSatisfy { !$0.isEligible })
}

@Test func layeredMovesReinstallablePackageAndRefusesBrokenArchive() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.package()
    try f.write("work/app/build.gradle")
    try f.write("work/app/build/outputs/apk/release/invalid.apk", "PK\u{3}\u{4}bad")
    var scope = f.scope
    scope.releaseProjects = [f.path("work/app")]
    let engine = f.layered
    let result = try await engine.preview(scope: scope)
    #expect(result.items.filter(\.isEligible).map(\.tier) == [.advanced])
    let report = await engine.move(ids: Set(result.items.filter(\.isEligible).map(\.id)), confirmedReview: false)
    #expect(report.moved.count == 1)
    #expect(FileManager.default.fileExists(atPath: f.path("work/app/package-lock.json").path))
}

@Test func layeredReleaseProjectsStaySeparate() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    try f.write("work/app/build.gradle.kts")
    try f.write("work/app/nested/build.gradle.kts")
    try f.write("work/mobile/Example.xcodeproj/project.pbxproj")
    try f.archive("work/app/build/outputs/bundle/release/app.aab",
                  "UEsDBBQAAAAAAIK+kV3uQOUFBwAAAAcAAAAhAAAAYmFzZS9tYW5pZmVzdC9BbmRyb2lkTWFuaWZlc3QueG1sZml4dHVyZVBLAQIUAxQAAAAAAIK+kV3uQOUFBwAAAAcAAAAhAAAAAAAAAAAAAACAAQAAAABiYXNlL21hbmlmZXN0L0FuZHJvaWRNYW5pZmVzdC54bWxQSwUGAAAAAAEAAQBPAAAARgAAAAAA")
    try f.archive("work/app/nested/build/outputs/bundle/release/app.aab",
                  "UEsDBBQAAAAAAIK+kV3uQOUFBwAAAAcAAAAhAAAAYmFzZS9tYW5pZmVzdC9BbmRyb2lkTWFuaWZlc3QueG1sZml4dHVyZVBLAQIUAxQAAAAAAIK+kV3uQOUFBwAAAAcAAAAhAAAAAAAAAAAAAACAAQAAAABiYXNlL21hbmlmZXN0L0FuZHJvaWRNYW5pZmVzdC54bWxQSwUGAAAAAAEAAQBPAAAARgAAAAAA")
    try f.archive("work/mobile/build/ios/ipa/test.ipa",
                  "UEsDBBQAAAAAAIK+kV3uQOUFBwAAAAcAAAAdAAAAUGF5bG9hZC9TYW1wbGUuYXBwL0luZm8ucGxpc3RmaXh0dXJlUEsBAhQDFAAAAAAAgr6RXe5A5QUHAAAABwAAAB0AAAAAAAAAAAAAAIABAAAAAFBheWxvYWQvU2FtcGxlLmFwcC9JbmZvLnBsaXN0UEsFBgAAAAABAAEASwAAAEIAAAAAAA==")
    var scope = SweepScope()
    scope.releaseProjects = [f.path("work/app"), f.path("work/mobile")]
    let engine = f.layered
    let items = try await engine.preview(scope: scope).items.filter(\.isEligible)
    #expect(items.map(\.url.pathExtension).sorted() == ["aab", "ipa"])
    let result = await engine.move(ids: Set(items.map(\.id)), confirmedReview: true)
    #expect(result.moved.count == 2)
    #expect(FileManager.default.fileExists(atPath: f.path("work/app/nested/build/outputs/bundle/release/app.aab").path))
}
