import Foundation
import Testing
@testable import NookSweepCore

private func deviceClaim(_ path: String, _ safety: CenterSafety, related: [String] = [],
                         source: CenterSource = .release) -> CenterItem {
    CenterItem(id: UUID(), source: source, safety: safety, title: "fixture", detail: "fixture",
               url: URL(fileURLWithPath: path), relatedURLs: related.map { URL(fileURLWithPath: $0) },
               bytes: 4096, modified: nil, fileCount: 1,
               state: safety == .protected ? .blocked("保留") : .eligible,
               category: nil, tier: source == .release ? .review : nil, aiMetadata: nil)
}

private func orders(_ a: CenterItem, _ b: CenterItem, _ c: CenterItem) -> [[CenterItem]] {
    [[a, b, c], [a, c, b], [b, a, c], [b, c, a], [c, a, b], [c, b, a]]
}

@Test(arguments: ["related", "alias", "duplicate", "relatedAncestor", "relatedCache"])
func centerMergeDeviceMultipleClaims(_ mode: String) throws {
    let base = "/tmp/center-device-\(UUID())"
    let root = base + "/Café.avd"
    let device = deviceClaim(root, .protected)
    let cache = deviceClaim(root + "/cache.img", .review)
    let other: CenterItem
    switch mode {
    case "duplicate": other = deviceClaim(root, .protected)
    case "alias": other = deviceClaim(base + "/other", .safe, related: ["/private" + base + "/CAFE\u{301}.AVD"])
    case "relatedAncestor": other = deviceClaim(base + "-outside", .safe, related: [base])
    case "relatedCache": other = deviceClaim(base + "/other", .safe, related: [cache.url.path])
    default: other = deviceClaim(base + "/other", .safe, related: [root])
    }
    for rows in orders(device, other, cache) {
        let result = try CenterMerge.resolve(rows, exclusions: [device.id: [cache.url.standardizedFileURL.path]])
        let leaf = try #require(result.first { $0.id == cache.id })
        let order = rows.map { $0.url.lastPathComponent }
        #expect(!leaf.selectable && leaf.safety == .protected, "order=\(order)")
        #expect(result.allSatisfy { $0.safety == .protected })
        #expect(result.compactMap(\.bytes).reduce(0, +) <= 4096, "order=\(order)")
    }
}

@Test func centerMergeDeviceCoveredByProtectedAncestor() throws {
    let base = "/tmp/center-parent-\(UUID())"
    let ancestor = deviceClaim(base, .protected, source: .ai)
    let device = deviceClaim(base + "/devices/test.avd", .protected)
    let cache = deviceClaim(device.url.path + "/cache.img", .review)
    for rows in orders(ancestor, device, cache) {
        let result = try CenterMerge.resolve(rows, exclusions: [device.id: [cache.url.standardizedFileURL.path]])
        let leaf = try #require(result.first { $0.id == cache.id })
        #expect(!leaf.selectable && leaf.safety == .protected)
        #expect(result.first { $0.id == ancestor.id }?.bytes == 4096)
        #expect(result.compactMap(\.bytes).reduce(0, +) == 4096)
    }
}

@Test func centerMergeDeviceAllowsOnlySeparateExactLeaves() throws {
    let base = "/tmp/center-exact-\(UUID())"
    let device = deviceClaim(base, .protected)
    let a = deviceClaim(base + "/data/Library/Caches/com.apple.Metal", .review)
    let b = deviceClaim(base + "/data/Library/Caches/com.apple.dyld", .review)
    let exclusions = [device.id: Set([a.url.standardizedFileURL.path, b.url.standardizedFileURL.path])]
    for rows in orders(device, a, b) {
        let result = try CenterMerge.resolve(rows, exclusions: exclusions)
        #expect(Set(result.filter(\.selectable).map(\.id)) == [a.id, b.id])
        #expect(result.compactMap(\.bytes).reduce(0, +) == 3 * 4096)
    }
    let nested = deviceClaim(a.url.path + "/payload", .review)
    let foreign = deviceClaim(a.url.path, .safe, source: .development)
    let grouped = deviceClaim(a.url.path, .review, related: [base + "-external"])
    for wrong in [nested, foreign, grouped] {
        let result = try CenterMerge.resolve([device, wrong], exclusions: exclusions)
        #expect(result.allSatisfy { !$0.selectable })
    }
}

@Test func centerMergeDeviceConflictDiscoveredAfterCache() throws {
    let base = "/tmp/center-late-\(UUID())"
    let device = deviceClaim(base, .protected)
    let cache = deviceClaim(base + "/cache.img", .review)
    let other = deviceClaim(base + "/userdata.img", .protected)
    for rows in orders(device, cache, other) {
        let result = try CenterMerge.resolve(rows, exclusions: [device.id: [cache.url.standardizedFileURL.path]])
        #expect(result.allSatisfy { !$0.selectable })
        #expect(result.compactMap(\.bytes).reduce(0, +) <= 4096)
    }
}

@Test func centerMergeDeviceDisputedLeafRevokesOnlyItsDevice() throws {
    let base = "/tmp/center-siblings-\(UUID())"
    let device = deviceClaim(base, .protected)
    let first = deviceClaim(base + "/a", .review)
    let last = deviceClaim(base + "/z", .review)
    let secondDevice = deviceClaim(base + "-other", .protected)
    let clean = deviceClaim(secondDevice.url.path + "/a", .review)
    let exclusions = [device.id: Set([first.url.standardizedFileURL.path, last.url.standardizedFileURL.path]),
                      secondDevice.id: Set([clean.url.standardizedFileURL.path])]
    for conflict in [deviceClaim(last.url.path, .protected),
                     deviceClaim(last.url.path + "/nested", .protected),
                     deviceClaim(base + "-external", .review, related: [last.url.path])] {
        for input in orders(device, last, conflict) {
            let result = try CenterMerge.resolve([first, secondDevice, clean] + input, exclusions: exclusions)
            #expect(result.filter(\.selectable).map(\.id) == [clean.id])
            #expect(result.compactMap(\.bytes).reduce(0, +) == 3 * 4096)
        }
    }
}

@Test func centerMergeDeviceHonorsCancellation() async {
    let task = Task {
        let device = deviceClaim("/tmp/center-cancel-\(UUID())", .protected)
        let cache = deviceClaim(device.url.path + "/cache.img", .review)
        withUnsafeCurrentTask { $0?.cancel() }
        return try CenterMerge.resolve([device, cache], exclusions: [device.id: [cache.url.standardizedFileURL.path]])
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}
