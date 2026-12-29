[English](installation.md) | 简体中文

# 安装 ChemDraw Add-in for Mac

需要 **macOS 12 或更高版本**（macOS 13 及以上支持完整几何预裁切以彻底消除 Mac Office 圆角框阴影遮挡）、已安装并激活的 **ChemDraw**（已实测 ChemDraw 25 无窗 SDK 与 ChemDraw 26），以及至少一个 **Microsoft Word、PowerPoint 或 Excel for Mac**（支持通过 AppPorts 安装在外置卷上的 Office 应用）。请先安装并激活上述应用。

## 首次安装或升级替换

1. 从 [GitHub Releases](https://github.com/wan-qiyuan/chemdraw-add-in-for-mac/releases/latest) 下载通用 DMG 安装包，打开后将 **ChemDraw Add-in for Mac.app** 拖入 **Applications（应用程序）** 文件夹。安装包同时兼容 Apple 芯片与 Intel Mac。若需替换旧版本，请先完成当前结构编辑并从菜单栏退出插件，再替换应用。
2. 打开已安装的应用。**设置加载项（Add-in Setup）** 会分别检查 Word、PowerPoint 和 Excel 的文件访问权限、辅助功能（Accessibility）权限以及粘贴助手就绪状态。仅需配置当前已安装的 Office 应用。
3. 按系统弹窗确认文件访问、辅助功能与自动化（Automation）授权。程序会自动完成配置、验证真实目录写入与读回，随后自动启动菜单栏助手。各项检查通过后点击 **完成（Done）**。
4. **纯原生默认模式**：本 Windows 对等增强版默认关闭可选的 Office.js 侧边栏、`localhost` 本地端口监听、`trustRoot` 根证书写入与后台自动更新，无需安装任何系统根证书。如需显式启用 Office.js 侧边栏或应用内自动更新，可分别设置环境变量 `CFM_ENABLE_OFFICE_JS=1` 或 `CFM_ENABLE_AUTO_UPDATE=1`。若需要重新检查权限或文件访问，可在菜单栏选择 **修复加载项（Repair Add-in）**。

在 ChemDraw 中按 **⌘C** 复制化学结构，然后在 Office 中按 **⌘V** 或右键选择 **粘贴**，即可按真实物理尺寸插入双轨真矢量（Dual EMF/EMF+）可编辑对象。双击绘图即可在 ChemDraw 中打开编辑，按 **⌘S** 保存会实时同步回原 Office 文档并保持 ChemDraw 窗口打开，关闭 ChemDraw 文档后返回原 Office 文档。新建且尚未保存的 Office 文档同样支持完整流程，由你自行决定何时保存 Office 文档。

## 后续更新

- **本地签名版本（推荐）**：从 [最新发布页](https://github.com/wan-qiyuan/chemdraw-add-in-for-mac/releases/latest) 下载新版 DMG，先退出菜单栏中的旧版插件，再拖入 **Applications** 覆盖替换即可。若从源码自行构建，建议固定本机代码签名证书（见下方 `CFM_CODESIGN_IDENTITY` 说明），避免替换后重复授予辅助功能权限。
- **启用应用内更新时（`CFM_ENABLE_AUTO_UPDATE=1`）**：在菜单栏选择 **检查更新（Check for Updates）** 并确认 **更新并重新打开**。下载、替换应用与重启会自动完成；正在进行的化学结构编辑会等待完成后再安装。

用户配置、捕获的化学结构与编辑草稿保存在 `~/Library/Application Support/ChemOffice/work`，升级期间会保留。各 Office 应用分别通过各自的沙盒缓存目录交换预览图。若更新替换或重启失败，更新器会仅回滚应用包并恢复先前版本。

## 从源码构建与验证

从源码构建仅需 Apple 命令行工具（Command Line Tools）与 Swift 5.7 或更高版本（已在 Apple Swift `6.0.2` 验证），无需安装 Python 第三方包或 Inkscape：

- **日常构建与打包**：
  - 使用 `zsh scripts/build.sh` 构建当前架构，或 `zsh scripts/build.sh --universal` 构建 `arm64 + x86_64` 通用二进制。
  - 使用 `zsh scripts/package.sh` 生成 Developer ID 签名的通用 DMG 与应用 ZIP，然后运行 `zsh scripts/test-package.sh` 进行校验。公开发布正式版需通过 Apple 公证（Notarization）：`zsh scripts/release.sh --prepare` 用于本地准备，`zsh scripts/release.sh --publish` 会自动校验凭据、公证 DMG、装订并校验票据、执行 Gatekeeper 检查后发布。旧版 `.pkg` 打包脚本仍可通过 `zsh scripts/package.sh --pkg` 使用。
- **无 Developer ID 证书的本地测试构建**：
  - 运行 `zsh scripts/package.sh --local-test`，随后运行 `zsh scripts/test-package.sh --local-test`，会生成带 `-local-test` 标识的通用 DMG 与 ZIP（默认 ad-hoc 签名）。
  - 如需在多次本地重编译之间**保留 macOS 辅助功能（Accessibility）授权**，可先配置一个固定本机代码签名证书，并通过环境变量指定签名身份：
    ```zsh
    CFM_CODESIGN_IDENTITY="<你的本地签名证书名>" zsh scripts/package.sh --local-test
    ```
- **零外部依赖图标与 CLT 兼容**：
  - 应用、Office 与菜单栏图标由 `office/addin/icon.svg`、`assets/banner.svg` 和 `assets/menu-bar-icon.svg` 通过内置原生 AppKit 渲染生成，不再依赖 Inkscape；最终用户无需任何图形渲染器或开发工具。
  - 构建与测试脚本内置免 `sudo` 的 `scripts/swift-vfs.sh`，自动绕过部分 macOS Command Line Tools 版本的 `SwiftBridging` 模块重复定义冲突。
- **自动化测试**：
  - `zsh scripts/test-discovery.sh`：校验 ChemDraw 与 Office（含 AppPorts 外置盘启动桩）路径发现。
  - `zsh scripts/test-renderer.sh`：驱动本机 ChemDraw 真实无窗 PDF 导出与矢量转换回归。
  - `zsh scripts/test-ole.sh`：校验 Word / PowerPoint / Excel 的 Dual EMF/EMF+、几何预裁切（`0` 裁剪指令）、WMFC 封装与物理尺寸守恒。
  - `zsh scripts/test-native.sh`：运行完整原生核心、桥接、PDF 矢量、本地化与生命周期测试。
  - `zsh scripts/test-office-pdf-live.sh`：创建独立未保存的 Word 和 PowerPoint 文档，实测粘贴、重新打开与保存快照同步（需要自动化与 Office 容器权限，测试结束或失败后会自动关闭测试文档）。
