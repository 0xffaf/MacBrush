# MacBrush — macOS 屏幕画笔与实时演示标注工具设计与实施计划

> 一款参考 **Presentify**、**ScreenBrush**、**DemoPro**、**CleanShot X**、**Shottr**、**Snipaste** 设计的原生 macOS 屏幕画笔与标注工具（Swift 5.9 + AppKit + SwiftUI + CoreGraphics + Carbon，零第三方依赖）。

---

## 一、业内标杆工具调研对比

在 macOS 生态中，标注工具通常分为**实时屏幕画笔（演示/讲课/录屏覆盖层）**与**静态截图后处理标注**两大流派。MacBrush 取两者之长：以实时透明覆盖层为核心，并吸收静态标注中最常用的「步骤序号」「马赛克打码」「一键导出/复制 PNG」能力。

| 工具 | 类别 | 核心优势 | 常用标志性功能 | 局限 / 借鉴点 |
| :--- | :--- | :--- | :--- | :--- |
| **Presentify** | 实时屏幕画笔 | 演讲、网课标注行业标杆 | 透明覆盖、画笔/荧光笔/箭头/矩形/圆形/文字、`1-5` 预设色+`6` 渐变色、`[`/`]` 粗细、`Shift` 直线、`Option` 半透明填充、`Cmd` 选中移动、`Fn` 穿透操作、自动擦除、光标高亮、聚光灯、白板、`/` 快捷键浮层 | 缺少步骤序号与隐私马赛克；我们完整借鉴其快捷键与交互体系 |
| **ScreenBrush** | 实时屏幕画笔 | 笔触顺滑、极简轻量 | 鼠标速度/数位板压感模拟、**Ghost Mode（幽灵穿透模式）**、多显示器支持、剪刀/对象橡皮擦、快照导出 | 光标聚焦/演示辅助较弱；我们借鉴其幽灵模式与压感/速度平滑算法 |
| **DemoPro** | 实时屏幕画笔 | 极简快捷键驱动演示 | **发光激光笔自动渐隐**、点击波纹、光标高亮环、快速白板/黑板切换 | 持久标注与排版能力较轻；我们借鉴其激光笔与白板/黑板切换体验 |
| **CleanShot X** | 截图与标注套件 | 商业级专业标注体验 | **步骤序号徽章（1, 2, 3...）**、**马赛克/模糊隐私打码**、规整矢量图形、一键复制/保存 | 主要面向静态截图；我们将高频标注工具引入实时画布 |
| **Shottr** | 极速截图工具 | 轻量原生、像素精准 | 极小体积、低内存占用、零冗余依赖 | 专注静态截图；我们坚持纯原生零依赖、空闲零 CPU 占用 |
| **Snipaste** | 截图与贴图神器 | 高效键鼠配合 | 箭头/矩形/文字/高亮快速切换、撤销重做顺畅、即开即用 | 不支持全局实时画布；我们借鉴其克制顺手的操作效率 |

---

## 二、功能分层与常用功能规划

### P0 — 核心绘图与标注工具（12 种工具）
1. **画笔（Pen, `F`）**：二次贝塞尔平滑曲线 + 数位板压感 / 鼠标速度模拟粗细变化。
2. **荧光笔（Highlighter, `H`）**：宽笔头半透明（35% 不透明度）高亮划重点，不遮挡底层文字。
3. **激光笔（Laser, `L`）**：多层霓虹外发光 + 亮白内核轨迹，松手后自动平滑渐隐消失。
4. **箭头（Arrow, `A`）**：等比例锐利实心三角箭头，支持 `Shift` 按 15° 吸附角度。
5. **直线（Line, `I`）**：干净矢量直线，支持 `Shift` 15° 角度吸附。
6. **矩形（Rectangle, `R`）**：圆角矩形边框；按住 `Shift` 绘制正方形，按住 `Option` 半透明填充。
7. **圆形 / 椭圆（Ellipse, `C`）**：平滑椭圆边框；按住 `Shift` 绘制正圆，按住 `Option` 半透明填充。
8. **文字（Text, `T`）**：画布原位 `NSTextField` 内联输入，带半透明对比底衬，任何壁纸/界面都清晰可读。
9. **序号徽章（Step Badge, `N`）**：点击即生成带阴影与白边的圆形数字徽章（`1, 2, 3...` 自动递增），讲步骤极高效。
10. **马赛克（Mosaic, `M`）**：确定性随机多色调毛玻璃/像素块网格，实时遮盖屏幕上的 API Key、手机号等敏感信息。
11. **选择 / 移动（Select, `V` / 按住 `Cmd`）**：点击选中已有标注并拖动微调位置，带虚线选中框。
12. **橡皮擦（Eraser, `E`）**：对象级点击/划过擦除，精准移除单条标注，不误伤其他图形。

