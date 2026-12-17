# NookSweep 2.0 — 視覺設計契約與系統規範（DESIGN.md）

> **文件狀態**：已完成 Stitch 原創畫面生成與視覺校驗（2026-12-17）
> **目標平台**：原生 macOS 14+（Sonoma / Sequoia）SwiftUI ＋ AppKit，全繁體中文（`zh-Hant-TW`）
> **基準視窗**：`minWidth: 980 pt, minHeight: 640 pt`（同時驗證亮色與暗色系統外觀）
> **實作規範**：本文件與 `stitch/` 下之原始畫面為唯一視覺契約；實作端（Gemini-Dev / Codex-Dev）須嚴格遵循本設計語言、色彩語意與 3 入口架構，不另開視覺風格。

---

## 1. 品牌視覺定位與改版核心（Visual Theme & Atmosphere）

- **產品理念**：「**先看清楚，再騰出空間**」（*Calm Nordic Precision Utility*）。
- **氣質方向**：貼近 Apple 第一方專業工具（如磁碟工具程式、系統資訊）的沉穩建築感與原生觸感。拒絕遊戲化霓虹儀表板、拒絕製造恐慌的紅色警報，也拒絕重複堆疊的清理分頁。所有版面透過原生半透明側欄材質、1px 細緻分隔線、等寬對齊數字（`monospacedDigit()`）與克制的語意色彩建立信任感。
- **1.x → 2.0 架構收斂契約**：
  1. **消除重複入口**：移除舊版分散的「分層清理」、「全部項目」、「應用程式快取」、「舊記錄檔」、「開發工具快取（一般快取／AI 工具清理）」多頁結構，收斂為**單一「清理中心」**。
  2. **極簡 3 入口側欄**：左側導覽僅保留 **清理中心**、**即時狀態**、**軟體移除**，搭配底部「這部 Mac」磁碟容量條、本機安全承諾與「使用說明」。
  3. **一次掃描、同一份結果**：單次只讀掃描產出統一清單，以「安全分級（可回收／需覆核／受保護）」、「來源」、「安全原因」與「搜尋／排序」即時篩選，統一選取、預覽與系統垃圾桶回收。
  4. **共用抽象設計**：
     - **Lark** 抽離為共用「應用程式規則（`應用程式規則 · Lark`）」來源之一，與瀏覽器、系統快取及舊日誌共享相同規則介面（僅清理確認過時之更新包、舊日誌與可重建快取，絕不碰帳號與聊天資料庫）。
     - **CodeGraph** 抽離為可延伸的「開發工具索引管理（`索引管理 · 只讀`）」模組，在清單中標示為 `受保護` 並提供行內與工具列的只讀精簡重建核對引導，絕不自動刪除或執行指令。

---

## 2. 色彩系統與亮暗模式語意對照（Color Palette & Roles）

所有色彩均設計為可平滑對應 macOS 14 系統動態外觀（Light / Dark Mode），以深海北歐青藍（Deep Nordic Teal）作為 2.0 全新品牌主色，取代 1.x 高飽和暖黃底色，僅在 Logo 菱星保留一抹內斂暖金致敬基因。

### 2.1 品牌主色與互動強調色
| 語意角色 | Light Mode | Dark Mode | 使用範圍 |
| :--- | :--- | :--- | :--- |
| **Brand Primary（深海北歐青）** | `#0F6E78` | `#2FB3BC` | 主要行動鈕（`開始掃描`、`預覽並移至垃圾桶…`）、啟用狀態篩選框、核取方塊強調色 |
| **Brand Hover / Pressed** | `#0B565E` | `#46C9D2` | 按鈕懸停與按下回饋 |
| **Brand Soft Tint** | `#E7F3F4` (`#0F6E78` 10%) | `#173438` (`#2FB3BC` 16%) | 作用中列高亮背景、KPI 選中底色、圖示柔色底板 |
| **Heritage Warm Spark（典藏暖金）** | `#C88A1E` | `#F6C86E` | 僅用於原創 Logo 右上星芒點綴，不濫用於一般視窗元件 |

