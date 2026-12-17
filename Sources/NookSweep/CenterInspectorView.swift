import AppKit
import NookSweepCore
import SwiftUI

struct CenterInspectorView: View {
    @ObservedObject var model: CenterModel

    var body: some View {
        ScrollView {
            if let item = model.focusedItem {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: item.symbolName)
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(CenterTheme.brandPrimary)
                                .frame(width: 34, height: 34)
                                .background(CenterTheme.brandSoftTint, in: RoundedRectangle(cornerRadius: 8))
                            SafetyBadge(safety: item.safety)
                        }

                        Text(item.title)
                            .font(.system(size: 16, weight: .semibold))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(item.sourceBadgeLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        metricRow("大小", value: item.bytes.map(formatBytes) ?? "未取得")
                        if let fileCount = item.fileCount {
                            metricRow("檔案數", value: fileCount.formatted())
                        }
                        metricRow(
                            "最近修改",
                            value: item.modified.map {
                                $0.formatted(date: .numeric, time: .shortened)
                            } ?? "未取得"
                        )
                        if !item.relatedURLs.isEmpty {
                            metricRow("關聯項目", value: "\(item.relatedURLs.count) 個路徑")
                        }
                        if let tool = item.aiToolDisplayName {
                            metricRow("AI 工具", value: tool)
                        }
                        if let kind = item.aiDataKind {
                            metricRow("資料類型", value: kind.rawValue)
                        }
                        if let category = item.category {
                            metricRow("分類", value: category.rawValue)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("完整路徑")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(item.url.path)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))

                        HStack(spacing: 8) {
                            Button("在 Finder 顯示", systemImage: "folder") {
                                model.reveal(item.url)
                            }
                            .controlSize(.small)
                            Button("複製路徑", systemImage: "doc.on.doc") {
                                model.copyToPasteboard(item.url.path)
                            }
                            .controlSize(.small)
                        }
                    }

                    if !item.relatedURLs.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("關聯路徑（將一併移至垃圾桶）")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            ForEach(item.relatedURLs, id: \.self) { url in
                                Text(url.path)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if let review = item.aiMetadata?.worktreeReview {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Git 工作副本檢查", systemImage: "arrow.triangle.branch")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CenterTheme.reviewForeground)
                            Text(review.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("HEAD：\(review.headOID)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text("原儲存庫：\(review.commonGitDirectory.path)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Label("安全與還原說明", systemImage: CenterTheme.symbol(for: item.safety))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CenterTheme.foreground(for: item.safety))

                        Text(item.reasonSummary)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)

                        if !item.detail.isEmpty && item.detail != item.reasonSummary {
                            Text(item.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let note = item.aiMetadata?.note, !note.isEmpty, note != item.detail {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(recoveryGuidance(for: item))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if item.source == .index {
                            Button("開啟只讀引導", systemImage: "book.closed") {
                                model.openIndexGuide(item: item)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(CenterTheme.brandPrimary)
                            .controlSize(.small)
                            .padding(.top, 4)
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ContentUnavailableView(
                    "查看項目資訊",
                    systemImage: "info.circle",
                    description: Text("點選清單中的項目，即可查看完整路徑、關聯項目與安全說明。")
                )
                .padding(.top, 70)
            }
        }
        .background(CenterTheme.elevatedSurface)
        .disabled(model.isMoving)
    }

    private func metricRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }

    private func recoveryGuidance(for item: CenterItem) -> String {
        if item.source == .index {
            return "開發工具索引不可選取，也不會自動刪除。請透過只讀引導確認停止所有索引工作並保留舊索引後，再自行以受信任工具重建。"
        }
        if item.isAIWorktree {
            return "工作副本含專案檔案，不能視為可重建快取。移至垃圾桶前會為手動覆核模式建立只新增的 Git 保留參照；還原時須保留原儲存庫，並將工作區與 Git 管理目錄一併放回原位。"
        }
        if item.isAIHistory {
            return "舊對話與本機歷史無法重新產生，移除後會失去上下文或歷史快照；如需還原，須從垃圾桶放回原路徑。"
        }
        if item.isLark {
            return "Lark 規則僅限已確認過時的更新包、舊日誌與可重建快取，不異動帳號與聊天資料庫；清理前請完全結束 Lark。"
        }
        if item.isHighRiskRelease {
            return "發佈產物與封存可能含簽章版本或 dSYM，模擬器僅處理特定快取。移動前請確認已備份並關閉模擬器與建置工具。"
        }
        if item.isNodeModules {
            return "移至垃圾桶後可重新安裝套件，清理前請確認專案已停止建置與編輯且無未記錄的手動修改。"
        }
        return "僅移至系統垃圾桶，不會永久刪除；清空垃圾桶後才會實際釋放磁碟空間。"
    }
}
