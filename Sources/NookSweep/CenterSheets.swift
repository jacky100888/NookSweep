import AppKit
import NookSweepCore
import SwiftUI

struct CenterScopeSheet: View {
    @ObservedObject var model: CenterModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.title2)
                    .foregroundStyle(CenterTheme.brandPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("掃描範圍與進階授權")
                        .font(.title3.weight(.semibold))
                    Text("工作根、發佈專案、高風險裝置與 AI 授權各自獨立；變更後會立即清空舊預覽與選取。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    directoryScopeBox(
                        title: "工作根（Maven target／node_modules／受保護索引位置偵測）",
                        subtitle: "可多選專案工作目錄，不會自動授權發佈產物；遇見 .codegraph 僅記錄為受保護唯讀項目。",
                        urls: model.scope.sweep.workspaces,
                        addLabel: "加入工作根…",
                        emptyHint: "尚未加入工作根（仍可掃描應用程式規則、系統快取、開發套件與 AI 系統路徑）",
                        onAdd: {
                            pickDirectories(
                                title: "選擇工作根目錄",
                                message: "可多選要檢查 Maven target、node_modules 與受保護索引位置的工作根目錄"
                            ) { model.addWorkspaces($0) }
                        },
                        onRemove: { model.removeWorkspace($0) }
                    )

                    directoryScopeBox(
                        title: "發佈專案（僅限 APK／AAB／IPA）",
                        subtitle: "另行明確指定，供「發佈與模擬器」檢查標準輸出路徑的發佈產物，預設不掃描。",
                        urls: model.scope.sweep.releaseProjects,
                        addLabel: "加入發佈專案…",
                        emptyHint: "尚未指定發佈專案（預設不掃描任何發佈產物）",
                        onAdd: {
                            pickDirectories(
                                title: "選擇發佈專案目錄",
                                message: "另行指定要檢查 APK／AAB／IPA 發佈輸出的專案目錄"
                            ) { model.addReleaseProjects($0) }
                        },
                        onRemove: { model.removeReleaseProject($0) }
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text("獨立高風險範圍（需逐項覆核）")
                            .font(.subheadline.weight(.semibold))
                        Toggle("Xcode Archives（以單份封存為單位，請先備份簽章與 dSYM）", isOn: Binding(
                            get: { model.scope.sweep.archives },
                            set: { model.setArchives($0) }
                        ))
                        Toggle("iOS 模擬器快取（僅限已停止裝置之系統快取，保留裝置本體）", isOn: Binding(
                            get: { model.scope.sweep.iosDevices },
                            set: { model.setIOSDevices($0) }
                        ))
                        Toggle("Android 模擬器快取（僅限獨立 cache.img，保留裝置與個人資料）", isOn: Binding(
                            get: { model.scope.sweep.androidDevices },
                            set: { model.setAndroidDevices($0) }
                        ))
                    }
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                    .disabled(model.busy)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("AI 工具進階授權（需逐項覆核）")
                            .font(.subheadline.weight(.semibold))
                        Toggle("允許整理 AI 舊對話與本機歷史（至少閒置 30 天，索引管理紀錄維持保留）", isOn: Binding(
                            get: { model.scope.includeAIHistory },
                            set: { model.setIncludeAIHistory($0) }
                        ))
                        Toggle("手動覆核 AI 工作副本（含未提交、未追蹤、已忽略或未合併工作；自動建立 Git 保留參照）", isOn: Binding(
                            get: { model.scope.manualWorktreeReview },
                            set: { model.setManualWorktreeReview($0) }
                        ))
                    }
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                    .disabled(model.busy)
                }
            }
            .frame(minHeight: 280, maxHeight: 420)

            HStack {
                Text("已設定 \(model.configuredScopeCount) 項範圍或授權")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620)
    }

    private func directoryScopeBox(
        title: String,
        subtitle: String,
        urls: [URL],
        addLabel: String,
        emptyHint: String,
        onAdd: @escaping () -> Void,
        onRemove: @escaping (URL) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button(addLabel, systemImage: "plus") { onAdd() }
                    .controlSize(.small)
                    .disabled(model.busy)
            }

            if urls.isEmpty {
                Text(emptyHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(urls, id: \.self) { url in
                        HStack(spacing: 8) {
                            Text(url.path)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(url.path)
                            Spacer(minLength: 4)
                            Button {
                                onRemove(url)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(model.busy)
                            .accessibilityLabel("移除 \(url.lastPathComponent)")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.background, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func pickDirectories(title: String, message: String, onSelect: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.resolvesAliases = false
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            onSelect(panel.urls)
        }
    }
}

struct CenterReviewSheet: View {
    @ObservedObject var model: CenterModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: AppIcon.image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("覆核並移至系統垃圾桶")
                        .font(.system(size: 18, weight: .semibold))
                    Text("共選取 \(model.selectedItems.count) 個項目，預估移入 \(formatBytes(model.selectedEstimatedBytes))。所有項目只會移至系統垃圾桶，不會永久刪除。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !model.selectedSafeItems.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: CenterTheme.symbol(for: .safe))
                                    .foregroundStyle(CenterTheme.safeForeground)
                                Text("可回收（安全重建）· \(model.selectedSafeItems.count) 項 · \(formatBytes(model.selectedSafeBytes))")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                            }
                            ForEach(model.selectedSafeItems) { item in
                                reviewItemCard(item, requiresPerItemCheck: false)
                            }
                        }
                    }

                    if !model.selectedReviewItems.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: CenterTheme.symbol(for: .review))
                                    .foregroundStyle(CenterTheme.reviewForeground)
                                Text("需覆核（須逐項確認）· \(model.selectedReviewItems.count) 項 · \(formatBytes(model.selectedReviewBytes))")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CenterTheme.reviewForeground)
                                    .monospacedDigit()
                            }
                            Text("以下每筆項目都須逐一勾選確認路徑、關聯檔案與風險；取消後重開不會沿用先前的確認狀態。")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            ForEach(model.selectedReviewItems) { item in
                                reviewItemCard(item, requiresPerItemCheck: true)
                            }
                        }
                    }

                    if model.selectedWorktreeCount > 0 {
                        riskNoticeCard(
                            title: "AI 工作副本與 Git 保留參照說明",
                            body: "工作副本會連同未提交、未追蹤、已忽略檔案及專屬 Git 管理目錄一併移至垃圾桶。手動覆核模式移至垃圾桶前將自動在原儲存庫建立只新增的 Git 保留參照（refs/nooksweep/recovery/<uuid>）；參照不會自動刪除，原儲存庫須保留。參照保護已提交歷史，未提交與未追蹤內容隨工作區保存於垃圾桶；還原時須先重建缺少的父目錄，並將工作區與 Git 管理目錄一併放回原位。"
                        )
                    }

                    if model.selectedHistoryCount > 0 {
                        riskNoticeCard(
                            title: "AI 舊對話與本機歷史提醒",
                            body: "包含 \(model.selectedHistoryCount) 筆舊對話或本機歷史。此類資料非可重建快取，移出後會失去對應上下文或檔案快照；如需復原須放回原路徑。"
                        )
                    }

                    if model.selectedHighRiskReleaseCount > 0 {
                        riskNoticeCard(
                            title: "發佈產物、封存與模擬器提醒",
                            body: "包含 \(model.selectedHighRiskReleaseCount) 筆高風險發佈或模擬器項目。請先備份正式簽章產物與 dSYM，確認模擬器與建置程序已完全停止。"
                        )
                    }

                    if model.selectedLarkCount > 0 {
                        riskNoticeCard(
                            title: "Lark 應用程式規則提醒",
                            body: "僅移出已確認過時的更新包、舊日誌與可重建快取，不異動帳號與聊天資料庫；請先完全結束 Lark。"
                        )
                    }

                    if model.selectedNodeModulesCount > 0 {
                        riskNoticeCard(
                            title: "node_modules 相依目錄提醒",
                            body: "移除後須由套件管理工具重新安裝；請確認專案無未記錄的手動修改，且編輯器與建置工作已停止。"
                        )
                    }
                }
            }
            .frame(minHeight: 200, maxHeight: 330)

            VStack(alignment: .leading, spacing: 6) {
                Text("執行前將對每一筆項目重新核對身分、指紋、程序活動、鎖定、關聯路徑與 Git 狀態，驗證失敗者自動保留。移至垃圾桶不會立即釋放磁碟空間，須手動清空垃圾桶才會釋放。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.hasUnmeasuredSelection {
                    Text("部分選取項目容量為「未取得」，上方預估移入容量僅累計可量測項目。")
                        .font(.caption)
                        .foregroundStyle(CenterTheme.reviewForeground)
                }
            }

            if model.requiresExtraConfirmation {
                Toggle(isOn: $model.confirmedSensitiveConsent) {
                    Text("我已停止相關建置、編輯器與 AI 工作，並已逐項確認以上 \(model.selectedItems.count) 個項目的完整路徑、關聯資料與風險，確認移至系統垃圾桶。")
                        .font(.subheadline)
                }
                .toggleStyle(.checkbox)
                .disabled(!model.allReviewItemsConfirmed)
            }

            HStack(spacing: 12) {
                Button("查看受保護項目（如 CodeGraph 索引引導）") {
                    model.cancelReview()
                    model.openIndexGuide()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(CenterTheme.brandPrimary)

                Spacer()

                Button("取消", role: .cancel) {
                    model.cancelReview()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(
                    "確認移至垃圾桶 · \(formatBytes(model.selectedEstimatedBytes))",
                    systemImage: "trash",
                    role: .destructive
                ) {
                    model.confirmAndMove()
                }
                .buttonStyle(.borderedProminent)
                .tint(model.requiresExtraConfirmation ? CenterTheme.reviewForeground : CenterTheme.brandPrimary)
                .disabled(!model.canExecuteMove)
            }
        }
        .padding(24)
        .frame(width: 660)
    }

    private func reviewItemCard(_ item: CenterItem, requiresPerItemCheck: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if requiresPerItemCheck {
                Toggle("已逐項覆核 \(item.title)", isOn: Binding(
                    get: { model.reviewedIDs.contains(item.id) },
                    set: { model.setReviewed(item.id, reviewed: $0) }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .padding(.top, 2)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .medium))
                    Text(item.sourceBadgeLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(item.bytes.map(formatBytes) ?? "未取得")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }

                Text(item.url.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if !item.relatedURLs.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("關聯路徑（\(item.relatedURLs.count)）：")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        ForEach(item.relatedURLs, id: \.self) { related in
                            Text("• \(related.path)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }

                Text(item.reasonSummary)
                    .font(.caption)
                    .foregroundStyle(requiresPerItemCheck ? CenterTheme.reviewForeground : .secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let review = item.aiMetadata?.worktreeReview {
                    Text(review.summary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(
            requiresPerItemCheck ? CenterTheme.reviewBackground.opacity(0.45) : Color.secondary.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 8)
        )
    }

    private func riskNoticeCard(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: "info.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(CenterTheme.reviewForeground)
            Text(body)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CenterTheme.reviewBackground, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct CenterReportSheet: View {
    @ObservedObject var model: CenterModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let outcome = model.lastOutcome {
                HStack(spacing: 10) {
                    Image(systemName: outcome.failureCount == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(outcome.failureCount == 0 ? CenterTheme.safeForeground : CenterTheme.reviewForeground)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(outcome.failureCount == 0 ? "移至系統垃圾桶完成" : "移至垃圾桶結果（含保留項目）")
                            .font(.title3.weight(.semibold))
                        Text("來源：\(outcome.sources.map(\.rawValue).joined(separator: "、")) · 原請求 \(outcome.requestedCount) 項 · 已移入 \(outcome.movedCount) 項 · 保留／失敗 \(outcome.failureCount) 項")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                HStack(spacing: 12) {
                    metricCard(
                        title: "實際移入垃圾桶",
                        value: formatBytes(outcome.movedToTrashBytes),
                        subtitle: "預估選取 \(formatBytes(outcome.estimatedMovedBytes))"
                    )
                    metricCard(
                        title: "實際已釋放磁碟空間",
                        value: formatBytes(outcome.actualFreedBytes),
                        subtitle: "僅移至垃圾桶，清空後才會釋放空間"
                    )
                }

                Text("舊預覽已作廢且選取已清空；若要繼續整理，請重新掃描。如需還原，請先停止相關工具再將項目放回原始路徑。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !outcome.report.moved.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("已移至垃圾桶（\(outcome.movedCount) 項）")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button("複製完整還原路徑") {
                                        let lines = outcome.report.moved.flatMap { item in
                                            ["\(item.trashURL.path) → \(item.originalURL.path)"] +
                                            item.relatedMoves.map { "\($0.trashURL.path) → \($0.originalURL.path)" }
                                        }
                                        model.copyToPasteboard(lines.joined(separator: "\n"))
                                    }
                                    .font(.caption)
                                }
                                ForEach(Array(outcome.report.moved.enumerated()), id: \.offset) { _, item in
                                    movedItemRow(item)
                                }
                            }
                        }

                        if outcome.hasRecoveryReferences {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Git 提交保留參照")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button("複製 Git 還原資訊") {
                                        let text = outcome.report.recoveryReferences.map {
                                            "工作副本：\($0.worktreeURL.path)\n共用 Git 目錄：\($0.commonGitDirectory.path)\n保留參照：\($0.refName)\nHEAD：\($0.headOID)"
                                        }.joined(separator: "\n\n")
                                        model.copyToPasteboard(text)
                                    }
                                    .font(.caption)
                                }
                                Text("參照保留於原儲存庫且不會自動刪除；還原時須保留原儲存庫，先重建缺少的父目錄，再將工作區與 Git 管理目錄一併放回原位。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(Array(outcome.report.recoveryReferences.enumerated()), id: \.offset) { _, ref in
                                    Text("\(ref.worktreeURL.path)\nGit：\(ref.commonGitDirectory.path)\n參照：\(ref.refName)\nHEAD：\(ref.headOID)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .textSelection(.enabled)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }

                        if !outcome.report.failures.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("保留或失敗項目（\(outcome.failureCount) 項）")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CenterTheme.reviewForeground)
                                ForEach(Array(outcome.report.failures.enumerated()), id: \.offset) { _, reason in
                                    Text(reason)
                                        .font(.system(size: 11, design: .monospaced))
                                        .textSelection(.enabled)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(CenterTheme.reviewBackground, in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                    }
                }
                .frame(minHeight: 180, maxHeight: 320)
            } else {
                Text("目前沒有可顯示的搬移結果。")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("開啟垃圾桶", systemImage: "trash") { model.openTrash() }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 660)
    }

    private func metricCard(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(subtitle).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private func movedItemRow(_ item: TrashedItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("原址").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(formatBytes(item.bytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("在 Finder 顯示") { model.reveal(item.trashURL) }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
            Text(item.originalURL.path)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
            Text("垃圾桶位置").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(item.trashURL.path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if !item.relatedMoves.isEmpty {
                Text("關聯移入項目（\(item.relatedMoves.count) 項）：")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(item.relatedMoves.enumerated()), id: \.offset) { _, rel in
                    Text("\(rel.originalURL.path) → \(rel.trashURL.path)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
    }
}

struct CenterWarningsSheet: View {
    let warnings: [String]
    let copyAction: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("掃描警告與略過項目（\(warnings.count) 項）", systemImage: "exclamationmark.triangle")
                .font(.title3.weight(.semibold))
            Text("包含權限受限、符號連結、執行中程序、版本不明或受保護路徑的項目會自動保留，不會列入清理。")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(warnings.enumerated()), id: \.offset) { _, message in
                        Text(message)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .frame(minHeight: 200, maxHeight: 320)
            HStack {
                Button("複製全部警告") { copyAction(warnings.joined(separator: "\n")) }
                    .disabled(warnings.isEmpty)
                Spacer()
                Button("關閉") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 620)
    }
}

struct IndexGuideSheet: View {
    @ObservedObject var model: CenterModel
    @Environment(\.dismiss) private var dismiss

    private var profile: IndexGuideProfile { model.activeIndexGuide }

    private var matchingDetectedItems: [CenterItem] {
        model.detectedIndexItems.filter { profile.matches($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: profile.symbol)
                    .font(.title2)
                    .foregroundStyle(CenterTheme.brandPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(profile.toolName) 受保護精簡重建引導")
                        .font(.title3.weight(.semibold))
                    Text(profile.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if IndexGuideCatalog.profiles.count > 1 {
                    Picker("索引模組", selection: $model.activeIndexGuideID) {
                        ForEach(IndexGuideCatalog.profiles) { item in
                            Text(item.toolName).tag(item.id)
                        }
                    }
                    .fixedSize()
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Label("只讀安全邊界", systemImage: "lock.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CenterTheme.protectedForeground)
                Text(profile.safetyNotice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CenterTheme.protectedBackground.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))

            if let focusedURL = model.indexGuideFocusedURL {
                detectedPathCard(urls: [focusedURL], title: "目前檢視的受保護索引位置")
            } else if !matchingDetectedItems.isEmpty {
                detectedPathCard(
                    urls: matchingDetectedItems.map(\.url),
                    title: "本次已授權工作根中偵測到的受保護位置（\(matchingDetectedItems.count) 處）"
                )
            } else {
                Text("本次尚未在已授權工作根偵測到索引實體；仍可先查閱完整只讀核對步驟，不捏造任何虛擬項目。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(profile.steps) { step in
                        HStack(alignment: .top, spacing: 10) {
                            Toggle("步驟 \(step.id)：\(step.title)", isOn: Binding(
                                get: { model.isIndexStepChecked(step.id, profileID: profile.id) },
                                set: { model.setIndexStepChecked(step.id, checked: $0, profileID: profile.id) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(step.id). \(step.title)")
                                    .font(.subheadline.weight(.semibold))
                                Text(step.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Label("停止條件：\(step.stopCondition)", systemImage: "hand.raised")
                                    .font(.caption)
                                    .foregroundStyle(CenterTheme.reviewForeground)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .frame(minHeight: 220, maxHeight: 330)

            HStack {
                let checkedCount = model.indexGuideCheckedCount(profileID: profile.id)
                Text("人工核對進度：\(checkedCount) / \(profile.steps.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if checkedCount > 0 {
                    Button("重設勾選") { model.resetIndexGuideChecks(profileID: profile.id) }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                Spacer()
                Button("關閉") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 650)
    }

    private func detectedPathCard(urls: [URL], title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(urls, id: \.self) { url in
                HStack(spacing: 8) {
                    Text(url.path)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button("在 Finder 顯示") { model.reveal(url) }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    Button("複製路徑") { model.copyToPasteboard(url.path) }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}
