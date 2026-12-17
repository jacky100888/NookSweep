import AppKit
import Foundation
import NookSweepCore
import SwiftUI

struct LayeredMoveOutcome: Sendable {
    let tier: SweepTier
    let requestedCount: Int
    let estimatedMovedBytes: Int64
    let report: CleanupReport
    let completedAt: Date

    var movedCount: Int { report.moved.count }
    var movedToTrashBytes: Int64 { report.bytes }
    /// 移至系統垃圾桶本身不釋放磁碟空間，直到使用者手動清空垃圾桶。
    var actualFreedBytes: Int64 { 0 }
    var failureCount: Int { report.failures.count }
}

@MainActor
final class LayeredModel: ObservableObject {
    @Published private(set) var scope = SweepScope()
    @Published private(set) var activeTier: SweepTier = .priority
    @Published private(set) var preview: SweepPreview?
    @Published private(set) var selectedIDs = Set<UUID>()
    @Published var focusedID: UUID?
    @Published var query = ""
    @Published var eligibleOnly = false
    @Published private(set) var isScanning = false
    @Published private(set) var isMoving = false
    @Published private(set) var progressPath = ""
    @Published private(set) var inspectedCount = 0
    @Published private(set) var status = "尚未掃描"
    @Published private(set) var errorMessage: String?
    @Published var showWarnings = false
    @Published var showReviewSheet = false
    @Published var reviewConfirmed = false
    @Published var showReport = false
    @Published var showCodeGraphGuide = false
    @Published var showScopePanel = true
    @Published var codeGraphCheckedSteps = Set<Int>()
    @Published private(set) var lastOutcome: LayeredMoveOutcome?

    private let engine: any LayeredCleaning
    private var operation: Task<Void, Never>?
    private var scanGeneration: UInt64 = 0

    init(engine: any LayeredCleaning) {
        self.engine = engine
    }

    var busy: Bool { isScanning || isMoving }
    var allItems: [SweepCandidate] { preview?.items ?? [] }
    var warnings: [String] { preview?.warnings ?? [] }
    var activeTierInfo: LayeredTierInfo { LayeredTierInfo.info(for: activeTier) }

    func items(in tier: SweepTier) -> [SweepCandidate] {
        allItems.filter { $0.tier == tier }
    }

    func totalCount(in tier: SweepTier) -> Int {
        items(in: tier).count
    }

    func eligibleCount(in tier: SweepTier) -> Int {
        items(in: tier).filter(\.isEligible).count
    }

    var tierItems: [SweepCandidate] {
        items(in: activeTier)
    }

    var eligibleTierItems: [SweepCandidate] {
        tierItems.filter(\.isEligible)
    }

    var visibleItems: [SweepCandidate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return tierItems.filter { item in
            (!eligibleOnly || item.isEligible) &&
            (trimmed.isEmpty ||
             item.title.localizedCaseInsensitiveContains(trimmed) ||
             item.url.path.localizedCaseInsensitiveContains(trimmed) ||
             item.detail.localizedCaseInsensitiveContains(trimmed) ||
             (item.state.reason?.localizedCaseInsensitiveContains(trimmed) ?? false))
        }
    }

    var visibleRecommendedItems: [SweepCandidate] {
        guard activeTier == .priority else { return [] }
        return visibleItems.filter(\.recommended)
    }

    var canBatchSelectRecommended: Bool {
        activeTier == .priority && !busy && !visibleRecommendedItems.isEmpty
    }

    var selectedItems: [SweepCandidate] {
        guard preview != nil else { return [] }
        return tierItems.filter { $0.isEligible && selectedIDs.contains($0.id) }
    }

    var selectedEstimatedBytes: Int64 {
        selectedItems.reduce(0) { $0 + max(0, $1.bytes ?? 0) }
    }

    var hasUnmeasuredSelection: Bool {
        selectedItems.contains { $0.bytes == nil }
    }

    var hiddenSelectionCount: Int {
        let visibleSet = Set(visibleItems.map(\.id))
        return selectedItems.filter { !visibleSet.contains($0.id) }.count
    }

    var requiresHighRiskConfirmation: Bool {
        activeTier == .review || selectedItems.contains { $0.tier == .review }
    }

    var canExecuteMove: Bool {
        guard !busy, preview != nil else { return false }
        let items = selectedItems
        guard !items.isEmpty, items.allSatisfy({ $0.tier == activeTier && $0.isEligible }) else {
            return false
        }
        return !requiresHighRiskConfirmation || reviewConfirmed
    }

    func resetSelection() {
        selectedIDs.removeAll()
        focusedID = nil
        showReviewSheet = false
        reviewConfirmed = false
    }

    // MARK: - Scope Management

    func addWorkspaces(_ urls: [URL]) {
        guard !busy else { return }
        var updated = scope
        for url in urls.map(\.standardizedFileURL) {
            if !updated.workspaces.contains(url) {
                updated.workspaces.append(url)
            }
        }
        applyScopeChange(updated)
    }

    func removeWorkspace(_ url: URL) {
        guard !busy else { return }
        let target = url.standardizedFileURL
        var updated = scope
        updated.workspaces.removeAll { $0 == target }
        applyScopeChange(updated)
    }

