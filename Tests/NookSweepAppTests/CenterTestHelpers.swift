import Foundation
import Testing
@testable import NookSweep
@testable import NookSweepCore

let centerReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)
let centerDay: TimeInterval = 86_400

final class CenterSyncFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func signal() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var isSignaled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func waitUntilSignaled(timeout: TimeInterval = 5) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !isSignaled && Date() < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(isSignaled, "等待同步訊號逾時")
    }
}

struct FakeCenterScanCall: Sendable {
    let scope: CenterScope
    let runningBundleIDs: Set<String>
    let runningAITools: Set<String>
}

struct FakeCenterMoveCall: Sendable {
    let ids: Set<UUID>
    let reviewed: Set<UUID>
    let runningBundleIDs: Set<String>
    let runningAITools: Set<String>
}

actor FakeCenterEngine: CenterCleaning {
    var scanHandler: (@Sendable (CenterScope, Set<String>, Set<String>, @Sendable (ScanProgress) -> Void) async throws -> CenterPreview)?
    var moveHandler: (@Sendable (Set<UUID>, Set<UUID>, Set<String>, Set<String>) async -> CleanupReport)?

    private(set) var scanCalls: [FakeCenterScanCall] = []
    private(set) var moveCalls: [FakeCenterMoveCall] = []

    func setScanHandler(
        _ handler: @escaping @Sendable (CenterScope, Set<String>, Set<String>, @Sendable (ScanProgress) -> Void) async throws -> CenterPreview
    ) {
        scanHandler = handler
    }

    func setMoveHandler(
        _ handler: @escaping @Sendable (Set<UUID>, Set<UUID>, Set<String>, Set<String>) async -> CleanupReport
    ) {
        moveHandler = handler
    }

    func scan(
        scope: CenterScope,
        runningBundleIDs: Set<String>,
        runningAITools: Set<String>,
        progress: @Sendable (ScanProgress) -> Void
    ) async throws -> CenterPreview {
        scanCalls.append(FakeCenterScanCall(
            scope: scope,
            runningBundleIDs: runningBundleIDs,
            runningAITools: runningAITools
        ))
        if let scanHandler {
            return try await scanHandler(scope, runningBundleIDs, runningAITools, progress)
        }
        return CenterPreview(items: [], warnings: [], inspectedCount: 0)
    }

    func move(
        ids: Set<UUID>,
        reviewed: Set<UUID>,
        runningBundleIDs: Set<String>,
        runningAITools: Set<String>
    ) async -> CleanupReport {
        moveCalls.append(FakeCenterMoveCall(
            ids: ids,
            reviewed: reviewed,
            runningBundleIDs: runningBundleIDs,
            runningAITools: runningAITools
        ))
        if let moveHandler {
            return await moveHandler(ids, reviewed, runningBundleIDs, runningAITools)
        }
        return CleanupReport(moved: [], failures: [])
    }
}

func makeCenterItem(
    id: UUID = UUID(),
    source: CenterSource = .development,
    safety: CenterSafety = .safe,
    title: String,
    detail: String = "",
    path: String,
    relatedURLs: [URL] = [],
    bytes: Int64? = 4_096,
    modified: Date? = centerReferenceDate.addingTimeInterval(-45 * centerDay),
    fileCount: Int? = 10,
    state: ItemState = .eligible,
    category: CleanupCategory? = nil,
    tier: SweepTier? = nil,
    aiMetadata: AIItemMetadata? = nil
) -> CenterItem {
    CenterItem(
        id: id,
        source: source,
        safety: safety,
        title: title,
        detail: detail,
        url: URL(fileURLWithPath: path),
        relatedURLs: relatedURLs,
        bytes: bytes,
        modified: modified,
        fileCount: fileCount,
        state: state,
        category: category,
        tier: tier,
        aiMetadata: aiMetadata
    )
}

@MainActor
func makeTestCenterModel(
    engine: FakeCenterEngine = FakeCenterEngine(),
    runningBundleIDs: Set<String> = [],
    runningAITools: Set<String> = [],
    now: @escaping @Sendable () -> Date = { centerReferenceDate }
) -> CenterModel {
    CenterModel(
        engine: engine,
        runningBundleIDsProvider: { runningBundleIDs },
        runningAIToolsProvider: { _ in runningAITools },
        now: now
    )
}

@MainActor
func awaitCenterIdle(_ model: CenterModel, timeout: TimeInterval = 30) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while model.busy && Date() < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(!model.busy, "清理中心模型未於時限內完成操作")
}
