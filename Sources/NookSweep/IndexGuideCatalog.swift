import Foundation
import NookSweepCore

struct IndexGuideStep: Identifiable, Equatable, Sendable {
    let id: Int
    let title: String
    let detail: String
    let stopCondition: String
}

struct IndexGuideProfile: Identifiable, Equatable, Sendable {
    let id: String
    let toolName: String
    let markerNames: [String]
    let symbol: String
    let subtitle: String
    let safetyNotice: String
    let steps: [IndexGuideStep]

    func matches(_ item: CenterItem) -> Bool {
        guard item.source == .index else { return false }
        let lowerTitle = item.title.lowercased()
        let lowerPath = item.url.path.lowercased()
        if lowerTitle.contains(toolName.lowercased()) || lowerPath.contains(toolName.lowercased()) {
            return true
        }
        return markerNames.contains { marker in
            let lowerMarker = marker.lowercased()
            return lowerTitle.contains(lowerMarker) || lowerPath.contains(lowerMarker)
        }
    }

    static let codeGraph = IndexGuideProfile(
        id: "codegraph",
        toolName: "CodeGraph",
        markerNames: [".codegraph"],
        symbol: "shield.lefthalf.filled",
        subtitle: "只讀人工核對清單 · 絕不執行指令、絕不修改或刪除 .codegraph",
        safetyNotice: "本引導為可延伸的開發工具索引只讀核對模組。勾選僅供人工追蹤進度，NookSweep 不遞迴量測索引、不核發清理票證、不啟動任何重建命令；條件不足時保留原狀即為安全結果。",
        steps: [
            IndexGuideStep(
                id: 1,
                title: "確認停止所有重建與索引程序",
                detail: "開始前先確認沒有進行中的 CodeGraph 重建、背景監控、編輯器索引器或排程正在讀寫 .codegraph。",
                stopCondition: "若仍有背景重建或未知程序正在存取 .codegraph，請暫停這份核對，等現有工作自行結束。"
            ),
            IndexGuideStep(
                id: 2,
                title: "完整保留主專案、設定與既有舊索引",
                detail: "保留主專案原始碼、所有設定檔與目前運作中的舊索引；在完成全部驗證前，絕不先行刪除或覆蓋舊索引。",
                stopCondition: "若無法確認舊索引與設定檔皆已妥善保留，停止操作。"
            ),
            IndexGuideStep(
                id: 3,
                title: "明確排除非主線與暫存工作區",
                detail: "重建範圍須明確排除 _wt、.worktrees、各類暫存目錄與所有 Git worktree，避免將暫時副本重複納入索引造成膨脹。",
                stopCondition: "若無法確認排除規則已涵蓋 _wt、.worktrees、暫存目錄與 Git worktree，停止重建。"
            ),
            IndexGuideStep(
                id: 4,
                title: "僅用受信任工具在獨立位置建立精簡索引",
                detail: "只使用已驗證的受信任官方／既定索引工具，將新索引輸出至獨立位置，不直接覆寫現役目錄，也不執行未驗證腳本。",
                stopCondition: "若工具來源不明、版本不符或無法指定獨立位置，立即停止。"
            ),
            IndexGuideStep(
                id: 5,
                title: "切換前核對查詢、覆蓋率與回退方案",
                detail: "針對新索引抽樣驗證符號查詢正確性、關鍵模組檔案覆蓋率，並先確認切回舊索引的回退步驟可行後，才可切換。",
                stopCondition: "若查詢結果異常、覆蓋率明顯缺漏或缺少安全回退路徑，維持舊索引並停止切換。"
            ),
            IndexGuideStep(
                id: 6,
                title: "未達安全條件立即停止",
                detail: "本流程屬受保護人工核對引導；任一步驟條件不足時，保留原狀即為安全結果。NookSweep 不會執行任何指令，也不會刪除 .codegraph。",
                stopCondition: "任何異常或不確定狀態皆停止並保留既有索引。"
            )
        ]
    )
}

enum IndexGuideCatalog {
    static let profiles: [IndexGuideProfile] = [.codeGraph]

    static func profile(for id: String) -> IndexGuideProfile {
        profiles.first { $0.id == id } ?? .codeGraph
    }

    static func profile(for item: CenterItem) -> IndexGuideProfile {
        profiles.first { $0.matches(item) } ?? .codeGraph
    }
}