### 2.2 原生 macOS 表面與材質階層
| 語意角色 | Light Mode | Dark Mode | SwiftUI / AppKit 對應 |
| :--- | :--- | :--- | :--- |
| **Window Canvas** | `#F7F8FA` | `#1C1E22` | `NSColor.windowBackgroundColor` |
| **Sidebar Vibrancy** | `#EEF1F4`（半透明） | `#22252A`（半透明） | `NavigationSplitView` 原生 `.sidebar` 材質 |
| **Primary Content Surface** | `#FFFFFF` | `#23262B` | `NSColor.controlBackgroundColor`（主內容與列表底） |
| **Elevated Panel / Inspector** | `#F9FAFB` | `#282C32` | 側邊 Inspector、來源預覽卡、覆核 Sheet 內容區塊 |
| **Inset Row Surface** | `#F4F6F8` | `#272A30` | 列表卡片／交替列底色 |
| **Hairline Divider / Stroke** | `#DCE1E7` | `#353A42` | `NSColor.separatorColor`（1px 實體細線） |

### 2.3 文字層級（WCAG AA / AAA 高可讀）
| 語意角色 | Light Mode | Dark Mode | 使用範圍 |
| :--- | :--- | :--- | :--- |
| **Primary Label** | `#161A1F` | `#F2F4F7` | 頁面標題、項目名稱、容量數字（對比度 ≥ 12:1） |
| **Secondary Label** | `#57606A` | `#A1AAB6` | 副標、來源標籤、安全原因摘要、修改日期 |
| **Tertiary / Disabled** | `#8C959F` | `#6E7785` | 停用控制項、欄位元資料標籤、輔助提示 |

### 2.4 三大安全分級語意（色彩＋SF Symbol＋繁中標籤並存）
任何狀態絕不單靠顏色傳達，必須同時搭配固定圖示與繁中標籤：

| 安全分級 | Light 文字／圖示 | Light 膠囊底 | Dark 文字／圖示 | Dark 膠囊底 | SF Symbol | 選取與操作政策 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **可回收** | `#146C43` | `#E6F5EC` | `#4ADE96` | `#163628` | `checkmark.shield.fill` | 符合閒置天數且可重建；允許「選取可回收建議項」批次勾選 |
| **需覆核** | `#9A5B00` | `#FEF3DC` | `#FBBF4D` | `#3A2B12` | `exclamationmark.shield.fill` | 禁止批次選取；僅允許逐項勾選，移至垃圾桶前必須經過統一覆核 Sheet 二次確認 |
| **受保護** | `#4B5563` | `#ECEFF3` | `#9CA6B5` | `#2F343D` | `lock.shield.fill` | 不可勾選（以鎖定圖示取代核取方塊），明確列出保護原因；索引類附只讀引導入口 |

---

## 3. 字體與數字排版規範（Typography & Tabular Precision）

- **介面字體**：原生 macOS 系統字體（`SF Pro` ＋ `PingFang TC`；HTML 參考稿以 `Inter` ＋ `Noto Sans TC` 近似呈現）。
- **路徑與參照字體**：`SF Mono`（`font(.system(.caption, design: .monospaced))`），用於所有檔案路徑、Git 保留參照（`refs/nooksweep/recovery/...`）與系統錯誤碼。
- **等寬數字規範**：所有容量（`2.84 GB`）、檔案數（`42,180`）、項目計數與日期（`2026/12/01`）全面啟用 `.monospacedDigit()`，且數值單位**嚴禁換行**（`fixedSize()` / `lineLimit(1)`）。

| 層級角色 | 字級與字重 | 行高 | 典型用途 |
| :--- | :--- | :--- | :--- |
| **Page Title** | `24 pt` Semibold | `30 pt` | 頂部頁面標題（`清理中心`） |
| **Empty Headline** | `22 pt` Semibold | `28 pt` | 空白態主標語（`讓 Mac 回到清爽節奏`） |
| **KPI Metric** | `13–14 pt` Semibold (`tabular-nums`) | `18 pt` | 單行緊湊 KPI 膠囊（`可回收 16 · 5.8 GB`） |
| **Inspector / Sheet Title** | `15–18 pt` Semibold | `22 pt` | 右側項目詳情標題、覆核視窗主標題 |
| **Row Title** | `13 pt` Medium | `18 pt` | 清理清單每列項目名稱 |
| **Controls & Filters** | `12 pt` Regular/Medium | `16 pt` | 搜尋框、來源／原因下拉選單、工具列與頁尾按鈕 |
| **Safety Reason / Caption** | `11.5 pt` Regular | `16 pt` | 單行安全原因、來源副標、頁尾掃描狀態 |
| **Monospace Path** | `11 pt` Regular (`SF Mono`) | `15 pt` | Inspector 與覆核清單之完整路徑（可選取複製） |

