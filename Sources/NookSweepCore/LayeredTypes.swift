import Foundation

public enum SweepTier: String, CaseIterable, Sendable {
    case priority = "優先清理"
    case advanced = "進階清理"
    case lark = "Lark"
    case review = "高風險覆核"
}

// Projects are opt-in. A workspace is never implicit consent to remove release assets.
public struct SweepScope: Equatable, Sendable {
    public var workspaces: [URL] = []
    public var releaseProjects: [URL] = []
    public var archives = false
    public var iosDevices = false
    public var androidDevices = false

    public init() {}
}

public struct SweepCandidate: Identifiable, Sendable {
    public let id: UUID
    public let url: URL
    public let title: String
    public let tier: SweepTier
    public let bytes: Int64?
    public let state: ItemState
    public let detail: String
    // Typed provenance for center routing. Only an explicitly measured device
    // remainder may coexist with its own, separately measured cache leaves.
    var kind: SweepKind?
    var measurement: Measurement?
    var excludedCaches: Set<String> = []
    public var isEligible: Bool { state == .eligible && (bytes ?? 0) > 0 }
    public var recommended: Bool { tier == .priority && isEligible }

    init(id: UUID = UUID(), url: URL, title: String, tier: SweepTier,
         bytes: Int64?, state: ItemState, detail: String = "") {
        self.id = id
        self.url = url
        self.title = title
        self.tier = tier
        self.bytes = bytes
        self.state = state
        self.detail = detail
    }
}

public struct SweepPreview: Sendable {
    public let items: [SweepCandidate]
    public let warnings: [String]

    public init(items: [SweepCandidate], warnings: [String] = []) {
        self.items = items
        self.warnings = warnings
    }
}

public protocol LayeredCleaning: Actor {
    func preview(scope: SweepScope, progress: @Sendable (ScanProgress) -> Void) throws -> SweepPreview
    // Only IDs issued by the most recent scan. A separate review is required for high risk.
    func move(ids: Set<UUID>, confirmedReview: Bool) -> CleanupReport
}
