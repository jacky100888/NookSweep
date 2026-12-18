import AppKit
import NookSweepCore
import SwiftUI

struct ContentView: View {
    @StateObject private var center: CenterModel
    @StateObject private var applications: ApplicationsModel
    @ObservedObject var monitor: StatusModel
    @ObservedObject var updates: AppUpdateModel

    init(
        monitor: StatusModel,
        updates: AppUpdateModel,
        center: @autoclosure @escaping () -> CenterModel = CenterModel(engine: CenterEngine()),
        applications: @autoclosure @escaping () -> ApplicationsModel = ApplicationsModel(automaticallyScans: false)
    ) {
        self.monitor = monitor
        self.updates = updates
        _center = StateObject(wrappedValue: center())
        _applications = StateObject(wrappedValue: applications())
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(model: center)
                .navigationSplitViewColumnWidth(min: 196, ideal: 210, max: 244)
                .disabled(center.isMoving || applications.isRemoving)
        } detail: {
            switch center.section ?? .center {
            case .center:
                CenterView(model: center)
            case .status:
                StatusView(model: monitor)
            case .applications:
                ApplicationsView(model: applications)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            UpdateNoticeView(model: updates)
        }
        .frame(minWidth: 980, minHeight: 640)
        .task {
            updates.checkForUpdates(automatic: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            updates.checkForUpdates(automatic: true)
        }
        .onChange(of: center.section) { _, newValue in
            center.handleSectionChange(to: newValue)
            if newValue != .applications {
                applications.cancelScan()
            }
            if newValue == .applications, applications.applications.isEmpty, !applications.busy {
                applications.startScan()
            }
        }
    }
}
