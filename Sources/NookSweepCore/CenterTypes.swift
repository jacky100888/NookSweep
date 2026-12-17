import Foundation

public enum CenterSource: String, CaseIterable, Sendable {
    case application = "應用程式規則"
    case development = "開發與建置"
    case ai = "AI 工具"
    case release = "發佈與模擬器"
    case index = "索引管理（唯讀）"
}

public enum CenterSafety: String, CaseIterable, Sendable {
    case safe = "可回收"
    case review = "需覆核"
    case protected = "受保護"
}

public struct CenterScope: Equatable, Sendable {
    public var sweep = SweepScope()
    public var includeAIHistory = false
    public var manualWorktreeReview = false
    public init() {}
}

/// Display snapshot only. Only CenterEngine can resolve the ID into a move operation.
public struct CenterItem: Identifiable, Sendable {
    public let id: UUID
    public let source: CenterSource
    public let safety: CenterSafety
    public let title: String
    public let detail: String
    public let url: URL
    public let relatedURLs: [URL]
    public let bytes: Int64?
    public let modified: Date?
    public let fileCount: Int?
    public let state: ItemState
    public let category: CleanupCategory?
    public let tier: SweepTier?
    public let aiMetadata: AIItemMetadata?
    public var selectable: Bool {
        source != .index && safety != .protected && state == .eligible && (bytes ?? 0) > 0
    }
    public var recommended: Bool { selectable && safety == .safe }
}

public struct CenterPreview: Sendable {
    public let items: [CenterItem]
    public let warnings: [String]
    public let inspectedCount: Int
}

public protocol CenterCleaning: Actor {
    func scan(scope: CenterScope, runningBundleIDs: Set<String>, runningAITools: Set<String>,
              progress: @Sendable (ScanProgress) -> Void) async throws -> CenterPreview
    func move(ids: Set<UUID>, reviewed: Set<UUID>, runningBundleIDs: Set<String>,
              runningAITools: Set<String>) async -> CleanupReport
}
