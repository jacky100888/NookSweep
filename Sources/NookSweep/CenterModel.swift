import AppKit
import Foundation
import NookSweepCore
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case center = "清理中心"
    case status = "即時狀態"
    case applications = "軟體移除"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .center: "sparkles"
        case .status: "waveform.path.ecg"
        case .applications: "app.badge"
        }
    }
}

enum CenterReasonFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部原因"
    case reclaimable = "閒置達標可重建"
    case needsReview = "需逐項風險覆核"
    case running = "程序執行中保留"
    case recent = "近期使用保留"
    case protectedOrIndex = "受保護資料或索引"

    var id: Self { self }

    func matches(_ item: CenterItem) -> Bool {
        switch self {
        case .all:
            return true
        case .reclaimable:
            return item.safety == .safe && item.selectable
        case .needsReview:
            return item.safety == .review && item.selectable
        case .running:
            return item.state == .running
        case .recent:
            return item.state == .recent
        case .protectedOrIndex:
            return item.source == .index ||
                item.isBlocked ||
                (item.safety == .protected && item.state != .running && item.state != .recent)
        }
    }
}

enum CenterSortOption: String, CaseIterable, Identifiable, Sendable {
    case sizeDescending = "大小 ↓"
    case sizeAscending = "大小 ↑"
    case dateOldest = "最近修改 ↑"
    case dateNewest = "最近修改 ↓"
    case safety = "安全等級"

    var id: Self { self }

    var accessibilityDescription: String {
        switch self {
        case .sizeDescending: "大小由大到小"
        case .sizeAscending: "大小由小到大"
        case .dateOldest: "最近修改由舊到新"
        case .dateNewest: "最近修改由新到舊"
        case .safety: "依安全分級排序"
        }
    }
}

enum CenterAIKindFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部 AI 資料"
    case cache = "快取與暫存"
    case history = "對話與本機歷史"
    case oldVersion = "工具版本"
    case worktree = "工作副本"

    var id: Self { self }

    func matches(_ item: CenterItem) -> Bool {
        switch self {
        case .all:
            return true
        case .cache:
            return item.aiDataKind == .cache
        case .history:
            return item.isAIHistory
        case .oldVersion:
            return item.aiDataKind == .oldVersion
        case .worktree:
            return item.isAIWorktree
        }
    }
}

struct CenterMoveOutcome: Sendable {
    let requestedCount: Int
    let sources: [CenterSource]
    let estimatedMovedBytes: Int64
    let hasUnmeasuredItems: Bool
    let report: CleanupReport
    let completedAt: Date

    var movedCount: Int { report.moved.count }
    var movedToTrashBytes: Int64 { report.bytes }
    /// 移至系統垃圾桶本身不釋放磁碟空間，直到使用者手動清空垃圾桶。
    var actualFreedBytes: Int64 { 0 }
    var failureCount: Int { report.failures.count }
    var hasRelatedMoves: Bool { report.moved.contains { !$0.relatedMoves.isEmpty } }
    var hasRecoveryReferences: Bool { !report.recoveryReferences.isEmpty }
}

extension CenterItem {
    var isBlocked: Bool {
        if case .blocked = state { return true }
        return false
    }

    var isMeasurementAvailable: Bool {
        bytes != nil
    }

    var aiToolID: String? {
        if let id = aiMetadata?.toolID { return id }
        guard source == .ai else { return nil }
        let path = url.path.lowercased()
        if path.contains("codex") { return "codex" }
        if path.contains("claude") { return "claude" }
        if path.contains("gemini") { return "gemini" }
        if path.contains("chatgpt") { return "chatgpt" }
        if path.contains("cursor") { return "cursor" }
        if path.contains("opencode") { return "opencode" }
        return nil
    }

