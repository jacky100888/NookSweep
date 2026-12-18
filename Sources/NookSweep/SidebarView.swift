import AppKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var model: CenterModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: AppIcon.image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("NookSweep")
                        .font(.headline)
                    Text("先看清楚，再騰出空間")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            List(AppSection.allCases, selection: $model.section) { section in
                Label(section.rawValue, systemImage: section.symbol)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .frame(minHeight: 96, maxHeight: .infinity)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Label("這部 Mac", systemImage: "internaldrive")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)

                if let disk = model.disk {
                    ProgressView(value: disk.fraction)
                        .tint(CenterTheme.brandPrimary)
                    Text("\(formatBytes(disk.available)) 可用")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                    Text("容量 \(formatBytes(disk.total)) · 含系統可回收空間")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else {
                    Text("無法讀取磁碟容量")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Divider()

                Label("僅移至系統垃圾桶", systemImage: "checkmark.shield.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CenterTheme.safeForeground)
                    .lineLimit(1)
                Text("本機只讀掃描 · 不需管理員權限")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                Button("使用說明", systemImage: "questionmark.circle") {
                    openWindow(id: "help")
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .lineLimit(1)
                .accessibilityIdentifier("sidebar.help")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }
}
