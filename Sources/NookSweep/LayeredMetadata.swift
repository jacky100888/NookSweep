import Foundation
import NookSweepCore

struct LayeredTierInfo: Sendable {
    let tier: SweepTier
    let symbol: String
    let shortSummary: String
    let coveredScope: String
    let riskNotice: String
    let selectionPolicyText: String
    let allowsBatchSelect: Bool
    let isHighRisk: Bool

    static func info(for tier: SweepTier) -> LayeredTierInfo {
        switch tier {
        case .priority:
            return LayeredTierInfo(
                tier: .priority,
                symbol: "bolt.shield",
                shortSummary: "可安全重建的建置與套件快取，僅此層支援批次選取建議項。",
                coveredScope: "已加入工作根內具 pom.xml 的 Maven target 一般產物（保留自訂腳本、基準測試與受 Git 追蹤檔）、Chrome 網頁與 Code Cache、IntelliJ 索引、Xcode DerivedData、Gradle transforms，以及 npm／pip／uv 等套件快取。",
                riskNotice: "略過近期使用與受保護項目。請先停止建置並核對路徑，下次使用可能需要重建或重新下載。",
                selectionPolicyText: "僅本層標記為「建議清理」的項目支援批次選取，其餘項目維持保留。",
                allowsBatchSelect: true,
                isHighRisk: false
            )
        case .advanced:
            return LayeredTierInfo(
                tier: .advanced,
                symbol: "wrench.and.screwdriver",
                shortSummary: "可重裝的相依目錄與受保護工具引導，須逐項個別核對。",
                coveredScope: "家目錄下所選專案內，具 package.json 與相符 npm v2／v3 package-lock.json 的 node_modules；自動略過 _wt、.worktrees、暫存目錄與 Git worktree。",
                riskNotice: "絕不碰內嵌 Postgres、資料庫、Git 或工作副本；清理後需自行重新安裝套件。CodeGraph 索引受保護且絕不自動修改，請使用受保護精簡重建引導。",
                selectionPolicyText: "不提供批次選取，請確認對應專案已停止建置與編輯後逐項個別勾選。",
                allowsBatchSelect: false,
                isHighRisk: false
            )
        case .lark:
            return LayeredTierInfo(
                tier: .lark,
                symbol: "bubble.left.and.exclamationmark.bubble.right",
                shortSummary: "僅限過時更新包、舊日誌與可重建快取，絕不碰帳號與聊天資料。",
                coveredScope: "確認比已安裝版本舊且無待更新的更新包、sdk_storage/log 下舊 .log／.alaudalog、使用者設定檔內 Cache／Code Cache，以及輔助程序 fsCachedData。",
                riskNotice: "帳號、聊天資料庫、登入狀態與下載檔案絕不異動；版本不明或仍有待更新時自動保留。執行前請先完全結束 Lark。",
                selectionPolicyText: "不提供批次選取，須逐項確認保留說明後個別勾選。",
                allowsBatchSelect: false,
                isHighRisk: false
            )
        case .review:
            return LayeredTierInfo(
                tier: .review,
                symbol: "exclamationmark.shield",
                shortSummary: "發佈產物與模擬器／封存高風險項目，須另行啟用並逐項覆核。",
                coveredScope: "僅針對另行指定的「發佈專案」掃描 APK／AAB／IPA 發佈產物，以及您主動勾選啟用的 Xcode Archives、iOS 模擬器與 Android 模擬器明確單位（絕不搬移整個根目錄）。",
                riskNotice: "高風險！可能涉及 App 簽章與發佈封存、模擬器內測試資料與登入狀態。無法保證安全的項目會自動保留並說明官方管理步驟；操作前須完成額外高風險覆核確認。",
                selectionPolicyText: "禁止批次選取，須逐項個別勾選並完成額外高風險覆核確認。",
                allowsBatchSelect: false,
                isHighRisk: true
            )
        }
    }
}

struct CodeGraphGuideStep: Identifiable, Sendable {
    let id: Int
    let title: String
    let detail: String
    let stopCondition: String

    static let allSteps: [CodeGraphGuideStep] = [
        CodeGraphGuideStep(
            id: 1,
            title: "確認停止所有重建與索引程序",
            detail: "開始前先確認沒有進行中的 CodeGraph 重建、背景監控、編輯器索引器或排程正在讀寫 .codegraph。",
            stopCondition: "若仍有背景重建或未知程序正在存取 .codegraph，請暫停這份核對，等現有工作自行結束。"
        ),
        CodeGraphGuideStep(
            id: 2,
            title: "完整保留主專案、設定與既有舊索引",
            detail: "保留主專案原始碼、所有設定檔與目前運作中的舊索引；在完成全部驗證前，絕不先行刪除或覆蓋舊索引。",
            stopCondition: "若無法確認舊索引與設定檔皆已妥善保留，停止操作。"
        ),
        CodeGraphGuideStep(
            id: 3,
            title: "明確排除非主線與暫存工作區",
            detail: "重建範圍須明確排除 _wt、.worktrees、各類暫存目錄與所有 Git worktree，避免將暫時副本重複納入索引造成膨脹。",
            stopCondition: "若無法確認排除規則已涵蓋 _wt、.worktrees、暫存目錄與 Git worktree，停止重建。"
        ),
        CodeGraphGuideStep(
            id: 4,
            title: "僅用受信任工具在獨立位置建立精簡索引",
            detail: "只使用已驗證的受信任官方／既定索引工具，將新索引輸出至獨立位置，不直接覆寫現役目錄，也不執行未驗證腳本。",
            stopCondition: "若工具來源不明、版本不符或無法指定獨立位置，立即停止。"
        ),
        CodeGraphGuideStep(
            id: 5,
            title: "切換前核對查詢、覆蓋率與回退方案",
            detail: "針對新索引抽樣驗證符號查詢正確性、關鍵模組檔案覆蓋率，並先確認切回舊索引的回退步驟可行後，才可切換。",
            stopCondition: "若查詢結果異常、覆蓋率明顯缺漏或缺少安全回退路徑，維持舊索引並停止切換。"
        ),
        CodeGraphGuideStep(
            id: 6,
            title: "未達安全條件立即停止",
            detail: "本流程屬受保護人工核對引導；任一步驟條件不足時，保留原狀即為安全結果。NookSweep 不會執行任何指令，也不會刪除 .codegraph。",
            stopCondition: "任何異常或不確定狀態皆停止並保留既有索引。"
        )
    ]
}
