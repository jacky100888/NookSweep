import AppKit
import NookSweepCore
import SwiftUI

struct LayeredReviewSheet: View {
    @ObservedObject var model: LayeredModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: model.requiresHighRiskConfirmation ? "exclamationmark.shield.fill" : "trash")
                    .font(.title2)
                    .foregroundStyle(model.requiresHighRiskConfirmation ? Color.orange : Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.requiresHighRiskConfirmation ? "高風險覆核確認清單" : "移至垃圾桶覆核清單")
                        .font(.title3.weight(.semibold))
                    Text("層級：\(model.activeTier.rawValue) · 共 \(model.selectedItems.count) 項 · 預估移入垃圾桶 \(formatBytes(model.selectedEstimatedBytes))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }

            if model.requiresHighRiskConfirmation {
                VStack(alignment: .leading, spacing: 6) {
                    Label("高風險項目額外覆核提醒", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                    Text("• 發佈產物（APK／AAB／IPA）與 Xcode Archives 可能涉及簽章紀錄或正式封存，移出前請確認已備份或可重建。")
                    Text("• iOS／Android 模擬器項目可能包含測試資料、App 狀態與登入設定，移除後將無法在模擬器內保留。")
                    Text("• 請確認目標目前未在執行、不含機密金鑰或唯一備份；不確定的項目請先取消勾選。")
                }
                .font(.caption)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.selectedItems) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.title).fontWeight(.medium)
                                Spacer(minLength: 8)
                                Text(item.bytes.map(formatBytes) ?? "未取得")
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Text(item.url.path)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            if !item.detail.isEmpty {
                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .frame(minHeight: 160, maxHeight: 240)

            VStack(alignment: .leading, spacing: 6) {
                Text("執行前會逐項重新驗證路徑、關聯檔案與程序狀態，僅移至系統垃圾桶，不會永久刪除。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("移至垃圾桶不會立即釋放磁碟空間；須手動清空垃圾桶後才會實際釋放。完成後會自動清空選取並使舊預覽作廢。")
                    .font(.caption).foregroundStyle(.secondary)
                if model.hasUnmeasuredSelection {
                    Text("部分項目容量為「未取得」，上方預估移入容量僅累計可量測項目。")
                        .font(.caption).foregroundStyle(.orange)
                }
            }

            if model.requiresHighRiskConfirmation {
                Toggle(isOn: $model.reviewConfirmed) {
                    Text("我已逐項覆核上述高風險項目的完整路徑與風險（含簽章、發佈封存、模擬器資料與備份狀態），確認移至垃圾桶。")
                        .font(.subheadline)
                }
                .toggleStyle(.checkbox)
            }

            HStack {
                Button("取消", role: .cancel) {
                    model.reviewConfirmed = false
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(
                    model.requiresHighRiskConfirmation ? "確認高風險覆核並移至垃圾桶" : "確認移至垃圾桶",
                    systemImage: "trash",
                    role: .destructive
                ) {
                    model.confirmAndMove()
                }
                .buttonStyle(.borderedProminent)
                .tint(model.requiresHighRiskConfirmation ? .orange : .red)
                .disabled(!model.canExecuteMove)
            }
        }
        .padding(24)
        .frame(width: 600)
    }
}

struct LayeredReportSheet: View {
    @ObservedObject var model: LayeredModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let outcome = model.lastOutcome {
                HStack(spacing: 10) {
                    Image(systemName: outcome.failureCount == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(outcome.failureCount == 0 ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(outcome.failureCount == 0 ? "移至垃圾桶完成" : "移至垃圾桶結果（含保留項目）")
                            .font(.title3.weight(.semibold))
                        Text("層級：\(outcome.tier.rawValue) · 原請求 \(outcome.requestedCount) 項 · 已移入 \(outcome.movedCount) 項 · 保留／失敗 \(outcome.failureCount) 項")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }

                HStack(spacing: 12) {
                    metricCard(
                        title: "預估移入垃圾桶",
                        value: formatBytes(outcome.estimatedMovedBytes),
                        subtitle: "本次實際移入 \(formatBytes(outcome.movedToTrashBytes))"
                    )
                    metricCard(
                        title: "實際已釋放磁碟空間",
                        value: formatBytes(outcome.actualFreedBytes),
                        subtitle: "尚未清空垃圾桶，空間尚未釋放"
                    )
                }

                Text("已自動清空選取並作廢舊預覽；若要繼續整理，請重新掃描。如需還原，請從垃圾桶將項目放回原址。")
                    .font(.caption).foregroundStyle(.secondary)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !outcome.report.moved.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("已移至垃圾桶（\(outcome.movedCount) 項）")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Button("複製還原對照路徑") {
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

                        if !outcome.report.failures.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("保留或失敗原因（\(outcome.failureCount) 項）")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.orange)
                                ForEach(Array(outcome.report.failures.enumerated()), id: \.offset) { _, reason in
                                    Text(reason)
                                        .font(.system(.caption, design: .monospaced))
                                        .textSelection(.enabled)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }

                        if !outcome.report.recoveryReferences.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Git 提交保留參照")
                                    .font(.subheadline.weight(.semibold))
                                ForEach(Array(outcome.report.recoveryReferences.enumerated()), id: \.offset) { _, ref in
                                    Text("\(ref.worktreeURL.path)\nGit：\(ref.commonGitDirectory.path)\n參照：\(ref.refName)\nHEAD：\(ref.headOID)")
                                        .font(.system(.caption, design: .monospaced))
                                        .textSelection(.enabled)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        }
                    }
                }
                .frame(minHeight: 180, maxHeight: 300)
            } else {
                Text("目前沒有可顯示的搬移結果。").foregroundStyle(.secondary)
            }

            HStack {
                Button("開啟垃圾桶", systemImage: "trash") { model.openTrash() }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 640)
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
                Text(formatBytes(item.bytes)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Button("在 Finder 顯示") { model.reveal(item.trashURL) }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
            Text(item.originalURL.path)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            Text("垃圾桶位置").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(item.trashURL.path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if !item.relatedMoves.isEmpty {
                Text("關聯移入項目（\(item.relatedMoves.count) 項）：")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(Array(item.relatedMoves.enumerated()), id: \.offset) { _, rel in
                    Text("\(rel.originalURL.path) → \(rel.trashURL.path)")
                        .font(.system(.caption2, design: .monospaced))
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

struct LayeredWarningsSheet: View {
    let warnings: [String]
    let copyAction: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("掃描警告與略過項目（\(warnings.count) 項）", systemImage: "exclamationmark.triangle")
                .font(.title3.weight(.semibold))
            Text("包含權限受限、符號連結、執行中程序、版本不明或受保護路徑的項目會自動保留，不會列入清理。")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(warnings.enumerated()), id: \.offset) { _, message in
                        Text(message)
                            .font(.system(.caption, design: .monospaced))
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
        .frame(width: 600)
    }
}

struct LayeredCodeGraphGuideSheet: View {
    @Binding var checkedSteps: Set<Int>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("CodeGraph 受保護精簡重建引導")
                        .font(.title3.weight(.semibold))
                    Text("只讀人工核對清單 · 絕不執行指令、絕不修改或刪除 .codegraph")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Label("安全邊界聲明", systemImage: "lock.shield")
                    .font(.subheadline.weight(.semibold))
                Text("本畫面僅供人工逐步核對精簡重建流程。NookSweep 不會執行任何終端機指令，也不會存取、移動或刪除任何 .codegraph 目錄。若任一步驟未達安全條件，請立即停止並維持既有舊索引。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(CodeGraphGuideStep.allSteps) { step in
                        HStack(alignment: .top, spacing: 10) {
                            Toggle("步驟 \(step.id)：\(step.title)", isOn: Binding(
                                get: { checkedSteps.contains(step.id) },
                                set: { checked in
                                    if checked { checkedSteps.insert(step.id) }
                                    else { checkedSteps.remove(step.id) }
                                }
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
                                Label("停止條件：\(step.stopCondition)", systemImage: "hand.raised")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .frame(minHeight: 240, maxHeight: 360)

            HStack {
                Text("人工核對進度：\(checkedSteps.count) / \(CodeGraphGuideStep.allSteps.count)")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if !checkedSteps.isEmpty {
                    Button("重設勾選") { checkedSteps.removeAll() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                Spacer()
                Button("關閉") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 640)
    }
}