---

## 4. 980×640 原生佈局與空間密度契約（Layout Principles）

為確保視窗在最小基準 **`980 × 640 pt`** 開啟右側 Inspector 時依然零斷行、零擠壓、可同時瀏覽多筆結果（見 `stitch/02-cleanup-center-results-light.png` 優化校驗結果）：

1. **三欄比例分配**：
   - **左側導覽欄（Sidebar）**：`min: 196 pt`, `ideal: 210 pt`, `max: 244 pt`。
   - **中央主工作區（Detail Workspace）**：彈性寬度（收合 Inspector 時 `~770 pt`，展開時 `~518 pt`），固定切為四層垂直結構，絕不出現雙層捲軸：
     - **Toolbar（52 pt）**：右側固定 `掃描範圍（N）`、`索引引導`、`重新掃描（⌘R）`、`項目資訊（sidebar.right）`。
     - **單行 Header ＋ KPI 篩選條（52 pt）**：左側 `清理中心`，右側 4 顆單行互動式 KPI 膠囊（`全部`、`可回收`、`需覆核`、`受保護`），點擊即時過濾且**保留既有選取**。
     - **精簡兩列篩選與控制區（74 pt）**：
       - 第一列：搜尋欄 ＋ `來源：全部 ▾` ＋ `原因：全部 ▾` ＋ `大小 ↓ ▾` ＋ `AI 進階設定 ▾`。
       - 第二列：精簡勾選列（`允許 AI 舊對話 30天+`、`手動覆核工作副本`）靠左，`選取可回收建議項`、`取消全選` 靠右。
       - 條件式單行琥珀提示條：當存在篩選外已選項目時顯示（`另有 N 項已選取位於篩選外，移至垃圾桶時仍會包含`）。
     - **主內容列表（2-Line Native Inset Rows）**：
       - **關鍵防擠壓設計**：捨棄過窄的多欄表格，改採 **原生雙行 Inset 卡片／列結構**：
         - **第 1 行**：核取方塊（或受保護鎖頭）＋ 項目名稱 ＋ 單行安全分級膠囊（嚴禁換行）＋ 右側對齊日期與粗體等寬容量。
         - **第 2 行**：來源標籤（如 `應用程式規則 · Lark`、`AI 工具 · Codex`、`索引管理 · 只讀`）＋ 安全／保留原因單行摘要 ＋（受保護索引項專用）右側行內按鈕 `開啟只讀引導`。
     - **固定底部動作列（52 pt）**：左側顯示上次掃描狀態與 `略過 N 項警告` 膠囊鈕；右側顯示已選統計（含需覆核數量）與單行主按鈕 `預覽並移至垃圾桶…`。
   - **右側項目資訊欄（Trailing Inspector）**：`min: 240 pt`, `ideal: 256 pt`, `max: 300 pt`，預設點選項目即展開，可隨時收合。

---

## 5. 關鍵互動與安全動線契約（Component & Flow Contract）

### 5.1 空白態（Empty / Initial State）
- 參考：`stitch/01-cleanup-center-empty-light.png`
- 呈現全新「清隅光弧」徽標、主標題「讓 Mac 回到清爽節奏」、主按鈕 `開始掃描` 與次按鈕 `設定掃描範圍`。
- 下方以 4 張輕量對齊卡片預告統一掃描涵蓋的 4 大領域（應用程式規則〔含 Lark〕、開發與建置、AI 工具資料、索引管理只讀引導〔含 CodeGraph〕），讓使用者首次開啟即理解 2.0 不再有重複清理頁面。

