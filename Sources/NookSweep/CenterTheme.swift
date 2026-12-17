import AppKit
import Foundation
import NookSweepCore
import SwiftUI

enum CenterTheme {
    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    static let brandPrimary = adaptive(
        light: NSColor(srgbRed: 0.059, green: 0.431, blue: 0.471, alpha: 1.0), // #0F6E78
        dark: NSColor(srgbRed: 0.184, green: 0.702, blue: 0.737, alpha: 1.0)   // #2FB3BC
    )

    static let brandSoftTint = adaptive(
        light: NSColor(srgbRed: 0.906, green: 0.953, blue: 0.957, alpha: 1.0), // #E7F3F4
        dark: NSColor(srgbRed: 0.090, green: 0.204, blue: 0.220, alpha: 1.0)   // #173438
    )

    static let safeForeground = adaptive(
        light: NSColor(srgbRed: 0.078, green: 0.424, blue: 0.263, alpha: 1.0), // #146C43
        dark: NSColor(srgbRed: 0.290, green: 0.871, blue: 0.588, alpha: 1.0)   // #4ADE96
    )

    static let safeBackground = adaptive(
        light: NSColor(srgbRed: 0.902, green: 0.961, blue: 0.925, alpha: 1.0), // #E6F5EC
        dark: NSColor(srgbRed: 0.086, green: 0.212, blue: 0.157, alpha: 1.0)   // #163628
    )

    static let reviewForeground = adaptive(
        light: NSColor(srgbRed: 0.604, green: 0.357, blue: 0.000, alpha: 1.0), // #9A5B00
        dark: NSColor(srgbRed: 0.984, green: 0.749, blue: 0.302, alpha: 1.0)   // #FBBF4D
    )

    static let reviewBackground = adaptive(
        light: NSColor(srgbRed: 0.996, green: 0.953, blue: 0.863, alpha: 1.0), // #FEF3DC
        dark: NSColor(srgbRed: 0.227, green: 0.169, blue: 0.071, alpha: 1.0)   // #3A2B12
    )

    static let protectedForeground = adaptive(
        light: NSColor(srgbRed: 0.294, green: 0.333, blue: 0.388, alpha: 1.0), // #4B5563
        dark: NSColor(srgbRed: 0.612, green: 0.651, blue: 0.710, alpha: 1.0)   // #9CA6B5
    )

    static let protectedBackground = adaptive(
        light: NSColor(srgbRed: 0.925, green: 0.937, blue: 0.953, alpha: 1.0), // #ECEFF3
        dark: NSColor(srgbRed: 0.184, green: 0.204, blue: 0.239, alpha: 1.0)   // #2F343D
    )

    static let elevatedSurface = adaptive(
        light: NSColor(srgbRed: 0.976, green: 0.980, blue: 0.984, alpha: 1.0), // #F9FAFB
        dark: NSColor(srgbRed: 0.157, green: 0.173, blue: 0.196, alpha: 1.0)   // #282C32
    )

    static func foreground(for safety: CenterSafety) -> Color {
        switch safety {
        case .safe: safeForeground
        case .review: reviewForeground
        case .protected: protectedForeground
        }
    }

    static func background(for safety: CenterSafety) -> Color {
        switch safety {
        case .safe: safeBackground
        case .review: reviewBackground
        case .protected: protectedBackground
        }
    }

    static func symbol(for safety: CenterSafety) -> String {
        switch safety {
        case .safe: "checkmark.shield.fill"
        case .review: "exclamationmark.shield.fill"
        case .protected: "lock.shield.fill"
        }
    }

    static func symbol(for source: CenterSource) -> String {
        switch source {
        case .application: "square.grid.2x2"
        case .development: "hammer"
        case .ai: "sparkles"
        case .release: "shippingbox"
        case .index: "shield.lefthalf.filled"
        }
    }
}

struct SafetyBadge: View {
    let safety: CenterSafety

    var body: some View {
        Label(safety.rawValue, systemImage: CenterTheme.symbol(for: safety))
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(CenterTheme.foreground(for: safety))
            .background(CenterTheme.background(for: safety), in: Capsule())
    }
}

struct DiskInfo: Equatable, Sendable {
    let total: Int64
    let available: Int64
    var used: Int64 { max(0, total - available) }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

func formatBytes(_ value: Int64) -> String {
    value == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
}