    func addReleaseProjects(_ urls: [URL]) {
        guard !busy else { return }
        var updated = scope
        for url in urls.map(\.standardizedFileURL) {
            if !updated.releaseProjects.contains(url) {
                updated.releaseProjects.append(url)
            }
        }
        applyScopeChange(updated)
    }

    func removeReleaseProject(_ url: URL) {
        guard !busy else { return }
        let target = url.standardizedFileURL
        var updated = scope
        updated.releaseProjects.removeAll { $0 == target }
        applyScopeChange(updated)
    }

    func setArchives(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.archives = enabled
        applyScopeChange(updated)
    }

    func setIOSDevices(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.iosDevices = enabled
        applyScopeChange(updated)
    }

    func setAndroidDevices(_ enabled: Bool) {
        guard !busy else { return }
        var updated = scope
        updated.androidDevices = enabled
        applyScopeChange(updated)
    }

    private func applyScopeChange(_ updated: SweepScope) {
        guard updated != scope else { return }
        scope = updated
        invalidatePreview(status: "掃描範圍已變更，請重新掃描")
    }

    private func invalidatePreview(status newStatus: String) {
        preview = nil
        showWarnings = false
        errorMessage = nil
        resetSelection()
        status = newStatus
    }

    // MARK: - Tier & Selection

    func selectTier(_ tier: SweepTier) {
        guard !busy, tier != activeTier else { return }
        activeTier = tier
        resetSelection()
    }

    func toggleSelection(_ id: UUID) {
        setSelection(id, selected: !selectedIDs.contains(id))
    }

    func setSelection(_ id: UUID, selected: Bool) {
        guard !busy else { return }
        if !selected {
            if selectedIDs.remove(id) != nil {
                reviewConfirmed = false
            }
            return
        }
        guard let candidate = tierItems.first(where: { $0.id == id }),
              candidate.tier == activeTier,
              candidate.isEligible else {
            return
        }
        if selectedIDs.insert(id).inserted {
            reviewConfirmed = false
        }
    }

    func selectRecommended() {
        guard canBatchSelectRecommended else { return }
        let ids = visibleRecommendedItems.map(\.id)
        guard !ids.isEmpty else { return }
        selectedIDs.formUnion(ids)
        reviewConfirmed = false
    }

    func clearSelection() {
        guard !busy else { return }
        resetSelection()
    }

    // MARK: - Scan & Cancel

    func startScan() {
        guard !busy else { return }
        scanGeneration &+= 1
        let currentGeneration = scanGeneration
        let requestedScope = scope

        resetSelection()
        preview = nil
        showWarnings = false
        errorMessage = nil
        progressPath = "準備掃描…"
        inspectedCount = 0
        status = "正在掃描四層項目…"
        isScanning = true

        operation = Task { [weak self] in
            guard let self else { return }
            do {
                let scanned = try await engine.preview(scope: requestedScope) { [weak self] progress in
                    Task { @MainActor in
                        guard let self, self.isScanning, self.scanGeneration == currentGeneration else { return }
                        self.progressPath = progress.path
                        self.inspectedCount = progress.fileCount
                    }
                }
                guard !Task.isCancelled, self.scanGeneration == currentGeneration else {
                    self.preview = nil
                    self.resetSelection()
                    self.status = "已取消掃描，可隨時重新開始"
                    self.isScanning = false
                    self.operation = nil
                    return
                }
                guard self.scope == requestedScope else {
                    self.preview = nil
                    self.resetSelection()
                    self.status = "掃描範圍已變更，請重新掃描"
                    self.isScanning = false
                    self.operation = nil
                    return
                }
                self.preview = scanned
                self.showScopePanel = false
                self.resetSelection()
                let eligibleTotal = scanned.items.filter(\.isEligible).count
                self.status = "掃描完成 · 共 \(scanned.items.count) 項（可整理 \(eligibleTotal) 項，預設空選）"
            } catch is CancellationError {
                self.preview = nil
                self.resetSelection()
                self.status = "已取消掃描，可隨時重新開始"
            } catch {
                self.preview = nil
                self.resetSelection()
                self.errorMessage = error.localizedDescription
                self.status = "掃描失敗：\(error.localizedDescription)"
            }
            self.isScanning = false
            self.operation = nil
        }
    }

    func cancelScan() {
        guard isScanning else { return }
        operation?.cancel()
    }

    // MARK: - Review & Move

    func openReview() {
        guard !busy, preview != nil, !selectedItems.isEmpty else { return }
        reviewConfirmed = false
        showReviewSheet = true
    }

    func confirmAndMove() {
        guard canExecuteMove else { return }
        let itemsToMove = selectedItems
        let ids = Set(itemsToMove.map(\.id))
        let tier = activeTier
        let estimatedBytes = selectedEstimatedBytes
        let confirmed = requiresHighRiskConfirmation ? reviewConfirmed : false

        showReviewSheet = false
        isMoving = true
        errorMessage = nil
        status = "正在重新驗證並移至垃圾桶…"

        operation = Task { [weak self] in
            guard let self else { return }
            let report = await engine.move(ids: ids, confirmedReview: confirmed)
            let outcome = LayeredMoveOutcome(
                tier: tier,
                requestedCount: itemsToMove.count,
                estimatedMovedBytes: estimatedBytes,
                report: report,
                completedAt: Date()
            )
            self.lastOutcome = outcome
            self.resetSelection()
            self.preview = nil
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
        }
    }

    // MARK: - System Helpers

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
