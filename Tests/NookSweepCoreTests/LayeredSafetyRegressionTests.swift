import Foundation
import Testing
@testable import NookSweepCore

@Test func layeredUnrecognizedSourceIsNotARebuildableClass() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let dir = try f.cache("work/target/classes")
    let work = f.home.appendingPathComponent("work")
    try Data("<project/>".utf8).write(to: work.appendingPathComponent("pom.xml"))
    let source = dir.appendingPathComponent("Manual.java")
    try Data("class Manual {}".utf8).write(to: source)
    for u in [source, dir] {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -864000)], ofItemAtPath: u.path)
    }
    var scope = SweepScope()
    scope.workspaces = [work]
    let engine = LayeredEngine(home: f.home, activity: { .init() }, trashOperation: { $0 })
    let preview = try await engine.preview(scope: scope)
    #expect(preview.items.allSatisfy { !$0.isEligible })
}

@Test func layeredIncompatibleDependencyRangeMustBePreserved() async throws {
    let f = try Fixture()
    defer { try? f.dispose() }
    let work = f.home.appendingPathComponent("work")
    let modules = work.appendingPathComponent("node_modules")
    let tool = modules.appendingPathComponent("tool")
    try FileManager.default.createDirectory(at: tool, withIntermediateDirectories: true)
    try Data(#"{"dependencies":{"tool":"^1.2.0"}}"#.utf8).write(to: work.appendingPathComponent("package.json"))
    try Data(#"{"lockfileVersion":3,"packages":{"":{"dependencies":{"tool":"^1.2.0"}},"node_modules/tool":{"version":"2.0.0"}}}"#.utf8).write(to: work.appendingPathComponent("package-lock.json"))
    let metadata = tool.appendingPathComponent("package.json")
    try Data(#"{"name":"tool","version":"2.0.0"}"#.utf8).write(to: metadata)
    for u in [metadata, tool, modules] {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -864000)], ofItemAtPath: u.path)
    }
    var scope = SweepScope()
    scope.workspaces = [work]
    let engine = LayeredEngine(home: f.home, activity: { .init() }, trashOperation: { $0 })
    let preview = try await engine.preview(scope: scope)
    #expect(preview.items.allSatisfy { !$0.isEligible })
}
