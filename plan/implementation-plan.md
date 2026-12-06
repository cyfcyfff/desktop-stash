# 桌面收纳 (DesktopStash) 架构与实施计划

当前已发布行为以仓库根目录的 README 为准：桌面图标显隐只走 Finder 的 `CreateDesktop`，启动时会清掉旧版残留的 `UF_HIDDEN`，归类和自定义路径都不会改文件隐藏标记，也不会移动路径。下面保留的是早期设计记录。

## 核心设计原则
1. **真实路径零改动**：仅对 `~/Desktop` 顶层文件/文件夹设置原生 `UF_HIDDEN` 标记（`URLResourceValues.isHidden` + `Darwin.chflags`），文件物理路径永远维持 `/Users/<user>/Desktop/<name>`。
2. **非桌面边界保护**：拒绝收纳非 `~/Desktop` 顶层目录的文件/文件夹，不移动、不隐藏，仅在 UI 层给出 Toast 提示。
3. **双层窗口状态机**：
   - 默认贴合桌面图标层（`CGWindowLevelForKey(.desktopIconWindow) + 1`），不挡常规应用；
   - 支持全局快捷键 `⌃⌥D` 或菜单栏在任意应用前临时以 `.floating` 呼出，失焦后自动降回桌面层（未锁图钉时自动折叠回小卡片）。
4. **虚拟分组与原地钻取**：盒内所有分组（`项目`、`科研/文档`、`待整理` 等）均为 JSON 元数据分组；双击文件夹直接在面板内部进入子目录浏览（支持面包屑跳转、原生拖拽到外部应用、Space QuickLook 预览）。
5. **安全兜底与白名单防循环**：支持“临时在桌面显示全部”、“全部还原到桌面”与“还原全部图标并退出”；自动收纳开关默认关闭，开启时手动移回桌面的项自动加入白名单。

## 模块划分
- `DesktopStashCore`：数据模型、`UF_HIDDEN` 文件显隐服务、中文拼音/首字母搜索器、`DispatchSource` 目录监听与防抖、`DesktopStashStore` 状态仓库。
- `DesktopStashApp`：菜单栏常驻应用、Carbon 全局热键、`QLPreviewPanel` 预览桥接、桌面贴合与悬浮切换窗口控制器、SwiftUI/AppKit 毛玻璃界面。
- `DesktopStashVerify`：独立自动化验证可执行程序（隔离沙箱测试，不触碰真实用户桌面）。
