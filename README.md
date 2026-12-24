<img src="Artwork/Clawd-Christmas.png" width="144" alt="戴圣诞帽的 Clawd 像素图标">

# Claude Code 管家

在 macOS 顶部胶囊里查看 Claude Code 用量、选择模型、管理线路，并通过 Terminal 启动会话。

[下载最新版](https://github.com/kunkunnaichun/claude-code-butler/releases/latest) · [安装与验签](#下载与安装)

适用于 Apple Silicon 和 macOS 26 及以上版本。此项目为独立开发的非官方工具。公开版本可直接下载，无需 GitHub 账户或 GitHub CLI。

## v0.2.2 · 更新前先确认

默认自动检查更新，只获取版本信息。发现新版时，点面板顶部向上箭头左边的「已检测到新版本」查看说明。只有点「下载更新并重启管家」才会下载安装包、验签、安装并重启管家。选「稍后」或收起面板会保留提醒，也可以跳过该版本。

菜单栏恢复液态玻璃菊花，节日图标仅用于运行中的应用图标。

## v0.2.1 · 桌面线路、双外观与节日图标

点面板右下角的设置按钮，在「视觉效果」里选择「液态玻璃」或「经典黑底」。终端和桌面会同时切换，重新打开管家时保留上次的选择。首次使用默认开启液态玻璃。更换外观不会应用待确认的桌面线路。

在「桌面」面板选择模型，再点选线路。橙色玻璃标出选中的线路，✓ 标出当前生效的线路。确认前可以改选或点 × 取消。核对线路和模型、保存 Claude 中的工作后，点「应用并重启」完成切换。

点面板下方的「…」展开更多操作。鼠标悬停或键盘聚焦时，按钮会显示名称。有可恢复的配置时，选择「恢复原配置」并点「确认恢复」。

菜单栏会按本地日期自动切换 13 款节日图标，覆盖 2026 年圣诞至 2027 年元宵期间的指定日期。其他日期显示常规图标。

玻璃控件的第三方许可见 [ThirdPartyNotices.txt](Resources/ThirdPartyNotices.txt)。

## v0.2.0 · 终端与桌面双端管理

右下角新增「终端」和「桌面」切换。两端共用线路库，分别选择默认模型。用量和会话统计仍只覆盖 Claude Code 终端。上方公开下载链接指向已发布版本。

1. 将管家放进「应用程序」，打开「桌面」。首次使用请先安装支持第三方网关的 Claude 桌面版。
2. 校验线路，选择默认模型，点「切换」。核对网关地址，保存 Claude 中的工作，再点「应用配置」。管家会请求退出 Claude 并重新打开它。如果 Claude 未能退出，管家会放弃本次切换。
3. 桌面端聊天和 Code 都会使用所选网关，请只使用可信服务。第三方模式下部分云端功能可能不可用。当前仅支持兼容 Anthropic 协议的 HTTPS 网关和可识别的 Claude 模型名，不提供本地代理或模型别名转换。
4. 「官方登录」切回官方账户。「恢复原配置」恢复首次接入前的模式和选中项，包括原先使用的第三方配置。卸载或移动管家前请先恢复。

桌面凭据单独保存在 macOS 钥匙串。Claude 调用管家读取凭据时可能出现授权提示。若连接配置被外部修改，管家会拒绝提供凭据，请先恢复原配置再切换。本版尚未完成真实网关联调，也未经过 Apple 公证。

桌面配置管理参考 [CC Switch](https://github.com/farion1231/cc-switch)（MIT）和 [Claude 桌面版第三方配置文档](https://claude.com/docs/third-party/claude-desktop/configuration)。

## v0.1.3 · 本地安装预览

首次安装使用 DMG，应用内更新继续使用已签名的 ZIP。缺少 Claude Code 时，可以直接查看官方安装指南，安装后重新检测。

## 应用内更新

v0.1.2 至 v0.2.1 使用旧的自动安装逻辑，可能会自动安装本次补丁。如需手动选择时间，请在旧版设置中关闭「自动检查并安装」。升级到 v0.2.2 后沿用开关状态，开关仅控制后台检查。也可以随时在设置中点「检查更新」。

请将应用放在可写目录中，例如 ~/Applications。更新器先验证 SHA-256、Ed25519、包标识、版本、macOS 代码签名和启动自检，再原子交换应用目录。如果新版未在 20 秒内发回启动确认，更新器会尝试恢复旧版。网络或验签失败时保留现有版本，可点标题栏按钮查看原因。应用仍为 ad-hoc 签名，未经过 Apple 公证。

## 四款像素图标

![四款像素图标](Artwork/Clawd-Icons/Preview.png)

[下载图标包](https://github.com/kunkunnaichun/claude-code-butler/releases/download/v0.1.1/Clawd-Icons.zip) · 含圣诞、2027、春节、日常四款 PNG 和 ICNS。默认使用圣诞款，其余图标供手动使用。


## 开发进度

- [x] **M1**：Swift Package Manager 模块化骨架、`AppConfig` 单一配置源、`StoragePaths`、`ModelCatalog`、协议收口（`SecretStore` / `TerminalAdapter` / `UpdateProvider`）、`ButlerDesignSystem`、单胶囊窗口壳子、基础单测与打包脚本。
- [x] **M2**：纯 Swift `ButlerCore`（`RouteStore` `schemaVersion: 1` 存储、`KeychainSecretStore`、`RouteDiscovery` 含只读 `SQLite3` `cc-switch.db` 导入、`RouteTextParser` 松散文本解析、`RouteProber` 探测与缓存 TTL、`ClaudeLauncher`、`ClaudeUsageReader`）及完整单元测试。
- [x] **M3**：原版液态玻璃缩放/裁剪形变动画、`CapsuleDragGlass`、Metal `SlidingGlassEngine` 镜头滑块、本地 Anthropic 字体自动检测 + 系统字体及苹方回退、完整用量卡 / 模型卡 / 线路板 / 风控报告 / 液态导入栏 / 空状态引导、`Terminal.app` 适配器，以及 GitHub Releases + CryptoKit Ed25519 验签工具和顶部胶囊更新提示。
- [x] **M4**：一键发版脚本 `scripts/release.sh`（脱敏校验、打包、签名、SHA-256 + Ed25519）、零配置新用户验收与分发说明。

## 目录结构

```text
├── Package.swift                 # SwiftPM（零外部依赖，Swift 6，macOS 26+）
├── Resources/ThirdPartyNotices.txt # 随应用分发的第三方许可
├── Sources/
│   ├── ButlerCore/               # 纯逻辑层、单一配置源、数据路径、模型目录、协议定义
│   ├── ButlerDesignSystem/       # 字体、主题色、Liquid Glass 封装、弹簧动画、胶囊表面
│   └── ClaudeCodeButlerApp/      # 应用入口、单胶囊窗口控制器、面板视图
├── Tests/
│   ├── ButlerCoreTests/          # 核心逻辑单元测试
│   ├── ButlerDesignSystemTests/  # 玻璃控件的布局、点击区域与渲染测试
│   └── ClaudeCodeButlerAppTests/  # 面板偏好的兼容性与持久化测试
└── scripts/
    ├── build.sh                  # 编译、组装 dist/Claude Code 管家.app、ad-hoc 签名与校验
    ├── release.sh                # 生成并验证 ZIP、校验文件和独立签名
    └── test.sh                   # 兼容 Command Line Tools 与中文目录名的测试入口
```

## 系统要求

- Apple Silicon（`arm64`）
- macOS 26.0 或更高版本（使用原生 Liquid Glass API）
- 开发工具：Swift 6 / macOS 26 SDK（Command Line Tools 或 Xcode）

## 常用命令

```bash
bash scripts/test.sh  # 运行单元测试（自动兼容 CLT 与中文路径 scratch-path）
bash scripts/build.sh # 编译并生成 dist/Claude Code 管家.app
```

## 下载与安装

1. 在[发布页](https://github.com/kunkunnaichun/claude-code-butler/releases/latest)的 Assets 中选扩展名为 `.dmg` 的文件。如果该版本只有 ZIP，请解压应用后拖到「应用程序」。不要下载 Source code。
2. 双击 DMG，将左侧的小螃蟹拖到右侧的「应用程序」文件夹。已安装的用户请先退出旧版。没有系统目录写入权限时，可以拖到个人目录中的 Applications 文件夹。
3. 从「应用程序」打开管家，推出安装盘。点击桌面上的胶囊展开面板。

![安装盘布局](Artwork/Installer.png)

### 如果 macOS 提示无法验证开发者

本应用使用 ad-hoc 签名，尚未通过 Apple 公证。请先确认文件来自本项目的发布页。确认来源可信且校验通过后，如系统提供「仍要打开」，可在「系统设置 → 隐私与安全性」查看该选项。若系统报告恶意软件、文件损坏或验签失败，请停止安装。参阅 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。

### 可选的独立验签

将同一版本的安装包、同名 `.sha256` 和 `.sig` 放在同一目录。以下示例在可信源码目录执行，需 Swift 工具链。ZIP 的验证方式相同。

```bash
archive=~/Downloads/ClaudeCodeButler-0.2.2-arm64.dmg
(cd "$(dirname "$archive")" && shasum -a 256 -c "$(basename "$archive").sha256") &&
swift scripts/verify.swift "$archive"
```

### 第一次使用

如果未检测到 Claude Code，请打开[官方安装指南](https://code.claude.com/docs/zh-CN/setup)，完成后点击「重新检测」。

首次打开无需配置密钥即可查看胶囊和内置模型。没有可发现的线路时，打开线路面板按提示导入。启动会话需要已安装的 Claude Code 和可用凭据，首次控制 Terminal 时 macOS 可能请求自动化权限。应用可在进程内使用已安装的 Claude 桌面端字体，缺少时回退到系统字体和苹方，安装包不含字体文件。

## 维护者发版

运行 `bash scripts/release.sh`，需要 Python 3、Swift 和 macOS 系统工具。脚本检查源码和应用内常见敏感字符串、限制包内文件、运行测试、编译 Release、签名并校验。解压后在临时空目录初始化视图模型，检查内置模型、默认选择、空线路和版本一致性。此项自检不操作真实账户，也不覆盖图形窗口和系统授权弹窗。

在发布脚本完成后，可以从同一个已签名 ZIP 构建安装盘。

```bash
python3 -m venv /tmp/butler-installer
source /tmp/butler-installer/bin/activate
python3 -m pip install -r scripts/installer/requirements.txt
bash scripts/installer/build-dmg.sh
```

输出位于 `dist/release/`。分发时上传同一版本的 DMG、ZIP 及各自的 SHA-256 文件和 Ed25519 签名，保留 ZIP 供应用自动更新。脚本不会上传文件或更改仓库可见性。发布新版本前同步修改 AppConfig.swift 和 build.sh 中的版本、构建号，GitHub Release 标签使用对应的 vX.Y.Z。

私钥默认位于 `~/.config/claude-code-butler-release/ed25519.key`，权限为 600。请单独加密备份，切勿提交或分发。也可用 BUTLER_SIGNING_KEY 指向同一私钥。密钥丢失或不匹配时发版会停止。独立分支首次建立自己的签名身份时，用下列命令生成新密钥，将输出公钥同步到 AppConfig.swift 和 scripts/verify.swift，并通过可信渠道告知用户。

```bash
(umask 077 && swift scripts/sign.swift init /secure/path/ed25519.key)
swift scripts/sign.swift public /secure/path/ed25519.key
```


## 图标

圣诞像素图标参考 [Anthropic 官方演示中的 Clawd](https://github.com/anthropics/claude-code/blob/main/demo.gif)。仓库已包含 ICNS，日常编译无需重新绘制。修改图标时安装 Pillow，在项目根目录运行以下命令。

```bash
python3 Artwork/seasonal.py
cp Artwork/Clawd-Icons/Clawd-Christmas.icns Artwork/AppIcon.icns
cp Artwork/Clawd-Icons/Clawd-Christmas.png Artwork/Clawd-Christmas.png
```
