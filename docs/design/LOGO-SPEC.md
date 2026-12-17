# NookSweep 2.0 — 原創 Logo 設計與 AppKit 繪製規格（LOGO-SPEC.md）

> **概念名稱**：**清隅光弧（Nook Aperture）**
> **視覺規範參考**：`stitch/04-brand-logo-icon-system.png`
> **實作目標檔案**：`scripts/AppIcon.swift`（產製 `.iconset` / `.icns`）與 `Sources/NookSweep/AppIcon.swift`（產製 18pt 選單列 Template Image）
> **繪製原則**：100% 純 AppKit（`NSBezierPath` + `NSGradient` + `NSGraphicsContext`）程序化向量繪製，不依賴任何外部點陣圖。

---

## 1. 品牌重設計理念（1.x → 2.0）

| 維度 | 1.x 舊版圖示 | 2.0 全新原創「清隅光弧（Nook Aperture）」 |
| :--- | :--- | :--- |
| **視覺隱喻** | 字母 `N` 左筆硬接具象掃把頭 | **Nook（圓角建築角落 L 形邊界）＋ Sweep（45° 升揚新月光弧）**，自然在負空間形成抽象 `N` 節奏 |
| **色彩氣質** | 高飽和暖黃底＋深炭字標 | **深海北歐青漸層底**（冷靜、精準、原生 macOS 工具質感）＋ **純白幾何主標** ＋ **右上內斂典藏暖金四角星芒**（優雅承襲 1.x 暖金基因） |
| **小尺寸清晰度** | 16px 時掃把刷毛溝槽易糊成雜點 | 針對 `16px` 與 `18pt 選單列` 設計專屬簡化幾何路徑，主動移除星芒並加寬負空間通道 |

---

## 2. 座標系與 Apple HIG macOS Squircle 比例（1024×1024 基準）

AppKit 預設座標系以**左下角為原點 `(0, 0)`，Y 軸向上**（`flipped: false`），本文件所有數值均直接採用 AppKit 原生座標，實作端可直接套用 `scale = CGFloat(pixels) / 1024.0`。

### 2.1 外框 Squircle 載體（`1024 × 1024` 畫布）
- **安全邊距（HIG Margin）**：四周各留 `100 pt`（確保 Dock 視覺份量與系統原生圖示一致，保留透明外緣供系統套用自然陰影）。
- **主體圓角矩形（Face）**：
  - `rect`: `NSRect(x: 100, y: 100, width: 824, height: 824)`
  - `cornerRadius`: `185`（約為主體寬度的 `22.45%`；在 AppKit 可使用連續圓角 `NSBezierPath(roundedRect:xRadius:185, yRadius:185)` 或超橢圓近似曲線）。
  - **16px 特例微調**：畫布過小時略縮外距為 `x: 64, y: 64, width: 896, height: 896, r: 210`，提升小圖辨識佔比。

### 2.2 底色漸層與高光內緣（sRGB）
- **128px – 1024px（三段深海北歐青線性漸層，角度 `125°`，由左下深沉過渡至右上清亮）**：
  - Stop `0.00`：`#0D3844` — `NSColor(srgbRed: 0.051, green: 0.220, blue: 0.267, alpha: 1.0)`
  - Stop `0.55`：`#156774` — `NSColor(srgbRed: 0.082, green: 0.404, blue: 0.455, alpha: 1.0)`
  - Stop `1.00`：`#239EA2` — `NSColor(srgbRed: 0.137, green: 0.620, blue: 0.635, alpha: 1.0)`
- **頂部微光環境暈（僅 `pixels >= 128`）**：
  - 圓心 `(720, 780)`、半徑 `360` 之柔和徑向光暈：`#5FE3E0` @ `14%` → `0%`，營造玻璃通透感。
- **高光內緣描邊（僅 `pixels >= 64`）**：
  - 內縮 `2 pt` 圓角矩形（`x: 102, y: 102, w: 820, h: 820, r: 183`），`lineWidth = 3`，描邊色 `NSColor.white.withAlphaComponent(0.22)`。
- **32px – 64px**：簡化為雙段漸層（`#0F4A58` → `#1E8B91`），不畫環境光暈。
- **16px**：簡化為雙段漸層（`#0F4D5C` → `#1B8289`），不畫內緣描邊與陰影。

---

## 3. 主幾何標誌座標（`NSBezierPath`，1024×1024 座標系）

主標誌由三個獨立乾淨的幾何元件構成，彼此間保留清楚負空間（無交叉重疊）：

