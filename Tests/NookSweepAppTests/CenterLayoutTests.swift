import AppKit
import SwiftUI
import Testing
@testable import NookSweep
@testable import NookSweepCore

/// Tests pure layout without opening windows, touching the desktop or using the live home directory.
@Test @MainActor func centerFitsCompactAndStandardContentAreas() async throws {
    _ = NSApplication.shared
    let sample = makeCenterItem(title: "Sample", path: "/Sample/cache", tier: .priority)
    let review = makeCenterItem(source: .application, safety: .review, title: "Lark", path: "/Sample/log", tier: .lark)
    let actor = FakeCenterEngine()
    await actor.setScanHandler { _, _, _, _ in
        CenterPreview(items: [sample, review], warnings: ["範例警告"], inspectedCount: 2)
    }
    let model = makeTestCenterModel(engine: actor)
    func verify<V: View>(_ view: V, width: CGFloat, height: CGFloat) {
        let controller = NSHostingController(rootView: view)
        let result = controller.sizeThatFits(in: NSSize(width: width, height: height))
        #expect(result.width > 0 && result.width <= width + 1)
        #expect(result.height > 0 && result.height <= height + 1)
    }
    verify(CenterView(model: model), width: 760, height: 590)
    model.startScan()
    try await awaitCenterIdle(model)
    model.selectVisibleRecommended()
    model.toggleSelection(review.id)
    model.query = "Lark"
    #expect(model.hiddenSelectionCount == 1)
    for scheme in [ColorScheme.light, .dark] {
        for width: CGFloat in [436, 760, 940] {
            verify(CenterView(model: model).environment(\.colorScheme, scheme), width: width, height: 590)
        }
    }
    verify(CenterReviewSheet(model: model), width: 660, height: 590)
    verify(CenterScopeSheet(model: model), width: 620, height: 590)
    verify(IndexGuideSheet(model: model), width: 650, height: 590)
    #expect(AppIcon.menuBarImage.isTemplate)
    #expect(AppIcon.menuBarImage.size == NSSize(width: 18, height: 18))
}

@MainActor
private func makeOffscreenToolbarWindow<V: View>(
    rootView: V,
    contentLayoutSize: NSSize
) -> NSWindow {
    _ = NSApplication.shared
    let hosting = NSHostingController(rootView: rootView)
    let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: contentLayoutSize),
        styleMask: style,
        backing: .buffered,
        defer: false
    )
    window.titleVisibility = .hidden
    window.toolbarStyle = .unified
    window.toolbar = NSToolbar(identifier: "CenterLayoutOffscreenToolbar")
    window.contentViewController = hosting

    let toolbarHeight = max(0, window.frame.height - window.contentLayoutRect.height)
    window.setFrame(
        NSRect(
            x: 0,
            y: 0,
            width: contentLayoutSize.width,
            height: contentLayoutSize.height + toolbarHeight
        ),
        display: false
    )
    window.layoutIfNeeded()
    window.contentView?.layoutSubtreeIfNeeded()
    return window
}

@MainActor
private func settleOffscreenWindow(_ window: NSWindow, expectInspectorOpen: Bool = false) async throws {
    let deadline = Date().addingTimeInterval(1.5)
    var previousFrames: [NSRect] = []
    var stableTicks = 0
    while Date() < deadline {
        try await Task.sleep(for: .milliseconds(35))
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        guard let contentView = window.contentView else { break }
        let splits = collectSubviews(in: contentView).compactMap { $0 as? NSSplitView }
        let frames = splits.flatMap { [$0.convert($0.bounds, to: nil)] + $0.arrangedSubviews.map(\.frame) }
        let inspectorSettled: Bool
        if expectInspectorOpen {
            inspectorSettled = splits.contains { split in
                split.arrangedSubviews.count >= 2 &&
                split.arrangedSubviews.last.map { $0.frame.width >= 239 && $0.frame.width <= 301 } == true
            }
        } else {
            inspectorSettled = true
        }
        if inspectorSettled && frames == previousFrames {
            stableTicks += 1
            if stableTicks >= 2 { return }
        } else {
            stableTicks = 0
            previousFrames = frames
        }
    }
}

@MainActor
private func collectSubviews(in root: NSView) -> [NSView] {
    var result: [NSView] = []
    var stack: [NSView] = [root]
    while let view = stack.popLast() {
        result.append(view)
        stack.append(contentsOf: view.subviews)
    }
    return result
}