### 5.2 結果態與多維篩選（Results State）
- 參考：`stitch/02-cleanup-center-results-light.png`
- **來源篩選清單**：`全部來源`、`應用程式規則`（含瀏覽器、系統快取、舊日誌、Lark）、`開發與建置`（Xcode、Maven、Gradle、`node_modules`、套件快取）、`AI 工具`（Codex、Claude、Cursor、OpenCode）、`發佈與模擬器`、`索引管理（只讀）`。
- **原因篩選清單**：`全部原因`、`閒置達標可重建`、`需逐項風險覆核`、`程序執行中保留`、`近期使用保留`、`受保護資料或索引`。
- **掃描範圍設定（Popover / Drawer）**：由工具列 `掃描範圍（N）` 觸發，集中管理工作根（Maven `target` / `node_modules`）、發佈專案（APK/AAB/IPA）與高風險開關（Xcode Archives / iOS 模擬器 / Android 模擬器）；範圍異動即清空舊預覽與選取。

### 5.3 統一覆核與回收動線（Dark Mode 驗證）
- 參考：`stitch/03-cleanup-center-review-dark.png`
- 按下底部 `預覽並移至垃圾桶…` 開啟統一覆核 Sheet：
  - 清楚分群顯示 **可回收（安全重建）** 與 **需覆核（高風險／AI 歷史／工作副本）**。
  - 每筆附完整 `SF Mono` 路徑與容量；若含手動工作副本，顯示醒目琥珀色提醒，說明將自動建立只新增之 `refs/nooksweep/recovery/<uuid>` Git 保留參照與完整還原方式。
  - 含任何 `需覆核` 項目時，須明確勾選「我已停止相關建置、編輯器與 AI 工作，確認將以上項目移至系統垃圾桶」才啟用最終確認鈕。
  - 頁尾左側附 `查看受保護項目（如 CodeGraph 索引引導）` 輔助入口；僅執行系統垃圾桶搬移，絕不永久刪除。

### 5.4 原創品牌 Logo 與多尺寸 AppKit 規範
- 參考：`stitch/04-brand-logo-icon-system.png` 及完整座標規格檔 `LOGO-SPEC.md`。
- 採用原創「**清隅光弧（Nook Aperture）**」100% 純 `NSBezierPath` 幾何建構，涵蓋 `1024px → 16px` 分級簡化與 `18×18 pt` 原生選單列 `isTemplate = true` 單色輪廓。

---

## 6. Stitch 專案與交付檔案清冊（Design Provenance）

- **Stitch Project**：`projects/6531101231883558800`（NookSweep 2.0 — 單一清理中心與品牌標誌重設計）
- **Stitch Design System**：`assets/8c4966cd03d54ab0ae66dbd607a34026`（由本 `DESIGN.md` 上傳建立）
- **交付檔案清冊**：
  - **於本機倉庫 `repo/docs/design/`**：
    1. `DESIGN.md` — 本視覺契約與互動系統規範
    2. `LOGO-SPEC.md` — 「清隅光弧（Nook Aperture）」AppKit `NSBezierPath` 精確幾何比例、多尺寸與 18pt 選單列實作規格
    3. `stitch/01-cleanup-center-empty-light.html` — 清理中心空白態（Light Mode，Screen `4db7c7d28176413bb12f92817d132bf8`）
    4. `stitch/02-cleanup-center-results-light.html` — 清理中心結果態與 Inspector（Light Mode 優化定版，Screen `b764d0be795948c5a232334a06dcef78`）
    5. `stitch/03-cleanup-center-review-dark.html` — 清理中心統一覆核與垃圾桶確認 Sheet（Dark Mode，Screen `2a16b1aac9444cbfb6952f8fc73b8e79`）
    6. `stitch/04-brand-logo-icon-system.html` — 品牌識別與 AppKit 圖示規範看板（Screen `e2c2b00f03eb4709bacdd2cbcad05a46`）
  - **高解析 PNG 截圖（2560×2048 原圖）**：
    - 已透過 `attach_file` 隨本次交付回傳並保存於設計工作區（`01-cleanup-center-empty-light.png`、`02-cleanup-center-results-light.png`、`03-cleanup-center-review-dark.png`、`04-brand-logo-icon-system.png`）；倉庫內以無損向量/HTML 原稿為主，不額外塞入大型二進位點陣圖。
