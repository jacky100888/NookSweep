import SwiftUI

@MainActor
final class HelpModel: ObservableObject {
    @Published var topic: HelpTopic? = .start
}

struct HelpSection: Identifiable {
    let title: String
    let body: String
    var id: String { title }
}

enum HelpTopic: String, CaseIterable, Identifiable {
    case start = "開始使用"
    case cleaning = "清理中心與規則"
    case applications = "軟體移除"
    case permissions = "權限與還原"
    case status = "即時狀態"
    case updates = "更新與版本"

    var id: Self { self }
    var symbol: String {
        switch self {
        case .start: "hand.wave"
        case .cleaning: "sparkles"
        case .applications: "app.badge"
        case .permissions: "checkmark.shield"
        case .status: "waveform.path.ecg"
        case .updates: "arrow.down.circle"
        }
    }
    var introduction: String {
        switch self {
        case .start: "先看清楚，再騰出空間；單一清理中心一次掃描、逐項覆核、只移至垃圾桶。"
        case .cleaning: "了解清理中心的來源規則、安全分級、AI 選項與只讀索引引導。"
        case .applications: "預覽 App 與相關資料，再選擇移除方式。"
        case .permissions: "分清楚授權與檔案權限，並保留還原所需的資訊。"
        case .status: "查看這部 Mac 的實際讀值與短期趨勢。"
        case .updates: "檢查正式版本，前往 GitHub 下載更新。"
        }
    }
    var sections: [HelpSection] {
        switch self {
        case .start:
            [HelpSection(title: "1. 極簡 3 入口與一次掃描", body: "側欄僅保留「清理中心」、「即時狀態」與「軟體移除」，開啟主視窗預設進入清理中心。先依需要在工具列「掃描範圍」指定工作根、發佈專案或進階開關，再按「開始掃描」（⌘R）。掃描只會讀取資料，可隨時取消；點選任何項目可在右側資訊欄查看完整路徑、關聯路徑與保留原因。"),
             HelpSection(title: "2. 篩選與安全選取", body: "掃描結果預設空選。頂部 KPI 膠囊可依「可回收」、「需覆核」、「受保護」即時篩選並保留既有選取；「選取可回收建議項」只會勾選當前可見的低風險「可回收」項目。Lark、node_modules、發佈與模擬器、AI 舊對話與工作副本至少列為「需覆核」，只能逐項手選。若篩選外仍有已選項目，頁面會以琥珀色提示條提醒。"),
             HelpSection(title: "3. 統一覆核與移至垃圾桶", body: "按「預覽並移至垃圾桶…」開啟統一覆核視窗，列出所有選取項目、完整路徑、關聯路徑與風險說明。每筆「需覆核」項目都須在確認頁逐一勾選並完成額外同意，取消或切換導覽不會殘留確認狀態。確認後會逐筆重新驗證再移至系統垃圾桶，不會永久刪除或清空垃圾桶；清空垃圾桶後才會實際釋放磁碟空間。")]
        case .cleaning:
            [HelpSection(title: "應用程式規則（含 Lark）", body: "共用規則涵蓋一般應用程式快取（閒置 7 天+）、舊記錄檔（閒置 30 天+）、Chrome 網頁與程式碼快取，以及 Lark 安全白名單規則。Lark 僅開放確認比已安裝版本舊且無待更新的更新包、舊日誌與可重建快取，絕不碰帳號、登入狀態與聊天資料庫；執行中或版本不明時一律保留。"),
             HelpSection(title: "開發與建置（含工作根）", body: "涵蓋 Xcode DerivedData、Gradle transforms、IntelliJ 索引與 npm／pip／uv 套件快取。加入家目錄內的一或多個工作根後，可檢查具 pom.xml 的 Maven target 標準產物與具相符 package-lock.json 的 node_modules（保留自訂腳本、受 Git 追蹤檔與工作副本）。node_modules 列為需覆核，清理後需重新安裝套件。"),
             HelpSection(title: "AI 工具資料（快取、版本、舊對話與工作副本）", body: "統一列出 Codex、Claude、Cursor、Gemini、ChatGPT 與 OpenCode 的可辨識項目，可在「AI 進階設定」依工具、資料類型、15／30／60 天歷史日期篩選或依工具分組。舊對話須先開啟「允許 AI 舊對話 30天+」才可手選（Codex 索引對話永遠保留）；工作副本預設僅整理乾淨且已合併項目，開啟「手動覆核工作副本」後可預覽含變更或未合併內容，移至垃圾桶前會在原儲存庫建立只新增的 refs/nooksweep/recovery/<uuid> 保留參照。"),
             HelpSection(title: "發佈與模擬器（獨立高風險範圍）", body: "在「掃描範圍」另行指定發佈專案（僅限標準輸出路徑之 APK／AAB／IPA）或獨立開啟 Xcode Archives、iOS 模擬器快取與 Android cache.img（保留裝置本體與個人資料）。所有項目均列為需覆核，移動前請先備份簽章產物與 dSYM，並關閉模擬器與建置工具。"),
             HelpSection(title: "可延伸索引管理（只讀引導，含 CodeGraph）", body: "CodeGraph 等開發工具索引屬於「受保護」唯讀項目，永遠不可選取、不遞迴量測、不核發清理票證、不執行任何重建指令。已授權工作根內偵測到索引時會顯示受保護位置與行內「開啟只讀引導」按鈕；即使未掃到實體，也可隨時從工具列「索引引導」開啟人工核對清單。"),
             HelpSection(title: "變更範圍或授權與執行中程序", body: "變更工作根、發佈專案、高風險開關或 AI 授權時，會立即清空舊預覽、選取與確認狀態，避免殘留失效條件。關閉桌面視窗不等於結束背景程式或 CLI；執行中的應用程式與 AI 工具資料會自動保留，請完整結束後重新掃描。")]
        case .applications:
            [HelpSection(title: "預覽與相關資料", body: "掃描 /Applications 與個人 Applications，包含一層子資料夾。選取 App 後可查看名稱、版本、大小與路徑。相關資料可能包含設定、登入狀態與使用者內容，預設全部保留，請確認備份後再選填。"),
             HelpSection(title: "執行中的 App", body: "可在確認視窗選「結束並移到垃圾桶」或「強制結束並移到垃圾桶」，不用手動先關閉。強制結束會遺失未儲存內容；無法結束、再次啟動或內容已改變時會保留。Apple 系統 App 與 NookSweep 自身受保護。"),
             HelpSection(title: "系統搬移與驗證", body: "確認後先嘗試系統搬移，遭權限拒絕時再請 Finder 處理同一個已確認項目。首次可能要求允許 NookSweep 控制 Finder；若拒絕，可在「隱私權與安全性 → 自動化」調整。需要管理員驗證時，請在系統視窗完成或取消；系統仍可拒絕受保護的項目。App 未移除時，選填的相關資料會保留。權限失敗會列出錯誤來源與代碼；NookSweep 不會儲存管理員密碼。"),
             HelpSection(title: "含系統服務的工具", body: "VPN、防毒或含系統服務的 App，應使用官方移除程式處理服務、網路設定與管理員驗證。只移走 App 不等於完整解除安裝；強制結束也不會繞過 macOS 權限。")]
        case .permissions:
            [HelpSection(title: "App 管理與管理員權限不同", body: "「系統設定 → 隱私權與安全性 → App 管理」允許 NookSweep 更新或移除其他 App，但不會授予管理員身分。檔案擁有者、存取權限或系統保護仍可能拒絕操作；可在 Finder 選取項目後按 ⌘⌫，依系統提示驗證，或使用官方移除程式。"),
             HelpSection(title: "找不到 NookSweep 或仍看到警告", body: "權限結果提供目前 App 路徑與複製、Finder 定位按鈕。在 App 管理按「＋」後，可按 ⌘⇧G 貼上路徑選取。結果提示是上次操作記錄，調整授權後請重新掃描再重試；更新或搬動程式後，系統可能要求重新允許。"),
             HelpSection(title: "從垃圾桶還原", body: "先停止相關 App 與建置工具，再依結果頁的還原對照路徑將項目與關聯目錄放回原始路徑；若已有同名資料，先確認要保留的版本。工作副本須保留原儲存庫、先重建缺少的父目錄，再將工作區與 Git 管理目錄一併放回原位。垃圾桶清空後無法由本工具復原。")]
        case .status:
            [HelpSection(title: "讀值與取樣", body: "CPU、記憶體、磁碟、網路與電池由系統 API 取樣，每 2 秒更新。CPU 與網路首次需等第二次取樣；無法取得的項目會標示，不用模擬數值代替。熱狀態是系統等級，不是攝氏溫度。"),
             HelpSection(title: "趨勢與選單列", body: "主視窗與選單列「清隅光弧」單色圖示共用資料，可暫停、繼續或手動更新。Dock 不顯示 NookSweep，可從選單列開啟主視窗。高記憶體程序的駐留記憶體可能包含共用頁面，不能直接加總；磁碟可用量包含系統可回收空間。"),
             HelpSection(title: "登入時啟動", body: "在選單列面板切換「登入時啟動」，設定下次登入 Mac 時是否自動開啟；預設不會自動註冊。開關讀取系統狀態，若顯示尚未獲准，請按「開啟登入項目設定」允許 NookSweep；變更失敗會顯示錯誤並保留實際狀態。建議先將 App 放入「應用程式」再設定，也可隨時關閉。"),
             HelpSection(title: "關閉視窗後", body: "關閉主視窗後仍可從選單列開啟主視窗、閱讀說明與查看更新。要停止整個程式，請選「結束 NookSweep」。")]
        case .updates: []
        }
    }
}