    var aiToolDisplayName: String? {
        guard let toolID = aiToolID else { return nil }
        switch toolID.lowercased() {
        case "codex": return "Codex"
        case "claude": return "Claude"
        case "gemini": return "Gemini"
        case "chatgpt": return "ChatGPT"
        case "cursor": return "Cursor"
        case "opencode": return "OpenCode"
        default: return toolID
        }
    }

    var aiDataKind: AIDataKind? {
        if let kind = aiMetadata?.kind { return kind }
        switch category {
        case .aiCaches: return .cache
        case .aiHistory: return .conversation
        case .aiVersions: return .oldVersion
        case .aiWorktrees: return .worktree
        default: return nil
        }
    }

    var isAIHistory: Bool {
        category == .aiHistory || aiMetadata?.kind == .conversation || aiMetadata?.kind == .localHistory
    }

    var isAIWorktree: Bool {
        category == .aiWorktrees || aiMetadata?.kind == .worktree
    }

    var isLark: Bool {
        tier == .lark
    }

    var isNodeModules: Bool {
        tier == .advanced && url.lastPathComponent == "node_modules"
    }

    var isHighRiskRelease: Bool {
        source == .release || tier == .review
    }

    var sourceBadgeLabel: String {
        switch source {
        case .application:
            return isLark ? "應用程式規則 · Lark" : source.rawValue
        case .development:
            return source.rawValue
        case .ai:
            if let tool = aiToolDisplayName {
                return "AI 工具 · \(tool)"
            }
            return source.rawValue
        case .release:
            return source.rawValue
        case .index:
            return "索引管理 · 只讀"
        }
    }

    var reasonSummary: String {
        if let reason = state.reason, !reason.isEmpty {
            return reason
        }
        if !detail.isEmpty {
            return detail
        }
        if let note = aiMetadata?.note, !note.isEmpty {
            return note
        }
        switch safety {
        case .safe:
            return "符合閒置條件，可由應用程式或工具重新建立"
        case .review:
            return "須確認路徑與風險後逐項覆核"
        case .protected:
            return source == .index ? "受保護開發索引，不自動清理" : "受保護項目，維持保留"
        }
    }

    var symbolName: String {
        if source == .index { return "shield.lefthalf.filled" }
        if let category { return category.symbol }
        return CenterTheme.symbol(for: source)
    }

    var safetySortRank: Int {
        switch safety {
        case .safe: 0
        case .review: 1
        case .protected: 2
        }
    }
}

@MainActor
final class CenterModel: ObservableObject {
    @Published var section: AppSection? = .center
    @Published private(set) var scope = CenterScope()
    @Published private(set) var preview: CenterPreview?
    @Published private(set) var scannedAt: Date?
    @Published private(set) var selectedIDs = Set<UUID>()
    @Published private(set) var reviewedIDs = Set<UUID>()
    @Published var confirmedSensitiveConsent = false
    @Published var focusedID: UUID?

    @Published var safetyFilter: CenterSafety? = nil
    @Published var sourceFilter: CenterSource? = nil
    @Published var reasonFilter: CenterReasonFilter = .all
    @Published var aiToolFilter: String? = nil
    @Published var aiKindFilter: CenterAIKindFilter = .all
    @Published var historyAgeDays: Int = 0
    @Published var groupAIByTool = false
    @Published var query = ""
    @Published var sortOption: CenterSortOption = .sizeDescending

    @Published private(set) var isScanning = false
    @Published private(set) var isMoving = false
    @Published private(set) var progressPath = ""
    @Published private(set) var inspectedCount = 0
    @Published private(set) var status = "尚未掃描 · 預設空選"
    @Published private(set) var errorMessage: String?
    @Published private(set) var disk: DiskInfo?
    @Published private(set) var lastOutcome: CenterMoveOutcome?

    @Published var showDetails = false
    @Published var showScopeSheet = false
    @Published var showWarnings = false
    @Published var showReviewSheet = false
    @Published var showReport = false
    @Published var showIndexGuide = false
    @Published var activeIndexGuideID: String = IndexGuideProfile.codeGraph.id
    @Published var indexGuideFocusedURL: URL?
    @Published var indexGuideCheckedSteps: [String: Set<Int>] = [:]