### 3.1 元件 A：Nook 圓角建築角落（左＋上 L 型框架）
- **視覺角色**：代表 Mac 本機與工作區的「角落（Nook）」，線條厚實沉穩，轉折圓潤。
- **填色／描邊色**：
  - 主色純白至極淺冰青線性漸層（`90°` 垂直）：`#E8F8F7`（底）→ `#FFFFFF`（頂）；`pixels <= 32` 直接填純白 `#FFFFFF`。
- **路徑定義（`128px+` 標準版，開放圓頭描邊 Stroke）**：
  - `move(to: NSPoint(x: 286, y: 278))`（左下起點）
  - `line(to: NSPoint(x: 286, y: 654))`（向上至左上轉角起點）
  - `curve(to: NSPoint(x: 376, y: 744), controlPoint1: NSPoint(x: 286, y: 710), controlPoint2: NSPoint(x: 320, y: 744))`（平滑大圓弧轉角，半徑 `90 pt`）
  - `line(to: NSPoint(x: 616, y: 744))`（向右延伸至右上端點，留出空間給星芒）
  - `lineWidth`:
    - `pixels >= 128`：`92`
    - `32...64`：`102`（+10% 視覺加粗）
    - `pixels <= 16`：`118`（大幅加粗防發虛，起終點略外推至 `x: 256..630, y: 248..760`）
  - `lineCapStyle = .round`、`lineJoinStyle = .round`

### 3.2 元件 B：Sweep 45° 升揚掃掠光弧（雙曲新月翼）
- **視覺角色**：自右下向左上清拂而過的光弧，切出乾淨空間並與 Nook 共同構成極簡抽象 `N` 動態。
- **與 Nook 之安全負空間間距**：
  - `128px+`：頂端與 Nook 內角保持 `≥ 52 pt` 淨距（於 `1024` 畫布，約 `5%` 寬度）。
  - `16px`：光弧微調右下移，拉大淨距至 `≥ 84 pt`（於 `16px` 呈現約 `1.3–1.5 px` 清晰縫隙，絕不黏連）。
- **路徑定義（封閉填色形狀 Fill，128px+ 標準版）**：
  - 上尖端（圓潤收口）：`P_top = (446, 616)`
  - 右下尾端（圓潤收口）：`P_bot = (746, 286)`
  - 外凸弧（右上側飽滿光弧）：
    - `move(to: NSPoint(x: 446, y: 616))`
    - `curve(to: NSPoint(x: 746, y: 286), controlPoint1: NSPoint(x: 562, y: 560), controlPoint2: NSPoint(x: 696, y: 422))`
  - 內凹弧（左下側俐落切弧，形成前端窄、中段飽滿、尾端收斂的刀光流線）：
    - `curve(to: NSPoint(x: 446, y: 616), controlPoint1: NSPoint(x: 626, y: 374), controlPoint2: NSPoint(x: 506, y: 498))`
    - `close()`
  - 填色：`#DDF6F4`（右下）→ `#FFFFFF`（左上）線性漸層（`135°`）；`pixels <= 32` 直接填純白 `#FFFFFF` 且將弧體中段寬度加厚 `+18%`。
- **柔和立體落影（僅 `pixels >= 128`）**：
  - 套用於元件 A ＋ 元件 B：`shadowColor = NSColor(srgbRed: 0.02, green: 0.14, blue: 0.18, alpha: 0.28)`，`offset = (0, -10 * scale)`，`blurRadius = 22 * scale`。

### 3.3 元件 C：Warm Gold 四角星芒（典藏暖金焦點）
- **色彩**：`#F6C86E`（`NSColor(srgbRed: 0.965, green: 0.784, blue: 0.431, alpha: 1.0)`）
- **位置中心**：`(724, 744)`（與 Nook 頂橫線水平齊高，落於右上黃金平衡點）
- **分級繪製規則**：
  - **`pixels >= 128`（四角星芒 Diamond Spark）**：外半徑 `R = 66 pt`，內收控制半徑 `r = 16 pt`，以 4 段二次／三次貝茲曲線向中心內凹連接 `(724, 810) → (790, 744) → (724, 678) → (658, 744)`。
  - **`32...64 px`（簡化圓點）**：改繪製實心圓 `NSBezierPath(ovalIn: NSRect(x: 682, y: 702, width: 84, height: 84))`，避免星芒細尖鋸齒化。
  - **`pixels <= 16`（完全省略）**：不繪製元件 C，確保 16px 圖示僅保留「角落＋光弧」雙元素純淨輪廓。

---

## 4. 多尺寸與系統環境適配矩陣（Scale Adaptation Matrix）

