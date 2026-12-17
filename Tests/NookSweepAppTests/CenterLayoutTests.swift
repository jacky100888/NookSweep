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