### P1 — 演示与视觉引导辅助
- **Ghost Mode（幽灵穿透模式, `G` / `⌃⌥G`）**：保留屏幕上的标注图形，同时 `ignoresMouseEvents = true`，鼠标点击直接穿透操作底层 PPT、浏览器或 IDE。
- **聚光灯模式（Spotlight, `S` / `⌃⌥L`）**：`evenOdd` 规则压暗全屏，在鼠标处挖出圆形高亮窗口，滚轮实时调节聚光灯半径。
- **光标光环与点击波纹（Cursor Halo）**：鼠标周围柔和光环 + 左键点击扩散波纹，远程会议与录屏中观众不跟丢鼠标。
- **自动渐隐墨水（Auto-Fade）**：开启后普通画笔/图形也会在 2.5 秒后自动淡出，无需频繁清屏（也可按住 `Ctrl` 临时触发）。
- **白板 / 黑板模式（`W` / `B` / `⌃⌥W`）**：一键切换透明覆盖 / 纯净白板（淡点阵）/ 深色黑板（暗点阵），随时化身演草纸。

### P2 — 效率与原生 macOS 体验
- **菜单栏常驻（`LSUIElement = true`）**：不占 Dock 栏位置，点击图标或使用全局快捷键随时唤起。
- **多显示器原生支持**：为每块 `NSScreen` 创建独立 `AnnotationPanel`，并监听 `didChangeScreenParametersNotification` 自动重建/适配热插拔显示器。
- **毛玻璃浮动工具栏（`ToolbarPanel`）**：`.ultraThinMaterial` 半透明圆角胶囊，支持自由拖拽；即使在幽灵穿透模式下，工具栏自身依然可点击。
- **完整撤销 / 重做（`⌘Z` / `⇧⌘Z`）**与一键清屏（`X` / `Backspace` / `⌃⌥X`）。
- **PNG 快照导出与剪贴板复制（`⌘S` / `⇧⌘C`）**：离屏翻转坐标系渲染，确保导出图片方向绝对正确。
- **快捷键速查浮层（`/` / `?`）**：居中半透明 3 列键帽指南，随按随看。
- **按需 60fps 动画时钟**：仅在存在渐隐轨迹、激光笔或点击波纹时启动 `Timer`，静止时零 CPU 占用。

---

## 三、系统架构设计

```mermaid
flowchart TB
    Main["main.swift (NSApplication .accessory)"] --> AppDelegate["AppDelegate (生命周期 / 多屏管理)"]
    AppDelegate --> StatusItem["NSStatusItem (菜单栏图标与菜单)"]
    AppDelegate --> HotKeys["GlobalHotKeyManager (Carbon 注册全局热键)"]
    AppDelegate --> State["AnnotationState (ObservableObject 全局状态)"]

    State --> OverlayPanels["AnnotationPanel × N (每块屏幕一个透明 NSPanel)"]
    State --> ToolbarPanel["ToolbarPanel (始终可点的悬浮毛玻璃工具栏)"]
    State --> HUDPanel["ShortcutsHUDPanel (居中快捷键速查浮层)"]

    OverlayPanels --> CanvasView["CanvasView (flipped NSView + 键鼠事件 + 内联文字)"]
    CanvasView --> Smoother["StrokeSmoother (贝塞尔平滑 / 压感速度 / Shift 吸附)"]
    CanvasView --> Renderer["AnnotationRenderer (CoreGraphics 渲染全部 12 工具与特效)"]
    CanvasView --> Exporter["SnapshotExporter (PNG 导出 / 剪贴板复制)"]
    ToolbarPanel --> ToolbarView["ToolbarView (SwiftUI)"]
    HUDPanel --> HUDView["ShortcutsHUDView (SwiftUI)"]
```

