<p align="center">
  <img src="Artwork/Readme/glass-cover.webp" width="100%" alt="Claude Code 管家 · 在 macOS 菜单栏切换线路、查看用量、启动会话">
</p>

<p align="center">
  <a href="https://github.com/kunkunnaichun/claude-code-butler/releases/download/v0.2.3/ClaudeCodeButler-0.2.3-arm64.dmg"><img src="https://img.shields.io/badge/Download_for_Mac-v0.2.3-e06d49?style=for-the-badge&amp;logo=apple&amp;logoColor=white&amp;labelColor=292624" alt="下载 macOS 安装包 v0.2.3"></a>
</p>

<p align="center">
  <strong>Apple Silicon · macOS 26+ · 简体中文 / English</strong><br>
  <a href="https://github.com/kunkunnaichun/claude-code-butler/releases/download/v0.2.3/ClaudeCodeButler-0.2.3-arm64.dmg">直接下载 DMG</a>　·　<a href="#安装">安装</a>　·　<a href="docs/guide.md">使用指南</a>　·　<a href="Themes/README.md">材质工坊</a>　·　<a href="https://github.com/kunkunnaichun/claude-code-butler/releases">版本记录</a>
</p>

# Claude Code 管家

写代码时想知道今天用了多少 Token、哪条线路能用，或者还剩多少额度？点一下菜单栏的小菊花，就能看到。选好线路和模型，可以直接在终端里开始新会话。

**Claude Code Butler** is a native Mac menu bar app for switching Claude Code routes, launching terminal sessions and tracking usage locally. Press **⌘,** and choose **通用 → 语言 → English** to switch languages.

## 一眼看懂这周的用量

| 经典黑底 · 活跃日历 | 纸张 · 用量趋势 |
| :---: | :---: |
| <img src="Artwork/Readme/classic-transparent.webp" width="430" alt="经典黑底面板的八周活跃日历"> | <img src="Artwork/Readme/paper.webp" width="430" alt="纸张面板的三十天用量柱状图"> |

- **查用量**　读取本机 Claude Code 日志。点日历查看近八周活跃情况，悬停查看单日详情。
- **看费用**　优先使用日志中的费用，缺失时按模型参考价估算。可调整单价和倍率，实际费用以服务商账单为准。
- **查余额**　右键线路，选择「查询余额」。支持的服务商可自动识别，也可以设置低余额提醒。

截图使用示例数据。没有官方订阅也能看本地用量。真实额度条需要 [Claude Code 状态栏快照](docs/guide.md#主控面板额度条)，和第三方线路余额分开显示。

## 让面板适合你的习惯

<img src="Artwork/Readme/library.webp" width="100%" alt="材质工坊的实时预览和七款内置材质">

按 **⌘,** 打开材质工坊。先在左侧预览，再决定是否应用。喜欢原来的液态玻璃或经典黑底？可以只改卡片顺序，保留原来的配色。

终端和桌面可以分别安排布局。用 `.butlertheme` 分享作品，打开文件先预览，确认后再应用。

[试试示例材质](Themes/示例) · [制作自己的材质](Themes/README.md) · [给 AI 的材质制作指南](skills/butler-theme/SKILL.md)

<details>
<summary>查看布局编辑器和程序坞图标</summary>

<img src="Artwork/Readme/layout.webp" width="100%" alt="编辑主面板卡片布局">
<img src="Artwork/Readme/icons.webp" width="100%" alt="程序坞图标选择与预览">

</details>

## 安装

1. [下载 Claude Code 管家 v0.2.3](https://github.com/kunkunnaichun/claude-code-butler/releases/download/v0.2.3/ClaudeCodeButler-0.2.3-arm64.dmg)。无需登录 GitHub。
2. 打开 DMG，将管家拖进「应用程序」。手动升级前请退出旧版。
3. 从「应用程序」启动，点菜单栏图标展开面板。要启动终端会话，请先[安装 Claude Code](https://code.claude.com/docs/zh-CN/setup) 并配置可用账户或线路。

> **首次打开**　应用采用本地签名，尚未通过 Apple 公证。请核对下载来源并[验证安装包](docs/guide.md#可选的独立验签)。如果 macOS 提示无法验证开发者，请参阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)。如提示恶意软件、文件损坏或验签失败，请停止安装。

已有 v0.2.2？在「通用」点「检查更新」即可查看新版说明，确认后才下载。更早版本可能沿用自动安装设置。

## 数据与权限

用量统计在本机完成。线路校验、余额查询和更新检查需要联网。首次调用 Terminal 可能请求自动化权限。切换 Claude Desktop 网关会更改桌面配置并重启客户端，请先保存工作，只使用可信的线路。

[使用指南](docs/guide.md) · [构建与验签](docs/development.md) · [历史版本](docs/history.md) · [第三方许可](Resources/ThirdPartyNotices.txt) · [反馈问题](https://github.com/kunkunnaichun/claude-code-butler/issues)

独立开发的非官方工具，与 Anthropic 无隶属关系。