| 輸出尺寸 | 目標用途 | Squircle 外距 | Nook 線寬（1024 基準） | Sweep 光弧 | 暖金星芒 | 陰影與高光內緣 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **512 / 1024 px** (`256@2x`, `512@1x/2x`) | Finder 預覽、關於視窗、AppIcon 主圖 | `100 pt` (`r=185`) | `92` | 完整雙曲光弧＋微漸層 | 四角星芒 (`R=66`) | 啟用落影＋頂部微光暈＋2px 內緣 |
| **128 / 256 px** (`128@1x/2x`) | Dock 標準與放大圖示、啟動台 | `100 pt` (`r=185`) | `92` | 完整雙曲光弧 | 四角星芒 (`R=66`) | 啟用落影＋2px 內緣 |
| **64 px** (`32@2x`) | Finder 較大圖示、側欄標誌 | `100 pt` (`r=185`) | `100` | 加厚 `+8%` | 簡化實心圓點 | 保留 2px 內緣，移除落影與光暈 |
| **32 px** (`16@2x`, `32@1x`) | Retina 列表小圖、視窗工具列 | `92 pt` (`r=192`) | `104` | 加厚 `+12%` | 簡化實心圓點 | 雙段簡化漸層，無內緣與陰影 |
| **16 px** (`16@1x`) | 非 Retina 清單極小圖示 | `64 pt` (`r=210`) | `118`（外推放大） | 加厚 `+18%`＋拉寬間隙 | **省略** | 純淨雙段底色，無內緣與陰影 |
| **18 × 18 pt** (`@1x/@2x`) | macOS 系統選單列 (`NSStatusItem`) | **無外框** | `2.2 pt`（18pt 座標） | 單色實心／圓頭簡化光弧 | **省略** | `isTemplate = true`，純黑單色交由系統反轉 |

---

## 5. 18×18 pt 選單列 Template Image 精確繪製規則

用於 `Sources/NookSweep/AppIcon.swift` 之 `AppIcon.menuBarImage`（`NSSize(width: 18, height: 18)`, `flipped: false`, `image.isTemplate = true`）：

- **色彩**：僅使用 `NSColor.black`（macOS 自動於淺色選單列繪製深色、於深色選單列繪製純白，並於非作用中螢幕自動套用半透明，絕不可加背景色塊或彩色）。
- **視覺安全區**：落於 `x: 2.5...15.5`, `y: 2.5...15.5`（四周留 `2.5 pt` 呼吸邊距，與系統 Wi-Fi / 電池 / 時間圖示視覺等高）。
- **幾何路徑**：
  1. **Nook 圓角角落（Stroke）**：
     - `move(to: NSPoint(x: 3.5, y: 3.5))`
     - `line(to: NSPoint(x: 3.5, y: 12.2))`
     - `curve(to: NSPoint(x: 6.3, y: 15.0), controlPoint1: NSPoint(x: 3.5, y: 14.0), controlPoint2: NSPoint(x: 4.5, y: 15.0))`
     - `line(to: NSPoint(x: 14.2, y: 15.0))`
     - `lineWidth = 2.2`, `lineCapStyle = .round`, `lineJoinStyle = .round`
  2. **Sweep 掃掠光弧（Fill 實心簡化新月，與 Nook 保持 ≥ `2.0 pt` 明確間距）**：
     - `move(to: NSPoint(x: 7.4, y: 11.4))`
     - `curve(to: NSPoint(x: 15.0, y: 3.3), controlPoint1: NSPoint(x: 10.6, y: 10.1), controlPoint2: NSPoint(x: 13.8, y: 6.8))`
     - `curve(to: NSPoint(x: 7.4, y: 11.4), controlPoint1: NSPoint(x: 11.9, y: 5.5), controlPoint2: NSPoint(x: 9.0, y: 8.6))`
     - `close()`
- **輔助使用**：保留 `image.accessibilityDescription = "NookSweep"`。

---

## 6. 亮暗背景與 Dock 適配檢核清單（供開發與驗收核對）

1. **淺色桌面 Dock**：深海北歐青 Squircle 具清晰邊緣對比，不與淺灰毛玻璃 Dock 融為一體。
2. **深色桌面 Dock**：`2px` 頂部微高光內緣與右下→左上漸層提供立體浮起感，不淹沒在深色 Dock 中。
3. **16px 視窗／Finder 小圖**：無暖金雜點，Nook 角落與 Sweep 光弧間保留清晰青藍負空間縫隙。
4. **選單列 18pt Template**：無 Squircle 底框、無彩色像素，在 macOS Light / Dark Menu Bar 皆與系統原生圖示筆畫粗細一致。