@MainActor
private func horizontalClippingScrollViews(in root: NSView) -> [(frame: NSRect, docWidth: CGFloat, clipWidth: CGFloat)] {
    collectSubviews(in: root).compactMap { view in
        guard let scroll = view as? NSScrollView,
              let doc = scroll.documentView,
              doc.frame.width > scroll.contentView.bounds.width + 1 else {
            return nil
        }
        return (scroll.convert(scroll.bounds, to: nil), doc.frame.width, scroll.contentView.bounds.width)
    }
}

@MainActor
private func assertWindowGeometryFits(
    _ window: NSWindow,
    context: String,
    sourceLocation: SourceLocation = #_sourceLocation
) throws {
    let contentView = try #require(window.contentView, sourceLocation: sourceLocation)
    let bounds = contentView.bounds
    let layoutRect = window.contentLayoutRect

    let splitViews = collectSubviews(in: contentView).compactMap { $0 as? NSSplitView }
    try #require(!splitViews.isEmpty, "\(context)：應包含 NavigationSplitView 底層 NSSplitView", sourceLocation: sourceLocation)

    for split in splitViews {
        let frame = split.convert(split.bounds, to: nil)
        #expect(
            frame.minY >= -0.5 && frame.maxY <= bounds.height + 0.5,
            "\(context)：NSSplitView 垂直超出視窗（底部會被截斷）frame=\(frame) bounds=\(bounds) layoutRect=\(layoutRect)",
            sourceLocation: sourceLocation
        )
        #expect(
            frame.minX >= -0.5 && frame.maxX <= bounds.width + 0.5,
            "\(context)：NSSplitView 水平超出視窗 frame=\(frame) bounds=\(bounds)",
            sourceLocation: sourceLocation
        )
    }

    // Sidebar 底部按鈕（使用說明）與任何可見 AppKit 按鈕皆不可被裁切出視窗底界或左右界。
    let buttons = collectSubviews(in: contentView).compactMap { $0 as? NSButton }
    for button in buttons where !button.isHidden && button.bounds.width > 0 && button.bounds.height > 0 {
        let frame = button.convert(button.bounds, to: nil)
        #expect(
            frame.minY >= -0.5 && frame.maxY <= bounds.height + 0.5,
            "\(context)：按鈕垂直被截斷 frame=\(frame) bounds=\(bounds) layoutRect=\(layoutRect)",
            sourceLocation: sourceLocation
        )
        #expect(
            frame.minX >= -0.5 && frame.maxX <= bounds.width + 0.5,
            "\(context)：按鈕水平超出視窗 frame=\(frame) bounds=\(bounds)",
            sourceLocation: sourceLocation
        )
    }

    // KPI 篩選條與主工作區不得出現會把「受保護」等控制項藏進隱形水平捲動的 NSScrollView。
    let clippedHorizontal = horizontalClippingScrollViews(in: contentView)
    #expect(
        clippedHorizontal.isEmpty,
        "\(context)：偵測到水平截斷的捲動容器（如 KPI 篩選列被截斷）\(clippedHorizontal)",
        sourceLocation: sourceLocation
    )
}