    private let engine: any CenterCleaning
    private let runningBundleIDsProvider: @Sendable () -> Set<String>
    private let runningAIToolsProvider: @Sendable (Set<String>) -> Set<String>
    private let now: @Sendable () -> Date
    private var operation: Task<Void, Never>?
    private var scanGeneration: UInt64 = 0

    init(
        engine: any CenterCleaning = CenterEngine(),
        runningBundleIDsProvider: (@Sendable () -> Set<String>)? = nil,
        runningAIToolsProvider: (@Sendable (Set<String>) -> Set<String>)? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.engine = engine
        self.runningBundleIDsProvider = runningBundleIDsProvider ?? {
            Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }
        self.runningAIToolsProvider = runningAIToolsProvider ?? { bundles in
            AIProcessActivity.runningToolIDs(bundleIdentifiers: bundles)
        }
        self.now = now
        refreshDisk()
    }

    deinit {
        operation?.cancel()
    }

    // MARK: - Basic Derived State

    var busy: Bool { isScanning || isMoving }
    var allItems: [CenterItem] { preview?.items ?? [] }
    var warnings: [String] { preview?.warnings ?? [] }
    var focusedItem: CenterItem? { allItems.first { $0.id == focusedID } }
    var detectedIndexItems: [CenterItem] { allItems.filter { $0.source == .index } }

    var configuredScopeCount: Int {
        scope.sweep.workspaces.count +
        scope.sweep.releaseProjects.count +
        (scope.sweep.archives ? 1 : 0) +
        (scope.sweep.iosDevices ? 1 : 0) +
        (scope.sweep.androidDevices ? 1 : 0) +
        (scope.includeAIHistory ? 1 : 0) +
        (scope.manualWorktreeReview ? 1 : 0)
    }

