import AppKit
import NookSweepCore
import SwiftUI

struct CenterView: View {
    @ObservedObject var model: CenterModel

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            mainContent
            Divider()
            footerBar
        }
        .frame(minWidth: 320, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .navigationTitle("")
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    model.showScopeSheet = true
                } label: {
                    Label(
                        model.configuredScopeCount > 0
                            ? "掃描範圍（\(model.configuredScopeCount)）"
                            : "掃描範圍",
                        systemImage: "slider.horizontal.3"
                    )
                }
                .disabled(model.busy)
                .help("設定工作根、發佈專案、高風險範圍與 AI 授權")

                Button {
                    model.openIndexGuide()
                } label: {
                    Label("索引引導", systemImage: "book.closed")
                }
                .help("開啟開發工具索引只讀重建核對引導（含 CodeGraph）")

                if model.isScanning {
                    Button {
                        model.cancelScan()
                    } label: {
                        Label("取消掃描", systemImage: "xmark.circle")
                    }
                    .keyboardShortcut(.cancelAction)
                    .help("取消目前的只讀掃描")
                } else {
                    Button {
                        model.startScan()
                    } label: {
                        Label(model.preview == nil ? "開始掃描" : "重新掃描", systemImage: "arrow.clockwise")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.busy)
                    .help("重新掃描（⌘R）")
                }

                Button {
                    model.showDetails.toggle()
                } label: {
                    Label("項目資訊", systemImage: "sidebar.right")
                }
                .help("顯示或隱藏右側項目資訊欄")
            }
        }
        .inspector(isPresented: $model.showDetails) {
            CenterInspectorView(model: model)
                .inspectorColumnWidth(min: 240, ideal: 256, max: 300)
        }
        .onChange(of: model.focusedID) { _, value in
            if value != nil {
                model.showDetails = true
            }
        }
        .sheet(isPresented: $model.showScopeSheet) {
            CenterScopeSheet(model: model)
        }
        .sheet(isPresented: $model.showReviewSheet, onDismiss: {
            model.clearReviewConfirmations()
        }) {
            CenterReviewSheet(model: model)
        }
        .sheet(isPresented: $model.showReport) {
            CenterReportSheet(model: model)
        }
        .sheet(isPresented: $model.showWarnings) {
            CenterWarningsSheet(warnings: model.warnings, copyAction: model.copyToPasteboard)
        }
        .sheet(isPresented: $model.showIndexGuide) {
            IndexGuideSheet(model: model)
        }
    }

    // MARK: - Header & KPI Bar

    private var headerBar: some View {
        Group {
            if model.preview == nil {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("清理中心")
                            .font(.system(size: 22, weight: .semibold))
                            .lineLimit(1)
                        Text("一次掃描，統一檢視安全原因並確認清理")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        Text("清理中心")
                            .font(.system(size: 22, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                        Spacer(minLength: 8)
                        kpiPillsSingleLineRow
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("清理中心")
                            .font(.system(size: 20, weight: .semibold))
                            .lineLimit(1)
                        kpiPillsCompactRow
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("清理中心")
                            .font(.system(size: 20, weight: .semibold))
                            .lineLimit(1)
                        kpiPillsTwoByTwoGrid
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private var kpiPillsSingleLineRow: some View {
        HStack(spacing: 8) {
            kpiPill(
                title: "全部",
                safety: nil,
                symbol: nil,
                foreground: .primary,
                background: Color.secondary.opacity(0.12),
                compactTwoLine: false
            )
            kpiPill(
                title: CenterSafety.safe.rawValue,
                safety: .safe,
                symbol: CenterTheme.symbol(for: .safe),
                foreground: CenterTheme.safeForeground,
                background: CenterTheme.safeBackground,
                compactTwoLine: false
            )
            kpiPill(
                title: CenterSafety.review.rawValue,
                safety: .review,
                symbol: CenterTheme.symbol(for: .review),
                foreground: CenterTheme.reviewForeground,
                background: CenterTheme.reviewBackground,
                compactTwoLine: false
            )
            kpiPill(
                title: CenterSafety.protected.rawValue,
                safety: .protected,
                symbol: CenterTheme.symbol(for: .protected),
                foreground: CenterTheme.protectedForeground,
                background: CenterTheme.protectedBackground,
                compactTwoLine: false
            )
        }
        .padding(.vertical, 2)
    }

    private var kpiPillsCompactRow: some View {
        HStack(spacing: 6) {
            kpiPill(
                title: "全部",
                safety: nil,
                symbol: nil,
                foreground: .primary,
                background: Color.secondary.opacity(0.12),
                compactTwoLine: true
            )
            kpiPill(
                title: CenterSafety.safe.rawValue,
                safety: .safe,
                symbol: CenterTheme.symbol(for: .safe),
                foreground: CenterTheme.safeForeground,
                background: CenterTheme.safeBackground,
                compactTwoLine: true
            )
            kpiPill(
                title: CenterSafety.review.rawValue,
                safety: .review,
                symbol: CenterTheme.symbol(for: .review),
                foreground: CenterTheme.reviewForeground,
                background: CenterTheme.reviewBackground,
                compactTwoLine: true
            )
            kpiPill(
                title: CenterSafety.protected.rawValue,
                safety: .protected,
                symbol: CenterTheme.symbol(for: .protected),
                foreground: CenterTheme.protectedForeground,
                background: CenterTheme.protectedBackground,
                compactTwoLine: true
            )
        }
    }

    private var kpiPillsTwoByTwoGrid: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                kpiPill(
                    title: "全部",
                    safety: nil,
                    symbol: nil,
                    foreground: .primary,
                    background: Color.secondary.opacity(0.12),
                    compactTwoLine: true
                )
                kpiPill(
                    title: CenterSafety.safe.rawValue,
                    safety: .safe,
                    symbol: CenterTheme.symbol(for: .safe),
                    foreground: CenterTheme.safeForeground,
                    background: CenterTheme.safeBackground,
                    compactTwoLine: true
                )
            }
            HStack(spacing: 6) {
                kpiPill(
                    title: CenterSafety.review.rawValue,
                    safety: .review,
                    symbol: CenterTheme.symbol(for: .review),
                    foreground: CenterTheme.reviewForeground,
                    background: CenterTheme.reviewBackground,
                    compactTwoLine: true
                )
                kpiPill(
                    title: CenterSafety.protected.rawValue,
                    safety: .protected,
                    symbol: CenterTheme.symbol(for: .protected),
                    foreground: CenterTheme.protectedForeground,
                    background: CenterTheme.protectedBackground,
                    compactTwoLine: true
                )
            }
        }
    }

    private func kpiPill(
        title: String,
        safety: CenterSafety?,
        symbol: String?,
        foreground: Color,
        background: Color,
        compactTwoLine: Bool
    ) -> some View {
        let isActive = model.safetyFilter == safety
        let count = model.count(for: safety)
        let bytes = model.measuredBytes(for: safety)
        let unknown = model.hasUnmeasuredItems(for: safety)
        let sizeText = bytes == 0 && unknown ? "未知" : formatBytes(bytes)

        return Button {
            model.safetyFilter = (safety != nil && model.safetyFilter == safety) ? nil : safety
        } label: {
            Group {
                if compactTwoLine {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if let symbol {
                                Image(systemName: symbol)
                                    .font(.caption2)
                                    .foregroundStyle(foreground)
                            }
                            Text(title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .foregroundStyle(isActive ? foreground : .primary)
                            Spacer(minLength: 2)
                            Text("\(count)")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isActive ? foreground : .secondary)
                                .lineLimit(1)
                        }
                        Text(sizeText)
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(isActive ? foreground : .secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isActive ? background : Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(isActive ? CenterTheme.brandPrimary : Color.clear, lineWidth: 1.5)
                    )
                } else {
                    HStack(spacing: 5) {
                        if let symbol {
                            Image(systemName: symbol)
                                .font(.caption)
                                .foregroundStyle(foreground)
                        }
                        Text("\(title) \(count) · \(sizeText)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(isActive ? foreground : .primary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        isActive ? background : Color.secondary.opacity(0.08),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(isActive ? CenterTheme.brandPrimary : Color.clear, lineWidth: 1.5)
                    )
                }
            }
        }
        .buttonStyle(.plain)
        .help("依\(title)篩選清單（保留既有選取）")
        .accessibilityIdentifier(kpiIdentifier(for: safety))
    }

    private func kpiIdentifier(for safety: CenterSafety?) -> String {
        switch safety {
        case nil: "center.kpi.all"
        case .safe: "center.kpi.safe"
        case .review: "center.kpi.review"
        case .protected: "center.kpi.protected"
        }
    }

    // MARK: - Main Content

    @ViewBuilder
    private var mainContent: some View {
        if model.isScanning {
            scanningView
        } else if model.preview == nil {
            emptyStateView
        } else {
            resultsWorkspace
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 12) {
                    Image(nsImage: AppIcon.image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 64, height: 64)
                        .padding(.top, 18)

                    Text("找出可回收的空間")
                        .font(.system(size: 22, weight: .semibold))

                    Text("掃描只會讀取資料。確認選取後，才會移到垃圾桶。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)

                    if let error = model.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { emptyActionButtons }
                        VStack(spacing: 8) { emptyActionButtons }
                    }
                    .padding(.top, 4)
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220), spacing: 12)],
                    spacing: 12
                ) {
                    domainCard(
                        symbol: "square.grid.2x2",
                        title: "應用程式規則",
                        description: "瀏覽器、系統快取、舊日誌與 Lark 白名單規則，不異動帳號與聊天資料庫"
                    )
                    domainCard(
                        symbol: "hammer",
                        title: "開發與建置",
                        description: "Xcode、Maven、Gradle、套件快取與受控 node_modules 檢查"
                    )
                    domainCard(
                        symbol: "sparkles",
                        title: "AI 工具資料",
                        description: "Codex、Claude、Cursor、Gemini、ChatGPT 與 OpenCode 快取、版本、舊對話與工作副本"
                    )
                    domainCard(
                        symbol: "shield.lefthalf.filled",
                        title: "索引管理（只讀）",
                        description: "CodeGraph 等開發索引受保護，僅提供只讀精簡重建核對引導"
                    )
                }
                .frame(maxWidth: 680)
                .padding(.top, 4)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyActionButtons: some View {
        Button("開始掃描", systemImage: "magnifyingglass") {
            model.startScan()
        }
        .buttonStyle(.borderedProminent)
        .tint(CenterTheme.brandPrimary)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(model.busy)

        Button("設定掃描範圍", systemImage: "slider.horizontal.3") {
            model.showScopeSheet = true
        }
        .controlSize(.large)
        .disabled(model.busy)

        if model.lastOutcome != nil {
            Button("查看上次結果", systemImage: "doc.text.magnifyingglass") {
                model.showReport = true
            }
            .controlSize(.large)
        }
    }

    private func domainCard(symbol: String, title: String, description: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(CenterTheme.brandPrimary)
                .frame(width: 32, height: 32)
                .background(CenterTheme.brandSoftTint, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CenterTheme.elevatedSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    private var scanningView: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView().controlSize(.large)
            Text("正在只讀掃描清理中心")
                .font(.title3.weight(.semibold))
            Text("已檢查 \(model.inspectedCount.formatted()) 個項目")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text(model.progressPath)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 500)
            Button("取消掃描") { model.cancelScan() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            Text("掃描只會讀取資料，不會修改檔案或執行專案指令")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Results Workspace

    private var resultsWorkspace: some View {
        VStack(spacing: 0) {
            filterControlBar
            Divider()

            if model.visibleItems.isEmpty {
                ContentUnavailableView {
                    Label(
                        model.allItems.isEmpty ? "沒有偵測到符合範圍的項目" : "目前沒有符合篩選條件的項目",
                        systemImage: "checkmark.circle"
                    )
                } description: {
                    Text(
                        model.allItems.isEmpty
                            ? "可開啟工具列「掃描範圍」加入工作根或調整授權後重新掃描。"
                            : "可重設篩選條件或清除搜尋文字，已選項目會維持保留。"
                    )
                } actions: {
                    if model.hasActiveFilters {
                        Button("重設篩選") { model.resetFilters() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.sourceFilter == .ai && model.groupAIByTool {
                aiGroupedList
            } else {
                flatResultsList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(model.isMoving)
    }

    private var filterControlBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                wideFilterRow
                compactFilterRow
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    aiAuthToggles
                    Spacer(minLength: 8)
                    selectionActionButtons
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        aiAuthToggles
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        selectionActionButtons
                        Spacer(minLength: 0)
                    }
                }
            }

            if model.activeFilterCount > 0 {
                activeFiltersStrip
            }

            if !model.runningAIToolNames.isEmpty && model.isAIFilterContext {
                Label(
                    "上次掃描偵測到 \(model.runningAIToolNames.joined(separator: "、")) 仍在執行；關閉視窗不等於結束程式，請完整結束後重新掃描。",
                    systemImage: "app.badge"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if model.hiddenSelectionCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(CenterTheme.reviewForeground)
                    Text("另有 \(model.hiddenSelectionCount) 項已選取位於篩選外，移至垃圾桶時仍會包含")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(CenterTheme.reviewForeground)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("重設篩選") { model.resetFilters() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .fixedSize()
                    Button("取消全選") { model.clearSelection() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .fixedSize()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CenterTheme.reviewBackground, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var wideFilterRow: some View {
        HStack(spacing: 8) {
            searchField.frame(minWidth: 150, maxWidth: 220)
            sourceMenu
            reasonMenu
            sortMenu
            aiOptionsMenu
            Spacer(minLength: 0)
        }
    }

    private var compactFilterRow: some View {
        HStack(spacing: 8) {
            searchField.frame(minWidth: 110, maxWidth: .infinity)
            combinedFilterMenu
            sortMenu
        }
    }

    private var searchField: some View {
        TextField("搜尋名稱、路徑或原因", text: $model.query)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("搜尋名稱、路徑或原因")
    }

    private var sourceMenu: some View {
        Menu {
            sourceMenuContent
        } label: {
            Text(model.sourceFilter.map { "來源：\($0.rawValue)" } ?? "來源")
                .font(.caption)
                .lineLimit(1)
        }
        .controlSize(.small)
        .fixedSize()
    }

    private var reasonMenu: some View {
        Menu {
            reasonMenuContent
        } label: {
            Text(model.reasonFilter == .all ? "原因" : "原因：\(model.reasonFilter.rawValue)")
                .font(.caption)
                .lineLimit(1)
        }
        .controlSize(.small)
        .fixedSize()
    }

    private var sortMenu: some View {
        Menu {
            ForEach(CenterSortOption.allCases) { option in
                Button {
                    model.sortOption = option
                } label: {
                    if model.sortOption == option {
                        Label(option.accessibilityDescription, systemImage: "checkmark")
                    } else {
                        Text(option.accessibilityDescription)
                    }
                }
            }
        } label: {
            Text(model.sortOption.rawValue)
                .font(.caption)
                .lineLimit(1)
        }
        .controlSize(.small)
        .fixedSize()
        .help("切換清單排序方式")
    }

    private var aiOptionsMenu: some View {
        Menu {
            aiOptionsMenuContent
        } label: {
            Label("AI 設定", systemImage: "sparkles")
                .font(.caption)
                .lineLimit(1)
        }
        .controlSize(.small)
        .fixedSize()
    }

    private var combinedFilterMenu: some View {
        Menu {
            Menu("來源") { sourceMenuContent }
            Menu("原因") { reasonMenuContent }
            Divider()
            aiOptionsMenuContent
            if model.hasActiveFilters {
                Divider()
                Button("重設所有篩選") { model.resetFilters() }
            }
        } label: {
            Label(
                model.activeFilterCount > 0 ? "篩選（\(model.activeFilterCount)）" : "篩選",
                systemImage: "line.3.horizontal.decrease.circle"
            )
            .font(.caption)
            .lineLimit(1)
        }
        .controlSize(.small)
        .fixedSize()
    }

    @ViewBuilder
    private var sourceMenuContent: some View {
        Button {
            model.sourceFilter = nil
        } label: {
            if model.sourceFilter == nil {
                Label("全部來源", systemImage: "checkmark")
            } else {
                Text("全部來源")
            }
        }
        Divider()
        ForEach(CenterSource.allCases, id: \.self) { source in
            Button {
                model.sourceFilter = source
            } label: {
                if model.sourceFilter == source {
                    Label(source.rawValue, systemImage: "checkmark")
                } else {
                    Text(source.rawValue)
                }
            }
        }
    }

    @ViewBuilder
    private var reasonMenuContent: some View {
        ForEach(CenterReasonFilter.allCases) { reason in
            Button {
                model.reasonFilter = reason
            } label: {
                if model.reasonFilter == reason {
                    Label(reason.rawValue, systemImage: "checkmark")
                } else {
                    Text(reason.rawValue)
                }
            }
        }
    }

    @ViewBuilder
    private var aiOptionsMenuContent: some View {
        Menu("AI 工具") {
            Button {
                model.aiToolFilter = nil
            } label: {
                if model.aiToolFilter == nil {
                    Label("全部 AI 工具", systemImage: "checkmark")
                } else {
                    Text("全部 AI 工具")
                }
            }
            ForEach(model.availableAITools, id: \.id) { tool in
                Button {
                    model.sourceFilter = .ai
                    model.aiToolFilter = tool.id
                } label: {
                    if model.aiToolFilter == tool.id {
                        Label(tool.name, systemImage: "checkmark")
                    } else {
                        Text(tool.name)
                    }
                }
            }
        }

        Menu("AI 資料類型") {
            ForEach(CenterAIKindFilter.allCases) { kind in
                Button {
                    if kind != .all {
                        model.sourceFilter = .ai
                    }
                    model.aiKindFilter = kind
                } label: {
                    if model.aiKindFilter == kind {
                        Label(kind.rawValue, systemImage: "checkmark")
                    } else {
                        Text(kind.rawValue)
                    }
                }
            }
        }

        Menu("舊對話日期") {
            ForEach([(0, "全部日期"), (15, "15 天以前"), (30, "30 天以前"), (60, "60 天以前")], id: \.0) { days, label in
                Button {
                    model.sourceFilter = .ai
                    model.aiKindFilter = .history
                    model.historyAgeDays = days
                } label: {
                    if model.historyAgeDays == days && model.aiKindFilter == .history {
                        Label(label, systemImage: "checkmark")
                    } else {
                        Text(label)
                    }
                }
            }
        }

        Toggle("AI 依工具分組", isOn: $model.groupAIByTool)
    }

    @ViewBuilder
    private var aiAuthToggles: some View {
        Toggle("允許 AI 舊對話 30天+", isOn: Binding(
            get: { model.scope.includeAIHistory },
            set: { model.setIncludeAIHistory($0) }
        ))
        .toggleStyle(.checkbox)
        .font(.caption)
        .fixedSize()
        .disabled(model.busy)

        Toggle("手動覆核工作副本", isOn: Binding(
            get: { model.scope.manualWorktreeReview },
            set: { model.setManualWorktreeReview($0) }
        ))
        .toggleStyle(.checkbox)
        .font(.caption)
        .fixedSize()
        .disabled(model.busy)
    }

    @ViewBuilder
    private var selectionActionButtons: some View {
        Button("選取可回收建議項（\(model.visibleRecommendedItems.count)）", systemImage: "checklist") {
            model.selectVisibleRecommended()
        }
        .controlSize(.small)
        .fixedSize()
        .keyboardShortcut("a", modifiers: [.command, .shift])
        .disabled(!model.canBatchSelectRecommended)
        .help("僅批次勾選目前可見的低風險「可回收」項目；需覆核與受保護項目不參與批次選取（⌘⇧A）")

        Button("取消全選") {
            model.clearSelection()
        }
        .controlSize(.small)
        .fixedSize()
        .disabled(model.selectedIDs.isEmpty || model.busy)
    }

    private var activeFiltersStrip: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let source = model.sourceFilter {
                        filterChip("來源：\(source.rawValue)") { model.sourceFilter = nil }
                    }
                    if model.reasonFilter != .all {
                        filterChip("原因：\(model.reasonFilter.rawValue)") { model.reasonFilter = .all }
                    }
                    if model.isAIFilterContext, let toolID = model.aiToolFilter {
                        let name = model.availableAITools.first { $0.id == toolID }?.name ?? toolID
                        filterChip("工具：\(name)") { model.aiToolFilter = nil }
                    }
                    if model.isAIFilterContext, model.aiKindFilter != .all {
                        filterChip("類型：\(model.aiKindFilter.rawValue)") {
                            model.aiKindFilter = .all
                            model.historyAgeDays = 0
                        }
                    }
                    if model.isHistoryAgeFilterActive {
                        filterChip("\(model.historyAgeDays) 天以前") { model.historyAgeDays = 0 }
                    }
                }
            }

            if model.isAIFilterContext && model.aiKindFilter == .history {
                Menu("日期：\(model.historyAgeDays == 0 ? "全部" : "\(model.historyAgeDays)天+")") {
                    ForEach([(0, "全部日期"), (15, "15 天以前"), (30, "30 天以前"), (60, "60 天以前")], id: \.0) { days, label in
                        Button(label) { model.historyAgeDays = days }
                    }
                }
                .controlSize(.mini)
                .fixedSize()
            }

            Button("重設篩選") {
                model.resetFilters()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .fixedSize()
        }
    }

    private func filterChip(_ title: String, onClear: @escaping () -> Void) -> some View {
        Button(action: onClear) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "xmark.circle.fill")
                    .font(.caption2)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(CenterTheme.brandPrimary)
            .background(CenterTheme.brandSoftTint, in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    // MARK: - Lists

    private var flatResultsList: some View {
        List(selection: $model.focusedID) {
            ForEach(model.visibleItems) { item in
                itemRow(item)
                    .tag(item.id)
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 100, maxHeight: .infinity)
    }

    private var aiGroupedList: some View {
        let visible = model.visibleItems
        let tools = Set(visible.map { $0.aiToolID ?? "unknown" }).sorted { lhs, rhs in
            toolDisplayName(lhs, in: visible).localizedStandardCompare(toolDisplayName(rhs, in: visible)) == .orderedAscending
        }

        return List(selection: $model.focusedID) {
            ForEach(tools, id: \.self) { tool in
                let toolItems = visible.filter { ($0.aiToolID ?? "unknown") == tool }
                Section {
                    ForEach(AIDataKind.allCases, id: \.self) { kind in
                        let kindItems = toolItems.filter { $0.aiDataKind == kind }
                        if !kindItems.isEmpty {
                            DisclosureGroup {
                                ForEach(kindItems) { item in
                                    itemRow(item).tag(item.id)
                                }
                            } label: {
                                aiGroupHeader(
                                    title: kind.rawValue,
                                    items: kindItems,
                                    toolID: tool,
                                    kind: kind
                                )
                            }
                        }
                    }
                } header: {
                    aiGroupHeader(
                        title: toolDisplayName(tool, in: visible),
                        items: toolItems,
                        toolID: tool,
                        kind: nil
                    )
                }
            }
        }
        .listStyle(.inset)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 100, maxHeight: .infinity)
    }

    private func toolDisplayName(_ toolID: String, in items: [CenterItem]) -> String {
        items.first { ($0.aiToolID ?? "unknown") == toolID }?.aiToolDisplayName ?? "其他 AI 工具"
    }

    private func aiGroupHeader(title: String, items: [CenterItem], toolID: String, kind: AIDataKind?) -> some View {
        let recommendedCount = items.filter(\.recommended).count
        let totalBytes = items.reduce(0) { $0 + max(0, $1.bytes ?? 0) }
        return HStack(spacing: 8) {
            Text(title).fontWeight(.semibold)
            Text("\(items.count) 項 · \(formatBytes(totalBytes))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer(minLength: 4)
            if recommendedCount > 0 {
                Button("選取可回收（\(recommendedCount)）") {
                    model.selectVisibleRecommendedAI(toolID: toolID, kind: kind)
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(model.busy)
            }
        }
        .padding(.vertical, 2)
    }

    private func itemRow(_ item: CenterItem) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if item.selectable {
                Toggle("選取 \(item.title)", isOn: Binding(
                    get: { model.selectedIDs.contains(item.id) },
                    set: { model.setSelection(item.id, selected: $0) }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(model.busy)
                .help(item.safety == .review ? "手選此需覆核項目（移至垃圾桶前須逐項確認）" : "選取此可回收項目")
            } else {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(CenterTheme.protectedForeground)
                    .frame(width: 16, height: 16)
                    .help(item.reasonSummary)
                    .accessibilityLabel("不可選取：\(item.reasonSummary)")
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    SafetyBadge(safety: item.safety)

                    Spacer(minLength: 8)

                    Text(item.modified.map { formattedShortDate($0) } ?? "未取得")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()

                    Text(item.bytes.map(formatBytes) ?? "未取得")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(item.bytes == nil ? .secondary : .primary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }

                HStack(spacing: 6) {
                    Text(item.sourceBadgeLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()

                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)

                    Text(item.reasonSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(item.safety == .review ? CenterTheme.reviewForeground : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    if item.source == .index {
                        Button("開啟只讀引導") {
                            model.openIndexGuide(item: item)
                        }
                        .controlSize(.mini)
                        .fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                model.focusedID = item.id
                model.showDetails = true
            }
        }
        .padding(.vertical, 5)
        .contextMenu {
            Button("查看項目資訊", systemImage: "info.circle") {
                model.focusedID = item.id
                model.showDetails = true
            }
            Button("在 Finder 顯示", systemImage: "folder") {
                model.reveal(item.url)
            }
            Button("複製完整路徑", systemImage: "doc.on.doc") {
                model.copyToPasteboard(item.url.path)
            }
            if item.source == .index {
                Divider()
                Button("開啟只讀引導", systemImage: "book.closed") {
                    model.openIndexGuide(item: item)
                }
            }
        }
    }

    private func formattedShortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"
        return formatter.string(from: date)
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        Group {
            if model.preview != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        footerStatusGroup
                        Spacer(minLength: 8)
                        footerSelectionText
                        footerPrimaryButton
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            footerStatusGroup
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 8) {
                            footerSelectionText
                            Spacer(minLength: 8)
                            footerPrimaryButton
                        }
                    }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        footerStatusGroup
                        Spacer(minLength: 8)
                        Text("移至垃圾桶後仍占用空間")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            footerStatusGroup
                            Spacer(minLength: 0)
                        }
                        Text("移至垃圾桶後仍占用空間")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var footerStatusGroup: some View {
        if model.isMoving {
            ProgressView().controlSize(.small)
            Text("正在逐項重新驗證並移至系統垃圾桶…")
                .font(.caption)
                .lineLimit(1)
        } else {
            Text(model.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }

        if !model.warnings.isEmpty && !model.isMoving {
            Button("略過 \(model.warnings.count) 項") {
                model.showWarnings = true
            }
            .controlSize(.small)
            .fixedSize()
        }

        if model.lastOutcome != nil && !model.busy {
            Button("上次結果") {
                model.showReport = true
            }
            .controlSize(.small)
            .fixedSize()
        }
    }

    private var footerSelectionText: some View {
        Text(selectionSummaryText)
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private var footerPrimaryButton: some View {
        Button("預覽並移至垃圾桶…", systemImage: "trash") {
            model.openReview()
        }
        .buttonStyle(.borderedProminent)
        .tint(model.requiresExtraConfirmation ? CenterTheme.reviewForeground : CenterTheme.brandPrimary)
        .disabled(model.selectedItems.isEmpty || model.busy)
        .fixedSize()
        .layoutPriority(2)
        .accessibilityIdentifier("center.footer.primary")
    }

    private var selectionSummaryText: String {
        let total = model.selectedItems.count
        let reviewCount = model.selectedReviewItems.count
        let bytesText = formatBytes(model.selectedEstimatedBytes)
        if reviewCount > 0 {
            return "已選 \(total) 項（含 \(reviewCount) 覆核）· \(bytesText)"
        }
        return "已選 \(total) 項 · \(bytesText)"
    }
}
