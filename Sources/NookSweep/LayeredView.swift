import AppKit
import NookSweepCore
import SwiftUI

struct LayeredView: View {
    @ObservedObject var model: LayeredModel

    private var configuredScopeCount: Int {
        model.scope.workspaces.count +
        model.scope.releaseProjects.count +
        (model.scope.archives ? 1 : 0) +
        (model.scope.iosDevices ? 1 : 0) +
        (model.scope.androidDevices ? 1 : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.showScopePanel {
                Divider()
                scopePanel
            }
            Divider()
            tierBar
            Divider()
            mainContent
            Divider()
            footer
        }
        .navigationTitle("")
        .sheet(isPresented: $model.showReviewSheet, onDismiss: {
            model.reviewConfirmed = false
        }) {
            LayeredReviewSheet(model: model)
        }
        .sheet(isPresented: $model.showReport) {
            LayeredReportSheet(model: model)
        }
        .sheet(isPresented: $model.showWarnings) {
            LayeredWarningsSheet(warnings: model.warnings, copyAction: model.copyToPasteboard)
        }
        .sheet(isPresented: $model.showCodeGraphGuide) {
            LayeredCodeGraphGuideSheet(checkedSteps: $model.codeGraphCheckedSteps)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("分層清理")
                    .font(.system(size: 24, weight: .semibold))
                Text("依風險分層預覽與覆核，只移至系統垃圾桶，絕不永久刪除。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button("CodeGraph 重建引導", systemImage: "shield.lefthalf.filled") {
                model.showCodeGraphGuide = true
            }
            .controlSize(.small)
            .fixedSize()
            .help("查看受保護的 CodeGraph 精簡重建核對引導（不執行指令、不刪除索引）")

            Button(
                model.showScopePanel ? "收合範圍（\(configuredScopeCount)）" : "掃描範圍（\(configuredScopeCount)）",
                systemImage: "folder.badge.gearshape"
            ) {
                model.showScopePanel.toggle()
            }
            .controlSize(.small)
            .fixedSize()

            if model.isScanning {
                Button("取消掃描", systemImage: "xmark.circle") {
                    model.cancelScan()
                }
                .keyboardShortcut(.cancelAction)
            } else {
                Button(model.preview == nil ? "開始掃描" : "重新掃描", systemImage: "magnifyingglass") {
                    model.startScan()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy)
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var scopePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                directoryScopeBox(
                    title: "工作根（Maven target／node_modules）",
                    subtitle: "可多選專案工作目錄，不會自動授權發佈產物。",
                    urls: model.scope.workspaces,
                    addLabel: "加入工作根…",
                    emptyHint: "尚未加入工作根（仍可掃描瀏覽器、IDE、套件與 Lark 系統路徑）",
                    onAdd: {
                        pickDirectories(
                            title: "選擇工作根目錄",
                            message: "可多選要掃描 Maven target 與 node_modules 的工作根目錄"
                        ) { model.addWorkspaces($0) }
                    },
                    onRemove: { model.removeWorkspace($0) }
                )

                directoryScopeBox(
                    title: "發佈專案（僅限 APK／AAB／IPA）",
                    subtitle: "另行明確指定，供「高風險覆核」掃描發佈產物。",
                    urls: model.scope.releaseProjects,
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
            }

            HStack(spacing: 16) {
                Text("高風險範圍另行啟用：")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Toggle("Xcode Archives", isOn: Binding(
                    get: { model.scope.archives },
                    set: { model.setArchives($0) }
                ))
                Toggle("iOS 模擬器", isOn: Binding(
                    get: { model.scope.iosDevices },
                    set: { model.setIOSDevices($0) }
                ))
                Toggle("Android 模擬器", isOn: Binding(
                    get: { model.scope.androidDevices },
                    set: { model.setAndroidDevices($0) }
                ))
                Spacer(minLength: 0)
            }
            .toggleStyle(.checkbox)
            .font(.caption)
            .disabled(model.busy)

            Text("變更工作根、發佈專案或任一高風險開關時，會立即清除舊預覽與選取；所有選取皆預設為空。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(.quaternary.opacity(0.2))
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
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption.weight(.semibold))
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Button(addLabel, systemImage: "plus") { onAdd() }
                    .controlSize(.small)
                    .disabled(model.busy)
            }

            if urls.isEmpty {
                Text(emptyHint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(urls, id: \.self) { url in
                            HStack(spacing: 6) {
                                Text(url.path)
                                    .font(.system(.caption2, design: .monospaced))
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
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.background, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
                .frame(maxHeight: 64)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var tierBar: some View {
        let info = model.activeTierInfo
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("清理層級", selection: Binding(
                    get: { model.activeTier },
                    set: { model.selectTier($0) }
                )) {
                    ForEach(SweepTier.allCases, id: \.self) { tier in
                        if model.preview != nil {
                            Text("\(tier.rawValue) (\(model.totalCount(in: tier)))").tag(tier)
                        } else {
                            Text(tier.rawValue).tag(tier)
                        }
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(model.busy)
                .accessibilityLabel("清理層級")

                if model.activeTier == .advanced {
                    Button("CodeGraph 受保護引導", systemImage: "shield.lefthalf.filled") {
                        model.showCodeGraphGuide = true
                    }
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: info.symbol)
                        .foregroundStyle(info.isHighRisk ? Color.orange : Color.accentColor)
                    Text(info.shortSummary)
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 4)
                    Text("一次僅能操作單一層級 · 切換層級會清空選取")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text("涵蓋範圍：\(info.coveredScope)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("風險與保護：\(info.riskNotice)")
                    .font(.caption)
                    .foregroundStyle(info.isHighRisk ? Color.orange : Color.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                (info.isHighRisk ? Color.orange.opacity(0.08) : Color.secondary.opacity(0.08)),
                in: RoundedRectangle(cornerRadius: 8)
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var mainContent: some View {
        if model.isScanning {
            scanningView
        } else if model.preview == nil {
            welcomeView
        } else {
            resultsView
        }
    }

    private var scanningView: some View {
        VStack(spacing: 14) {
            Spacer()
            ProgressView().controlSize(.large)
            Text("正在掃描四層項目").font(.title3.weight(.semibold))
            Text("已檢查 \(model.inspectedCount.formatted()) 個項目")
                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            Text(model.progressPath)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 520)
            Button("取消掃描") { model.cancelScan() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            Text("掃描僅讀取資料，不會修改或刪除任何檔案。")
                .font(.caption).foregroundStyle(.secondary).padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var welcomeView: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "square.3.layers.3d.top.filled")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(.secondary)
                    .padding(.top, 20)
                Text(model.status)
                    .font(.headline)
                if let error = model.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
                Text("請先確認上方「工作根」、「發佈專案」與高風險開關，再按「開始掃描」。掃描完成後預設空選，由您逐層檢視路徑與保留理由。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 540)

                HStack(spacing: 12) {
                    Button("開始掃描", systemImage: "magnifyingglass") {
                        model.startScan()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.busy)

                    if model.lastOutcome != nil {
                        Button("查看上次搬移結果", systemImage: "doc.text.magnifyingglass") {
                            model.showReport = true
                        }
                        .controlSize(.large)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultsView: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                if !model.warnings.isEmpty {
                    HStack(spacing: 8) {
                        Label("掃描回報 \(model.warnings.count) 項警告或略過項目", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer(minLength: 8)
                        Button("查看警告內容") { model.showWarnings = true }
                            .font(.caption)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                }

                HStack(spacing: 12) {
                    TextField("搜尋名稱、路徑或保留理由", text: $model.query)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        .accessibilityLabel("搜尋名稱、路徑或保留理由")

                    Toggle("只顯示可整理", isOn: $model.eligibleOnly)
                        .toggleStyle(.checkbox)
                        .font(.caption)

                    Spacer(minLength: 4)

                    if model.activeTier == .priority {
                        Button("批次選取建議項（\(model.visibleRecommendedItems.count)）", systemImage: "checklist") {
                            model.selectRecommended()
                        }
                        .controlSize(.small)
                        .disabled(!model.canBatchSelectRecommended)
                        .help("僅選取目前優先清理層中標記為建議清理的可整理項目")
                    } else {
                        Text("此層僅支援逐項個別勾選")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !model.selectedIDs.isEmpty {
                        Button("清除選取") { model.clearSelection() }
                            .controlSize(.small)
                            .disabled(model.busy)
                    }
                }

                if model.hiddenSelectionCount > 0 {
                    Text("另有 \(model.hiddenSelectionCount) 項已選取但被目前搜尋／篩選隱藏，送出覆核時仍會包含在內。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)

            Divider()

            if model.visibleItems.isEmpty {
                ContentUnavailableView {
                    Label(
                        model.tierItems.isEmpty ? "「\(model.activeTier.rawValue)」目前沒有偵測到項目" : "沒有符合篩選條件的項目",
                        systemImage: "checkmark.circle"
                    )
                } description: {
                    Text(
                        model.tierItems.isEmpty
                        ? "若需掃描專案產物或高風險項目，請展開上方「掃描範圍」加入目錄或勾選開關後重新掃描。"
                        : "可清除搜尋關鍵字，或取消「只顯示可整理」以檢視保留項目與原因。"
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $model.focusedID) {
                    ForEach(model.visibleItems) { item in
                        candidateRow(item)
                            .tag(item.id)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .disabled(model.isMoving)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func candidateRow(_ item: SweepCandidate) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("選取 \(item.title)", isOn: Binding(
                get: { model.selectedIDs.contains(item.id) },
                set: { model.setSelection(item.id, selected: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .padding(.top, 3)
            .disabled(!item.isEligible || model.busy)
            .help(item.state.reason ?? (item.isEligible ? "勾選此項目以納入覆核清單" : "此項目目前保留，無法選取"))

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.title)
                        .fontWeight(.medium)
                    stateBadge(for: item)
                    Spacer(minLength: 8)
                    Text(item.bytes.map(formatBytes) ?? "未取得")
                        .font(.subheadline)
                        .foregroundStyle(item.bytes == nil ? .secondary : .primary)
                        .monospacedDigit()
                }

                Text(item.url.path)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                if let reason = item.state.reason {
                    Label(reason, systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if !item.detail.isEmpty {
                    Text(item.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contextMenu {
            Button("在 Finder 顯示", systemImage: "folder") { model.reveal(item.url) }
            Button("複製完整路徑", systemImage: "doc.on.doc") { model.copyToPasteboard(item.url.path) }
        }
    }

    @ViewBuilder
    private func stateBadge(for item: SweepCandidate) -> some View {
        let (label, tint): (String, Color) = {
            if item.recommended {
                return ("建議清理", .blue)
            }
            if item.isEligible {
                return (item.tier == .review ? "須覆核" : "可整理", item.tier == .review ? .orange : .green)
            }
            switch item.state {
            case .running: return ("執行中", .orange)
            case .recent: return ("近期使用", .secondary)
            case .blocked: return ("已保留", .orange)
            case .eligible: return ("保留（容量為 0 或未取得）", .secondary)
            }
        }()

        Text(label)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if model.isMoving {
                ProgressView().controlSize(.small)
                Text("正在重新驗證並移至垃圾桶…")
                    .font(.caption)
            } else {
                Text(model.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            if model.lastOutcome != nil && !model.busy {
                Button("查看上次結果") { model.showReport = true }
                    .font(.caption)
                    .controlSize(.small)
            }

            if model.preview != nil {
                Text("已選 \(model.selectedItems.count) 項 · 預估移入 \(formatBytes(model.selectedEstimatedBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Button(
                    model.requiresHighRiskConfirmation ? "高風險覆核並移至垃圾桶…" : "覆核並移至垃圾桶…",
                    systemImage: "trash"
                ) {
                    model.openReview()
                }
                .buttonStyle(.borderedProminent)
                .tint(model.requiresHighRiskConfirmation ? .orange : .accentColor)
                .disabled(model.selectedItems.isEmpty || model.busy)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func pickDirectories(title: String, message: String, onSelect: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            onSelect(panel.urls)
        }
    }
}