    var availableAITools: [(id: String, name: String)] {
        var seen: [String: String] = [:]
        for item in allItems where item.source == .ai {
            let id = item.aiToolID ?? "unknown"
            if seen[id] == nil {
                seen[id] = item.aiToolDisplayName ?? "其他 AI 工具"
            }
        }
        return seen.map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var runningAIToolNames: [String] {
        Set(allItems.filter { $0.source == .ai && $0.state == .running }
            .compactMap(\.aiToolDisplayName))
            .sorted()
    }

    var isAIFilterContext: Bool {
        sourceFilter == nil || sourceFilter == .ai
    }

    var isHistoryAgeFilterActive: Bool {
        isAIFilterContext && aiKindFilter == .history && historyAgeDays > 0
    }

    var activeFilterCount: Int {
        var count = 0
        if sourceFilter != nil { count += 1 }
        if reasonFilter != .all { count += 1 }
        if isAIFilterContext {
            if aiToolFilter != nil { count += 1 }
            if aiKindFilter != .all { count += 1 }
            if isHistoryAgeFilterActive { count += 1 }
        }
        return count
    }

    var hasActiveFilters: Bool {
        safetyFilter != nil ||
        activeFilterCount > 0 ||
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - KPI Metrics

    func items(for safety: CenterSafety?) -> [CenterItem] {
        guard let safety else { return allItems }
        return allItems.filter { $0.safety == safety }
    }

    func count(for safety: CenterSafety?) -> Int {
        items(for: safety).count
    }

    func measuredBytes(for safety: CenterSafety?) -> Int64 {
        items(for: safety).reduce(0) { $0 + max(0, $1.bytes ?? 0) }
    }

    func hasUnmeasuredItems(for safety: CenterSafety?) -> Bool {
        items(for: safety).contains { $0.bytes == nil }
    }

    // MARK: - Filtering & Sorting

    var visibleItems: [CenterItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let historyCutoff: Date? = isHistoryAgeFilterActive
            ? (scannedAt ?? now()).addingTimeInterval(-Double(historyAgeDays) * 86400)
            : nil

        let filtered = allItems.filter { item in
            if let safetyFilter, item.safety != safetyFilter { return false }
            if let sourceFilter, item.source != sourceFilter { return false }
            if !reasonFilter.matches(item) { return false }

            if isAIFilterContext {
                if let aiToolFilter {
                    guard item.source == .ai, (item.aiToolID ?? "unknown") == aiToolFilter else {
                        return false
                    }
                }
                if aiKindFilter != .all {
                    guard item.source == .ai, aiKindFilter.matches(item) else {
                        return false
                    }
                }
                if let historyCutoff {
                    guard let modified = item.modified, modified <= historyCutoff else {
                        return false
                    }
                }
            }

            if !trimmed.isEmpty {
                let matchesText =
                    item.title.localizedCaseInsensitiveContains(trimmed) ||
                    item.url.path.localizedCaseInsensitiveContains(trimmed) ||
                    item.detail.localizedCaseInsensitiveContains(trimmed) ||
                    item.source.rawValue.localizedCaseInsensitiveContains(trimmed) ||
                    item.safety.rawValue.localizedCaseInsensitiveContains(trimmed) ||
                    item.sourceBadgeLabel.localizedCaseInsensitiveContains(trimmed) ||
                    (item.state.reason?.localizedCaseInsensitiveContains(trimmed) ?? false) ||
                    (item.aiToolDisplayName?.localizedCaseInsensitiveContains(trimmed) ?? false) ||
                    (item.aiMetadata?.note?.localizedCaseInsensitiveContains(trimmed) ?? false) ||
                    (item.aiDataKind?.rawValue.localizedCaseInsensitiveContains(trimmed) ?? false) ||
                    (item.category?.rawValue.localizedCaseInsensitiveContains(trimmed) ?? false) ||
                    item.relatedURLs.contains { $0.path.localizedCaseInsensitiveContains(trimmed) }
                if !matchesText { return false }
            }

            return true
        }

        return filtered.sorted { lhs, rhs in
            compare(lhs, rhs, by: sortOption)
        }
    }

    private func compare(_ lhs: CenterItem, _ rhs: CenterItem, by option: CenterSortOption) -> Bool {
        switch option {
        case .sizeDescending:
            if let l = lhs.bytes, let r = rhs.bytes {
                if l != r { return l > r }
            } else if lhs.bytes != nil || rhs.bytes != nil {
                return lhs.bytes != nil
            }
        case .sizeAscending:
            if let l = lhs.bytes, let r = rhs.bytes {
                if l != r { return l < r }
            } else if lhs.bytes != nil || rhs.bytes != nil {
                return lhs.bytes != nil
            }
        case .dateOldest:
            if let l = lhs.modified, let r = rhs.modified {
                if l != r { return l < r }
            } else if lhs.modified != nil || rhs.modified != nil {
                return lhs.modified != nil
            }
        case .dateNewest:
            if let l = lhs.modified, let r = rhs.modified {
                if l != r { return l > r }
            } else if lhs.modified != nil || rhs.modified != nil {
                return lhs.modified != nil
            }
        case .safety:
            if lhs.safetySortRank != rhs.safetySortRank {
                return lhs.safetySortRank < rhs.safetySortRank
            }
            if let l = lhs.bytes, let r = rhs.bytes, l != r {
                return l > r
            } else if (lhs.bytes != nil) != (rhs.bytes != nil) {
                return lhs.bytes != nil
            }
        }
        if lhs.url.path != rhs.url.path {
            return lhs.url.path < rhs.url.path
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    func resetFilters() {
        safetyFilter = nil
        sourceFilter = nil
        reasonFilter = .all
        aiToolFilter = nil
        aiKindFilter = .all
        historyAgeDays = 0
        query = ""
    }

    // MARK: - Selection & Review State

    var visibleRecommendedItems: [CenterItem] {
        visibleItems.filter(\.recommended)
    }

    var canBatchSelectRecommended: Bool {
        !busy && !visibleRecommendedItems.isEmpty
    }

    var selectedItems: [CenterItem] {
        guard preview != nil else { return [] }
        return allItems.filter { $0.selectable && selectedIDs.contains($0.id) }
    }

    var selectedSafeItems: [CenterItem] {
        selectedItems.filter { $0.safety == .safe }
    }

    var selectedReviewItems: [CenterItem] {
        selectedItems.filter { $0.safety == .review }
    }

    var selectedEstimatedBytes: Int64 {
        selectedItems.reduce(0) { $0 + max(0, $1.bytes ?? 0) }
    }

    var selectedSafeBytes: Int64 {
        selectedSafeItems.reduce(0) { $0 + max(0, $1.bytes ?? 0) }
    }

    var selectedReviewBytes: Int64 {
        selectedReviewItems.reduce(0) { $0 + max(0, $1.bytes ?? 0) }
    }

    var hasUnmeasuredSelection: Bool {
        selectedItems.contains { $0.bytes == nil }
    }

    var selectedHistoryCount: Int {
        selectedItems.filter(\.isAIHistory).count
    }

    var selectedWorktreeCount: Int {
        selectedItems.filter(\.isAIWorktree).count
    }

    var selectedHighRiskReleaseCount: Int {
        selectedItems.filter(\.isHighRiskRelease).count
    }

    var selectedLarkCount: Int {
        selectedItems.filter(\.isLark).count
    }

    var selectedNodeModulesCount: Int {
        selectedItems.filter(\.isNodeModules).count
    }

    var hiddenSelectionCount: Int {
        let visibleIDs = Set(visibleItems.map(\.id))
        return selectedItems.filter { !visibleIDs.contains($0.id) }.count
    }

    var requiresExtraConfirmation: Bool {
        !selectedReviewItems.isEmpty
    }

    var allReviewItemsConfirmed: Bool {
        selectedReviewItems.allSatisfy { reviewedIDs.contains($0.id) }
    }

    var canExecuteMove: Bool {
        guard section == .center, showReviewSheet, !busy, preview != nil, !selectedItems.isEmpty else {
            return false
        }
        guard allReviewItemsConfirmed else { return false }
        return !requiresExtraConfirmation || confirmedSensitiveConsent
    }

    func toggleSelection(_ id: UUID) {
        setSelection(id, selected: !selectedIDs.contains(id))
    }

    func setSelection(_ id: UUID, selected: Bool) {
        guard !busy else { return }
        if !selected {
            if selectedIDs.remove(id) != nil {
                clearReviewConfirmations()
            }
            return
        }
        guard let item = allItems.first(where: { $0.id == id }), item.selectable else {
            return
        }
        if selectedIDs.insert(id).inserted {
            clearReviewConfirmations()
        }
    }

    /// 批次選取僅限當前可見的低風險建議項（`recommended == true`）。
    func selectVisibleRecommended() {
        guard canBatchSelectRecommended else { return }
        let ids = visibleRecommendedItems.map(\.id)
        guard !ids.isEmpty else { return }
        selectedIDs.formUnion(ids)
        clearReviewConfirmations()
    }

    /// AI 群組批次選取同樣嚴格限制為當前可見的低風險建議項，絕不批選需覆核或受保護項目。
    func selectVisibleRecommendedAI(toolID: String, kind: AIDataKind? = nil) {
        guard !busy else { return }
        let ids = visibleItems.filter {
            $0.source == .ai &&
            $0.recommended &&
            ($0.aiToolID ?? "unknown") == toolID &&
            (kind == nil || $0.aiDataKind == kind)
        }.map(\.id)
        guard !ids.isEmpty else { return }
        selectedIDs.formUnion(ids)
        clearReviewConfirmations()
    }

    func clearSelection() {
        guard !busy else { return }
        selectedIDs.removeAll()
        clearReviewConfirmations()
        showReviewSheet = false
    }

    func clearReviewConfirmations() {
        reviewedIDs.removeAll()
        confirmedSensitiveConsent = false
    }

    // MARK: - Navigation

    func selectSection(_ target: AppSection) {
        guard !isMoving else { return }
        if target != .center {
            handleLeavingCenter()
        }
        section = target
    }

    func handleSectionChange(to newValue: AppSection?) {
        guard newValue != .center else { return }
        handleLeavingCenter()
    }

    private func handleLeavingCenter() {
        cancelReview()
        if isScanning {
            cancelScan()
        }
    }

    // MARK: - Scope & Authorization Management

    func addWorkspaces(_ urls: [URL]) {
        guard !busy else { return }
        var updated = scope
        for url in urls.map(\.standardizedFileURL) {
            if !updated.sweep.workspaces.contains(url) {
                updated.sweep.workspaces.append(url)
            }
        }
        applyScopeChange(updated, reason: "掃描範圍已變更，請重新掃描")
    }

    func removeWorkspace(_ url: URL) {
        guard !busy else { return }
        let target = url.standardizedFileURL
        var updated = scope
        updated.sweep.workspaces.removeAll { $0 == target }
        applyScopeChange(updated, reason: "掃描範圍已變更，請重新掃描")
    }

    func addReleaseProjects(_ urls: [URL]) {
        guard !busy else { return }
        var updated = scope
        for url in urls.map(\.standardizedFileURL) {
            if !updated.sweep.releaseProjects.contains(url) {
                updated.sweep.releaseProjects.append(url)
            }
        }
        applyScopeChange(updated, reason: "發佈專案範圍已變更，請重新掃描")
    }

    func removeReleaseProject(_ url: URL) {
        guard !busy else { return }
        let target = url.standardizedFileURL
        var updated = scope
        updated.sweep.releaseProjects.removeAll { $0 == target }
        applyScopeChange(updated, reason: "發佈專案範圍已變更，請重新掃描")
    }

    func setArchives(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.sweep.archives = enabled
        applyScopeChange(updated, reason: "高風險掃描範圍已變更，請重新掃描")
    }

    func setIOSDevices(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.sweep.iosDevices = enabled
        applyScopeChange(updated, reason: "高風險掃描範圍已變更，請重新掃描")
    }

    func setAndroidDevices(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.sweep.androidDevices = enabled
        applyScopeChange(updated, reason: "高風險掃描範圍已變更，請重新掃描")
    }

    func setIncludeAIHistory(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.includeAIHistory = enabled
        applyScopeChange(updated, reason: "AI 舊對話授權已調整，請重新掃描")
    }

    func setManualWorktreeReview(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.manualWorktreeReview = enabled
        applyScopeChange(updated, reason: "AI 工作副本覆核模式已調整，請重新掃描")
    }

    private func applyScopeChange(_ updated: CenterScope, reason: String) {
        guard updated != scope else { return }
        scope = updated
        invalidatePreviewAndOutcome(status: reason)
    }

    private func invalidatePreviewAndOutcome(status newStatus: String) {
        scanGeneration &+= 1
        preview = nil
        scannedAt = nil
        lastOutcome = nil
        showReport = false
        showWarnings = false
        showReviewSheet = false
        errorMessage = nil
        selectedIDs.removeAll()
        clearReviewConfirmations()
        focusedID = nil
        showDetails = false
        status = newStatus
    }

    // MARK: - Scan & Cancel

    func startScan() {
        guard !busy else { return }
        scanGeneration &+= 1
        let currentGeneration = scanGeneration
        let requestedScope = scope
        let runningBundles = runningBundleIDsProvider()
        let runningAITools = runningAIToolsProvider(runningBundles)

        preview = nil
        scannedAt = nil
        selectedIDs.removeAll()
        clearReviewConfirmations()
        showReviewSheet = false
        showWarnings = false
        focusedID = nil
        showDetails = false
        errorMessage = nil
        progressPath = "準備掃描…"
        inspectedCount = 0
        status = "正在掃描清理中心…"
        isScanning = true

        operation = Task { [weak self] in
            guard let self else { return }
            do {
                let scanned = try await engine.scan(
                    scope: requestedScope,
                    runningBundleIDs: runningBundles,
                    runningAITools: runningAITools
                ) { [weak self] progress in
                    Task { @MainActor in
                        guard let self, self.isScanning, self.scanGeneration == currentGeneration else { return }
                        self.progressPath = progress.path
                        self.inspectedCount = progress.fileCount
                    }
                }
                guard !Task.isCancelled, self.scanGeneration == currentGeneration else {
                    return
                }
                guard self.scope == requestedScope else {
                    self.preview = nil
                    self.scannedAt = nil
                    self.selectedIDs.removeAll()
                    self.clearReviewConfirmations()
                    self.status = "掃描範圍已變更，請重新掃描"
                    self.isScanning = false
                    self.operation = nil
                    return
                }
                self.preview = scanned
                self.scannedAt = self.now()
                self.inspectedCount = scanned.inspectedCount
                self.selectedIDs.removeAll()
                self.clearReviewConfirmations()
                self.showReviewSheet = false
                let selectableTotal = scanned.items.filter(\.selectable).count
                self.status = "掃描完成 · 檢查 \(scanned.inspectedCount.formatted()) 項（可選 \(selectableTotal) 項，預設空選）"
                self.isScanning = false
                self.operation = nil
                self.refreshDisk()
            } catch is CancellationError {
                guard self.scanGeneration == currentGeneration else { return }
                self.preview = nil
                self.scannedAt = nil
                self.selectedIDs.removeAll()
                self.clearReviewConfirmations()
                self.showReviewSheet = false
                self.status = "已取消掃描，可隨時重新開始"
                self.isScanning = false
                self.operation = nil
            } catch {
                guard self.scanGeneration == currentGeneration else { return }
                self.preview = nil
                self.scannedAt = nil
                self.selectedIDs.removeAll()
                self.clearReviewConfirmations()
                self.showReviewSheet = false
                self.errorMessage = error.localizedDescription
                self.status = "掃描失敗：\(error.localizedDescription)"
                self.isScanning = false
                self.operation = nil
            }
        }
    }

    func cancelScan() {
        guard isScanning else { return }
        scanGeneration &+= 1
        operation?.cancel()
        operation = nil
        isScanning = false
        preview = nil
        scannedAt = nil
        selectedIDs.removeAll()
        clearReviewConfirmations()
        showReviewSheet = false
        status = "已取消掃描，可隨時重新開始"
    }

    // MARK: - Review & Move

    func openReview() {
        guard section == .center, !busy, preview != nil, !selectedItems.isEmpty else { return }
        clearReviewConfirmations()
        showReviewSheet = true
    }

    func cancelReview() {
        showReviewSheet = false
        clearReviewConfirmations()
    }

    func toggleReviewed(_ id: UUID) {
        guard section == .center, showReviewSheet, !busy else { return }
        setReviewed(id, reviewed: !reviewedIDs.contains(id))
    }

    func setReviewed(_ id: UUID, reviewed: Bool) {
        guard section == .center, showReviewSheet, !busy else { return }
        guard selectedReviewItems.contains(where: { $0.id == id }) else { return }
        if reviewed {
            reviewedIDs.insert(id)
        } else {
            reviewedIDs.remove(id)
            confirmedSensitiveConsent = false
        }
    }

    func confirmAndMove() {
        guard canExecuteMove else { return }
        let itemsToMove = selectedItems
        let ids = Set(itemsToMove.map(\.id))
        let reviewed = Set(selectedReviewItems.map(\.id)).intersection(reviewedIDs)
        let estimatedBytes = selectedEstimatedBytes
        let hasUnmeasured = hasUnmeasuredSelection
        let orderedSources = CenterSource.allCases.filter { source in
            itemsToMove.contains { $0.source == source }
        }
        let runningBundles = runningBundleIDsProvider()
        let runningAITools = runningAIToolsProvider(runningBundles)

        showReviewSheet = false
        clearReviewConfirmations()
        isMoving = true
        errorMessage = nil
        status = "正在重新驗證並移至系統垃圾桶…"

        operation = Task { [weak self] in
            guard let self else { return }
            let report = await engine.move(
                ids: ids,
                reviewed: reviewed,
                runningBundleIDs: runningBundles,
                runningAITools: runningAITools
            )
            let outcome = CenterMoveOutcome(
                requestedCount: itemsToMove.count,
                sources: orderedSources,
                estimatedMovedBytes: estimatedBytes,
                hasUnmeasuredItems: hasUnmeasured,
                report: report,
                completedAt: self.now()
            )
            self.lastOutcome = outcome
            self.preview = nil
            self.scannedAt = nil
            self.selectedIDs.removeAll()
            self.clearReviewConfirmations()
            self.focusedID = nil
            self.showDetails = false
            self.showWarnings = false
            self.showReport = true

            var summary = "已移至垃圾桶 \(outcome.movedCount) 項（移入 \(formatBytes(outcome.movedToTrashBytes))，尚未釋放磁碟空間）"
            if outcome.failureCount > 0 {
                summary += "；\(outcome.failureCount) 項保留或失敗"
            }
            summary += " · 舊預覽已作廢"
            self.status = summary
            self.isMoving = false
            self.operation = nil
            self.refreshDisk()
        }
    }

    // MARK: - Extensible Read-Only Index Guide

    var activeIndexGuide: IndexGuideProfile {
        IndexGuideCatalog.profile(for: activeIndexGuideID)
    }

    func openIndexGuide(profileID: String = IndexGuideProfile.codeGraph.id, item: CenterItem? = nil) {
        if let item {
            let profile = IndexGuideCatalog.profile(for: item)
            activeIndexGuideID = profile.id
            indexGuideFocusedURL = item.url
        } else {
            activeIndexGuideID = profileID
            indexGuideFocusedURL = nil
        }
        showIndexGuide = true
    }

    func isIndexStepChecked(_ stepID: Int, profileID: String? = nil) -> Bool {
        let key = profileID ?? activeIndexGuideID
        return indexGuideCheckedSteps[key]?.contains(stepID) ?? false
    }

    func setIndexStepChecked(_ stepID: Int, checked: Bool, profileID: String? = nil) {
        let key = profileID ?? activeIndexGuideID
        var set = indexGuideCheckedSteps[key] ?? []
        if checked { set.insert(stepID) } else { set.remove(stepID) }
        indexGuideCheckedSteps[key] = set
    }

    func resetIndexGuideChecks(profileID: String? = nil) {
        let key = profileID ?? activeIndexGuideID
        indexGuideCheckedSteps[key] = []
    }

    func indexGuideCheckedCount(profileID: String? = nil) -> Int {
        let key = profileID ?? activeIndexGuideID
        return indexGuideCheckedSteps[key]?.count ?? 0
    }

    // MARK: - Disk & System Helpers

    func refreshDisk() {
        do {
            let values = try FileManager.default.homeDirectoryForCurrentUser.resourceValues(
                forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
            )
            if let total = values.volumeTotalCapacity,
               let available = values.volumeAvailableCapacityForImportantUsage {
                disk = DiskInfo(total: Int64(total), available: available)
            }
        } catch {
            disk = nil
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func openTrash() {
        NSWorkspace.shared.open(
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        )
    }
}