@Test @MainActor func minimumToolbarWindowKeepsSidebarFooterAndFourKPIsVisibleAcrossResizeAndInspector() async throws {
    let chrome = makeCenterItem(
        source: .application,
        safety: .safe,
        title: "Chrome Default Cache",
        detail: "至少 7 天未修改，移入垃圾桶後可能需要重建或重新下載。",
        path: "/QA/Chrome/Cache",
        bytes: 12_600_000,
        tier: .priority
    )
    let lark = makeCenterItem(
        source: .application,
        safety: .review,
        title: "Lark aha Code Cache",
        detail: "至少 7 天未修改，移入垃圾桶後可能需要重建或重新下載。",
        path: "/QA/Lark/Code Cache",
        bytes: 8_400_000,
        tier: .lark
    )
    let npm = makeCenterItem(
        source: .development,
        safety: .safe,
        title: "npm content-v2",
        detail: "至少 7 天未修改",
        path: "/QA/npm",
        bytes: 4_200_000,
        tier: .priority
    )
    let codex = makeCenterItem(
        source: .ai,
        safety: .safe,
        title: "Codex Cache",
        detail: "至少 7 天未修改",
        path: "/QA/codex",
        bytes: 3_100_000,
        category: .aiCaches,
        aiMetadata: AIItemMetadata(toolID: "codex", kind: .cache, title: "Codex Cache")
    )
    let active = makeCenterItem(
        source: .application,
        safety: .protected,
        title: "ExampleActive",
        detail: "最近仍有使用，暫不清理",
        path: "/QA/active",
        bytes: 1_000_000,
        state: .recent
    )
    let codegraph = makeCenterItem(
        source: .index,
        safety: .protected,
        title: "CodeGraph 索引",
        detail: "CodeGraph 索引僅提供唯讀引導，不量測、移動或刪除。",
        path: "/QA/work/.codegraph",
        bytes: nil,
        modified: nil,
        fileCount: nil,
        state: .blocked("索引受保護")
    )

    let actor = FakeCenterEngine()
    await actor.setScanHandler { _, _, _, _ in
        CenterPreview(items: [chrome, lark, npm, codex, active, codegraph], warnings: ["範例警告"], inspectedCount: 6)
    }

    let center = makeTestCenterModel(engine: actor)
    let monitor = StatusModel()
    monitor.pause()
    let updates = AppUpdateModel(currentVersion: nil)
    let applications = ApplicationsModel(automaticallyScans: false)

    // 1. Sidebar 自身最小高度不可超過 640（留給安全區域與更新提示空間）
    let sidebarMin = NSHostingController(rootView: SidebarView(model: center)).sizeThatFits(in: .zero)
    #expect(sidebarMin.height <= 560, "SidebarView 最小高度過高導致壓出 980×640 視窗底部：\(sidebarMin)")

    // 2. 980×640 內容（含 unified toolbar 980×692）空白態
    let root = ContentView(
        monitor: monitor,
        updates: updates,
        center: center,
        applications: applications
    ).environment(\.colorScheme, .dark)

    let window = makeOffscreenToolbarWindow(rootView: root, contentLayoutSize: NSSize(width: 980, height: 640))
    defer { window.orderOut(nil) }
    try await settleOffscreenWindow(window)
    try assertWindowGeometryFits(window, context: "980×640 空白態")

    // 3. 掃描結果＋選取＋展開右側 Inspector（中央約 513 pt）
    center.startScan()
    try await awaitCenterIdle(center)
    center.selectVisibleRecommended()
    center.toggleSelection(lark.id)
    center.focusedID = lark.id
    center.showDetails = true
    try await settleOffscreenWindow(window, expectInspectorOpen: true)
    try assertWindowGeometryFits(window, context: "980×640 結果態＋展開 Inspector")

    // 4. 放大到 1151×787 再縮回 980×692（980×640 內容），確認不復發截斷
    let toolbarHeight = max(0, window.frame.height - window.contentLayoutRect.height)
    window.setFrame(NSRect(x: 0, y: 0, width: 1151, height: 787), display: false)
    try await settleOffscreenWindow(window, expectInspectorOpen: true)
    try assertWindowGeometryFits(window, context: "1151×787 寬版＋Inspector")

    window.setFrame(NSRect(x: 0, y: 0, width: 980, height: 640 + toolbarHeight), display: false)
    try await settleOffscreenWindow(window, expectInspectorOpen: true)
    try assertWindowGeometryFits(window, context: "縮回 980×640 結果態＋Inspector")

    // 5. 同時顯示頂部更新通知條（UpdateNoticeView）時，980×640 視窗底部仍不可截斷
    let suiteName = "NookSweep-LayoutUpdateNotice-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    defaults.set("v2.1.0", forKey: "updates.latestTag")
    let updatesVisible = AppUpdateModel(defaults: defaults, currentVersion: "2.0.0")
    try #require(updatesVisible.showsUpdateNotice)

    let rootWithNotice = ContentView(
        monitor: monitor,
        updates: updatesVisible,
        center: center,
        applications: applications
    ).environment(\.colorScheme, .dark)
    let noticeWindow = makeOffscreenToolbarWindow(rootView: rootWithNotice, contentLayoutSize: NSSize(width: 980, height: 640))
    defer { noticeWindow.orderOut(nil) }
    try await settleOffscreenWindow(noticeWindow, expectInspectorOpen: true)
    try assertWindowGeometryFits(noticeWindow, context: "980×640 顯示更新通知＋Inspector")
}
