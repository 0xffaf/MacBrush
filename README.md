# MacBrush

轻量、纯原生的 **macOS 屏幕画笔、教鞭与实时演示标注工具**。  
参考 Presentify / ScreenBrush / DemoPro / Shottr 打造，基于 **Swift 5.9+ / AppKit / SwiftUI / CoreGraphics / Carbon** 构建，**零第三方依赖**，纯离线运行。

![MacBrush 产品概览](docs/preview.png)

完整设计与快捷键规划见 [`DESIGN_AND_PLAN.md`](DESIGN_AND_PLAN.md)。

---

## 核心特性

- **12 种常用标注工具**：画笔（速度平滑）、荧光笔、激光笔（霓虹发光自动渐隐）、箭头、直线、矩形、圆形、内联文字、自动递增序号徽章（1, 2, 3...）、确定性隐私马赛克、选择/移动、对象橡皮擦。
- **演示辅助增强**：幽灵穿透模式（Ghost Mode，保留标注同时鼠标穿透操作底层应用）、聚光灯（滚轮缩放光圈）、光标光环与点击波纹、自动渐隐墨水、白板/黑板点阵模式。
- **原生 macOS 体验**：菜单栏常驻（无 Dock 图标）、多显示器自适应、毛玻璃浮动工具栏、全局热键（无需辅助功能权限）、PNG 快照保存/剪贴板复制、快捷键速查浮层（`/` 或 `?`）。
- **完全离线**：零网络请求、零外部依赖。

---

## 快速编译与运行

要求：**macOS 13.0+**，Xcode 15+ 或 Swift 5.9+ Command Line Tools。

```bash
chmod +x scripts/build_app.sh
./scripts/build_app.sh
open build/MacBrush.app

# 可选：安装到应用程序目录
rm -rf /Applications/MacBrush.app && cp -R build/MacBrush.app /Applications/
```

> 若仅安装新版 CommandLineTools 遇到缺少 `SwiftUIMacros` 插件报错，可尝试指定旧版 SDK（例如 `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/build_app.sh`）。

> 若从网络下载未公证的发布包首次打开提示“无法验证开发者 / 已损坏”，执行 `xattr -dr com.apple.quarantine /Applications/MacBrush.app` 即可。

---

## Web 交互预览

无需 macOS 环境也可以直接用任意浏览器打开 [`preview/index.html`](preview/index.html) 体验全部 12 种工具、幽灵穿透模式、马赛克、聚光灯与白板/黑板。

---

## 常用快捷键速查

- **全局热键**：`⌃⌥A` 绘制模式 · `⌃⌥G` 幽灵穿透 · `⌃⌥L` 聚光灯 · `⌃⌥W` 循环白板/黑板 · `⌃⌥X` 清屏
- **工具切换**：`F` 画笔 · `H` 荧光笔 · `L` 激光笔 · `A` 箭头 · `I` 直线 · `R` 矩形 · `C` 圆形 · `T` 文字 · `N` 序号 · `M` 马赛克 · `V` 移动 · `E` 橡皮擦
- **配色与粗细**：`1`–`5` 预设色 · `6` 彩虹色 · `[` / `]` 调整线宽
- **修饰键**：`Shift` 角度/正形吸附 · `Option` 半透明填充 · `Command` 临时移动 · `Control` 临时自动渐隐
- **操作**：`⌘Z` / `⇧⌘Z` 撤销重做 · `⌘S` 保存 PNG · `⇧⌘C` 复制 PNG · `X` / `⌫` 清屏 · `Tab` 工具栏显隐 · `/` 或 `?` 快捷键指南 · `Esc` 退出绘制

---

## 静态校验

```bash
python3 scripts/verify_project.py
```

## 许可证

[MIT License](LICENSE)
