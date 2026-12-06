# 桌面收纳（DesktopStash）

一款原生 macOS 桌面整理工具：在桌面放置一块精致的毛玻璃收纳区，将杂乱的桌面文件夹与文件收纳进去，**同时确保原文件路径 100% 保持在 `~/Desktop/xxx` 不变**。

## 核心特性

1. **多收纳卡片 + 自定义任意文件夹路径**
   - 内置「桌面收纳」主卡负责整理 `~/Desktop` 顶层杂乱图标；
   - 点击面板右上角 **`+`** 或菜单栏 **「+ 新建自定义路径收纳卡片...」**，可绑定电脑任意路径（如 `~/Downloads`、`~/Documents` 或科研/项目目录）在桌面生成多张独立毛玻璃卡片；
   - 自定义路径卡片实时映射原文件夹内容，不移动文件、不改变文件隐藏属性，各自独立记忆位置、比例大小、主题色与虚拟分组；移除卡片时原目录及文件 100% 完好无损。
2. **桌面壁纸整洁，访达（Finder）100% 原样可见**
   - 仅通过系统 `com.apple.finder CreateDesktop` 控制桌面壁纸层的图标绘制，**绝不给任何文件写入隐藏标记（`UF_HIDDEN`），也绝不移动文件路径**；
   - 无论在访达侧边栏打开「桌面」，还是在其他软件弹窗中上传桌面文件，所有文件与文件夹都 100% 原原本本可见。
3. **桌面图标层贴合 + 随时快捷键呼出**
   - 平时贴合在桌面图标层，不遮挡日常应用窗口；支持多显示器防跳屏锁定与四边/四角无极自由缩放比例；
   - 点击小卡片展开面板（默认失焦自动收起，点击右上角「图钉」锁定常驻展开）；
   - 全局呼出快捷键 **`Control + Option + D` (`⌃⌥D`)**（可在设置中自由改键），在任意应用前即时呼出操作。
4. **虚拟分组 + 拼音首字母秒搜 + 访达直达**
   - 支持虚拟分组标签自定义增删改与鼠标滚轮左右浏览分类，支持把文件直接拖到分组标签上归类；
   - 即时搜索支持文件名、中文全拼及拼音首字母（例如输入 `sn` 匹配 `收纳`）；
   - 双击文件夹直接调用访达（Finder）前置打开，支持 `Space` 原生 QuickLook 预览、拖出文件到微信/飞书等外部应用、右键在终端打开、复制完整路径，以及空闲自动隐藏的悬浮滚动条。
5. **菜单栏常驻与安全兜底**
   - 隐藏底部 Dock 图标，极低内存常驻顶部菜单栏；
   - 菜单栏提供所有桌面卡片快速切换、「在桌面壁纸显示原生图标」「恢复桌面壁纸原生图标」「恢复桌面壁纸图标并退出」。

## 安装

系统要求：macOS 14 及以上，Apple Silicon（arm64）。

1. 从 [Releases](https://github.com/cyfcyfff/desktop-stash/releases) 下载 `DesktopStash-1.0.0-arm64.dmg`。
2. 打开镜像，把「桌面收纳」拖进「应用程序」。
3. 安装包使用本机 ad-hoc 签名，尚未经过 Apple 公证。首次打开时，在「应用程序」里按住 Control 点按「桌面收纳」，选择「打开」。若系统仍提示已损坏，在终端执行：

```bash
xattr -dr com.apple.quarantine "/Applications/桌面收纳.app"
```

## 开发、测试与打包

```bash
# 1. 运行隔离沙箱自动化测试（不触碰真实 ~/Desktop）
swift run DesktopStashVerify

# 2. 编译并打包生成 dist/桌面收纳.app
bash scripts/build_app.sh

# 3. 生成 dist/DesktopStash-1.0.0-arm64.dmg
bash scripts/make_dmg.sh

# 4. 启动应用（也可拖入 /Applications 使用）
open "dist/桌面收纳.app"
```

## 状态与元数据存储

- 状态文件保存在：`~/Library/Application Support/DesktopStash/state.json`
- 即使不运行应用，也可在终端随时用 `defaults write com.apple.finder CreateDesktop -bool true && killall Finder` 或在应用菜单选择「恢复桌面壁纸原生图标」恢复桌面壁纸图标显示。

## 许可

[MIT License](LICENSE)。