### 关键技术决策
- **非激活面板（`.nonactivatingPanel`）**：使用 `NSPanel` 而不是普通 `NSWindow`，避免标注时频繁抢夺底层演示应用（Keynote/Zoom/Xcode）的焦点。
- **幽灵穿透（`ignoresMouseEvents`）**：通过 WindowServer 原生穿透机制实现，**无需用户授予辅助功能（Accessibility）权限**。
- **全局热键（`Carbon.HIToolbox`）**：使用 `RegisterEventHotKey` + C 回调（通过 `Unmanaged.passUnretained(self)` 传递实例指针），零第三方依赖，编译快速且稳定。
- **坐标系一致性**：`CanvasView` 设置 `isFlipped = true`（左上角为原点），`SnapshotExporter` 使用匹配的翻转变换渲染到 `NSBitmapImageRep`，避免图片上下颠倒。

---

## 四、完整快捷键表

### 全局快捷键（任意应用内生效）
| 快捷键 | 功能 |
| :--- | :--- |
| `⌃⌥A` | 切换绘制模式 / 进入标注 |
| `⌃⌥G` | 切换幽灵穿透模式（保留画面，鼠标穿透） |
| `⌃⌥L` | 开启 / 关闭聚光灯模式 |
| `⌃⌥W` | 循环切换透明 / 白板 / 黑板 |
| `⌃⌥X` | 清空当前屏幕所有标注 |

### 画布内工具与颜色快捷键
| 快捷键 | 功能 | 快捷键 | 功能 |
| :--- | :--- | :--- | :--- |
| `F` / `P` | 画笔（Pen） | `1`–`5` | 红 / 橙 / 黄 / 绿 / 蓝 |
| `H` | 荧光笔（Highlighter） | `6` | 彩虹渐变色（每笔切换色相） |
| `L` | 激光笔（Laser，自动渐隐） | `[` / `]` | 减小 / 增大线宽 |
| `A` | 箭头（Arrow） | `W` | 切换白板 / 透明 |
| `I` | 直线（Line） | `B` | 切换黑板 / 透明 |
| `R` | 矩形（Rectangle） | `S` | 切换聚光灯 |
| `C` / `O` | 圆形 / 椭圆（Ellipse） | `G` | 切换幽灵穿透模式 |
| `T` | 文字（Text） | `Tab` | 显示 / 隐藏浮动工具栏 |
| `N` | 序号徽章（Step Badge） | `/` 或 `?` | 显示 / 隐藏快捷键速查 |
| `M` | 马赛克（Mosaic） | `⌘Z` / `⇧⌘Z` | 撤销 / 重做 |
| `V` | 选择 / 移动（Select） | `⌘S` / `⇧⌘C` | 保存 PNG / 复制 PNG 到剪贴板 |
| `E` | 橡皮擦（Eraser） | `X` / `⌫` | 清空所有标注 |
| `Esc` | 关闭浮层 / 退出绘制模式 | 滚轮 | 聚光灯模式调节光圈大小；`⌥+滚轮` 调线宽 |

### 绘制修饰键（按住生效）
| 修饰键 | 效果 |
| :--- | :--- |
| `Shift (⇧)` | 直线/箭头按 15° 吸附；矩形变正方形；椭圆变正圆 |
| `Option (⌥)` | 矩形与圆形启用半透明填充 |
| `Command (⌘)` | 临时切换为选择/移动工具 |
| `Control (⌃)` | 临时开启当前笔画自动渐隐 |

---

## 五、交付物清单

1. **设计文档与使用说明**：`DESIGN_AND_PLAN.md`、`README.md`
2. **原生 macOS Swift 项目**：`Package.swift`、`Resources/Info.plist`、`Sources/MacBrush/**`、`scripts/build_app.sh`
3. **可立即体验的交互式 Web 预览**：`preview/index.html`（单文件零依赖，内置模拟 macOS 桌面与全部 12 种工具交互）
4. **静态验证脚本**：`scripts/verify_project.py`（检查文件完整性、plist XML、Swift 语法/括号平衡、跨文件符号一致性、预览 HTML 完整性）
