# Claude Code 管家使用指南

[返回首页](../README.md) · [材质工坊](../Themes/README.md)

## 界面语言 / Language

点快捷面板右下角的设置按钮，或按 ⌘, 打开 App 设置，在「通用 → 语言」，可选「跟随系统」「简体中文」和 English。选择立即保存。默认跟随系统，中文环境使用简体中文，其他语言使用英文。线路名称、模型标识和第三方返回的原始内容保留原文。

Open Settings → General → Language (⌘,). Choose English, 简体中文 or System. Both languages ship in the same app. The dashboard shows remaining quota by default. Use **Show sample** to preview the bars without a subscription.

## 活跃日历 / Activity

终端面板里，点「7 天 / 30 天」旁的日历按钮查看本周和此前七周。每列从周一排到周日，颜色强度按当天总 Token 用量分档。悬停查看当天的调用、总 Token 和缓存读取，点击固定日期。点柱状图按钮返回原来的趋势图。两种视图共用同一张卡片，切换时原位淡入淡出。选择会自动保存，重新打开管家时恢复。开启系统「减弱动态效果」后直接切换。额度条与日历都使用当前主题的趋势图颜色。

Select the calendar next to 7d / 30d for an eight-week activity map. Hover over a day for usage or click to pin it. Select the chart icon to return to the trend. The app remembers the selected view across launches. Both views share a fixed footprint and respect Reduce Motion.

## 线路校验 / Route checks

点击「校验」后，悬停线路可查看模型列表请求耗时和时间。右键也能查看连接状态。被剔除的线路可在风控报告中查看原因。耗时包括网络往返和读取列表的时间，不能预测模型出字速度。沿用原有校验请求，不发送对话。

Click Check and hover over a route to see when the model list was checked and how long it took. Right-click for status. See Safeguards for excluded routes. The timing measures a model list request, including reading the response. It does not measure generation speed or send a chat message.

## 线路余额 / Route balance

在终端或桌面面板右键线路，打开「查询余额」。自动模式下首次打开即查询，无需填写路径或余额字段。选 15、30 或 60 分钟可立即查询，首次成功后按此间隔自动刷新。默认关闭，可单次查询。每次启动后从首次加载线路时恢复，收起面板后仍会刷新。手动暂停或移除线路会停止定时查询。失败时悬停显示错误和上次成功时间。自动识别 DeepSeek、OpenRouter、Moonshot（中国站）和硅基流动（中国站及国际站）的官方 API 域名。其他站点先不带密钥读取同源 /api/status，识别到 New API 后使用 /api/usage/token/，否则尝试 Sub2API 的 /v1/usage。仅向原站发送密钥，区分账户、套餐和密钥额度。无限密钥无法推断钱包余额。未匹配的站点可从右上角的查询方式菜单选择「自定义」，按服务商文档填写同源 HTTPS GET 路径和 JSON 余额字段（如 `/api/balance` 和 `data.0.balance`）。使用已有线路密钥，拒绝跳转。成功后保存规则，悬停显示本次运行中最后一次成功的余额和时间。

Right-click a route in Terminal or Desktop and select Check balance. Select 15, 30 or 60 minutes to check immediately with the existing route key and schedule checks after success. Auto-check is off by default. Checks resume when routes load, continue with the panel collapsed and stop for paused or removed routes. Hover to see failures and the last successful result. Presets cover DeepSeek, OpenRouter, Moonshot China and SiliconFlow (China and global). Automatic mode queries on first open. It reads public site metadata without credentials and supports New API and Sub2API responses. Key and subscription limits are labeled separately. Other formats can use Custom with a same-origin HTTPS GET endpoint and a numeric JSON field. Redirects are blocked. Successful settings persist. Hover shows the last successful balance and time until you quit.

### 低余额提醒 / Low balance alerts

首次查询成功后，在「线路余额 → 低余额提醒 → 设置」填写正数阈值并保存。仅在主动保存提醒时申请 macOS 通知权限。下一次成功查询时开始判断，低于阈值提醒一次，恢复到阈值或以上后才会再次触发。提醒按线路、余额类型和单位匹配，切换账户余额、密钥额度、套餐或币种后请重新设置。后台提醒需要开启自动查询，清除线路余额设置也会删除提醒。

After a successful check, choose **Low balance alert → Set up** and save a positive threshold. Butler requests macOS notification access when you save. Starting with the next successful check, it alerts once below the threshold and rearms after recovery. The rule is specific to the route, balance type and unit. Enable auto-check for background monitoring. Clearing balance settings removes the alert.

## 费用估算 / Estimated cost

终端 → 柱状图 → 预估费用，点击查看趋势，再点一次进入「价格管理」。点模型名称展开单价。也可以右键预估费用或点「账户与订阅」中的「今日预估」。如果未能合计，直接点「价格管理」。

默认使用美元。每条请求优先读取日志中的 `costUSD`（包括 0），其余按本地 LiteLLM 参考价估算。按模型匹配别名、日期后缀和服务商路径，分别计算输入、输出、缓存读取及写入。日志提供时长时单独计算 1 小时写入。手填任一单价会改为按该模型全部用量重算，空白字段沿用参考价，免费填 0。手填缓存写入价默认也用于 1 小时写入。重置该模型即可恢复自动计费。人民币只使用手填单价，切换币种不换算。

单价按每百万 Token 计。倍率默认 1，例如填 0.3 表示按参考价或手填价的 30% 计算，日志金额不变。所有线路共用同一倍率及模型价格。未知模型或缺少所需价格时不合计，防止低估。估算按当前价格回算，未包括历史调价、阶梯价及其他附加费，不能代替服务商账单。

Select **Est. cost** in the Terminal bar chart to view the trend. Click again or right-click to manage pricing. Select a model to expand its rates. USD uses recorded `costUSD` values first (including zero) and embedded prices otherwise. Manual model rates override recorded charges. Reset the model to restore automatic pricing. The multiplier applies to calculated costs across all routes. CNY requires manual prices. No currency conversion is performed. Missing prices prevent a total.

参考 [ccusage 计价说明](https://github.com/ryoppippi/ccusage/blob/main/docs/guide/cost-modes.md)。价格快照来自 [LiteLLM](https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json)（MIT）。维护者可运行 `python3 scripts/import-prices.py /path/to/model_prices_and_context_window.json` 重新生成离线表。应用无需联网获取价格。

## 主控面板额度条

终端和桌面面板都可显示「Claude Code 额度」。默认条长与数字表示剩余百分比，点卡片的切换按钮或到「通用 → 主面板 → 额度条」可改成已用。此设置也应用于订阅预览。「通用」里可隐藏整张卡片。警示色始终按实际使用率计算。

没有额度来源时，卡片显示「暂无数据」。点击「查看示例」演示两条进度条，点击「关闭示例」恢复。示例不会写入用量缓存，收到有效数据后自动退出。两个面板显示同一份 Claude Code 快照，无法据此判断桌面端账户额度。

可选的数据来源为 Claude Code 状态栏 JSON。已有状态栏脚本可将相同的标准输入副本传给管家可执行文件的 `--record-quota` 参数。它只缓存 `rate_limits.five_hour` 和 `rate_limits.seven_day` 的 `used_percentage` 与 `resets_at`（Unix 秒）。管家不会安装或替换状态栏脚本。窗口已过重置时间或快照超过 15 分钟后不再显示对应数字。

## 账户与订阅

从主窗口、程序坞右键菜单或终端面板的 Routes 标题右键菜单打开「账户与订阅」。这里分别显示 Claude Code 默认账户、默认 CLI 配置和 Claude Desktop 配置。第三方网关返回的令牌认证不代表官方订阅。套餐取自 CLI 明确提供的字段，邮箱只显示脱敏结果。桌面端官方模式不代表已登录。

没有官方订阅也可以查看本机今日调用次数、Token（含缓存读写）及近 14 天趋势。点「订阅预览」可以查看 Pro、Max、Team、Enterprise 和未知套餐的示例。右侧菜单可以模拟接近上限和窗口已用完。示例数据只出现在预览里，不代表真实账户或具体套餐权益。

在「新建会话」中选择 Claude 官方或已有第三方线路。启动官方会话前，管家会再次核对认证状态。官方命令在主目录执行，使用默认配置目录，移除子进程的网关、认证和模型覆盖变量，并通过 `--setting-sources ''` 跳过用户、项目及本地设置。这也会跳过这些设置里的钩子和自定义规则。现有配置文件和已运行的会话不变。官方登录需在终端中自行授权，完成后点「刷新状态」。

## 材质工坊

打开「设置 → 材质工坊」，或右键点程序坞图标选择「材质工坊」。在右侧选一款材质，左侧会立即预览。勾号标记正在使用的材质，边框标记预览中的材质。点右上角「应用」或按 ⌘Return，终端和桌面就会一起切换。只想试试看，直接关闭窗口即可。

「内置」支持 ⌘1 至 ⌘7 快速预览。上方可以切换终端和桌面。「预览选项」可以放大面板、更换背景，查看内置材质时还可以切换到模型选择、线路右键菜单和桌面操作确认。预览使用示例数据，面板里的按钮不会执行操作。

想调整卡片顺序或配色，点选中行的「自定义」。已有作品在「我的」中点「编辑」。详见[材质工坊指南](../Themes/README.md)。

## 设置演示

按 ⌘, 打开「通用」。切换额度条、用量图表和模型选择器时，旁边的小图会用示例数据展示效果。按 ⌘W 关闭窗口，管家仍在后台运行。

- **应用图标**　将鼠标移到图标上，在顶部的程序坞预览效果。点击图标才会保存。
- **显示位置**　点击下方选项即保存。点击预览中的管家图标，查看快捷胶囊从哪里打开。选择「仅菜单栏」并关闭主窗口后，程序坞固定项使用经典图标。要让程序坞持续显示所选图标，请选择「菜单栏和程序坞」或「仅程序坞」。
- **新建会话**　按 ⌘N 打开。顶部的示例只播放动画。要实际启动 Claude Code，请点击下方账户或线路旁的启动按钮。

也可以从程序坞右键菜单切换图标和入口。全新安装默认同时显示，旧版升级保留菜单栏入口。

## 切换桌面线路

点面板右下角的设置按钮，进入「材质工坊」，选择「液态玻璃」或「经典黑底」后点「应用」。终端和桌面会同时切换，重新打开管家时保留上次的选择。首次使用默认开启液态玻璃。更换外观不会应用待确认的桌面线路。

在「桌面」面板选择模型，再点选线路。橙色玻璃标出选中的线路，✓ 标出当前生效的线路。确认前可以改选或点 × 取消。核对线路和模型、保存 Claude 中的工作后，点「应用并重启」完成切换。

点面板下方的「…」展开更多操作。鼠标悬停或键盘聚焦时，按钮会显示名称。有可恢复的配置时，选择「恢复原配置」并点「确认恢复」。

## 桌面端注意事项

右下角新增「终端」和「桌面」切换。两端共用线路库，分别选择默认模型。用量和会话统计仍只覆盖 Claude Code 终端。

1. 将管家放进「应用程序」，打开「桌面」。首次使用请先安装支持第三方网关的 Claude 桌面版。
2. 校验线路，选择默认模型，点「切换」。核对网关地址，保存 Claude 中的工作，再点「应用配置」。管家会请求退出 Claude 并重新打开它。如果 Claude 未能退出，管家会放弃本次切换。
3. 桌面端聊天和 Code 都会使用所选网关，请只使用可信服务。第三方模式下部分云端功能可能不可用。当前仅支持兼容 Anthropic 协议的 HTTPS 网关和可识别的 Claude 模型名，不提供本地代理或模型别名转换。
4. 「官方登录」切回官方账户。「恢复原配置」恢复首次接入前的模式和选中项，包括原先使用的第三方配置。卸载或移动管家前请先恢复。

桌面凭据单独保存在 macOS 钥匙串。Claude 调用管家读取凭据时可能出现授权提示。若连接配置被外部修改，管家会拒绝提供凭据，请先恢复原配置再切换。本版尚未完成真实网关联调，也未经过 Apple 公证。

桌面配置管理参考 [CC Switch](https://github.com/farion1231/cc-switch)（MIT）和 [Claude 桌面版第三方配置文档](https://claude.com/docs/third-party/claude-desktop/configuration)。

## 应用内更新

v0.1.2 至 v0.2.1 使用旧的自动安装逻辑，可能会自动安装新版。如需手动选择时间，请在旧版设置中关闭「自动检查并安装」。升级到 v0.2.2 后沿用开关状态，开关仅控制后台检查。也可以随时在「通用」中点「检查更新」。

请将应用放在可写目录中，例如 ~/Applications。更新器先验证 SHA-256、Ed25519、包标识、版本、macOS 代码签名和启动自检，再原子交换应用目录。如果新版未在 20 秒内发回启动确认，更新器会尝试恢复旧版。网络或验签失败时保留现有版本，可点标题栏按钮查看原因。应用仍为 ad-hoc 签名，未经过 Apple 公证。

## 下载与安装

1. 在[发布页](https://github.com/kunkunnaichun/claude-code-butler/releases/latest)的 Assets 中选扩展名为 `.dmg` 的文件。如果该版本只有 ZIP，请解压应用后拖到「应用程序」。不要下载 Source code。
2. 双击 DMG，将左侧的小螃蟹拖到右侧的「应用程序」文件夹。已安装的用户请先退出旧版。没有系统目录写入权限时，可以拖到个人目录中的 Applications 文件夹。
3. 从「应用程序」打开管家，推出安装盘。点击桌面上的胶囊展开面板。

![安装盘布局](../Artwork/Installer.png)

### 如果 macOS 提示无法验证开发者

本应用使用 ad-hoc 签名，尚未通过 Apple 公证。请先确认文件来自本项目的发布页。确认来源可信且校验通过后，如系统提供「仍要打开」，可在「系统设置 → 隐私与安全性」查看该选项。若系统报告恶意软件、文件损坏或验签失败，请停止安装。参阅 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。

### 可选的独立验签

将同一版本的安装包、同名 `.sha256` 和 `.sig` 放在同一目录。以下示例在可信源码目录执行，需 Swift 工具链。ZIP 的验证方式相同。

```bash
archive=~/Downloads/ClaudeCodeButler-0.2.4-arm64.dmg
(cd "$(dirname "$archive")" && shasum -a 256 -c "$(basename "$archive").sha256") &&
swift scripts/verify.swift "$archive"
```

### 第一次使用

如果未检测到 Claude Code，请打开[官方安装指南](https://code.claude.com/docs/zh-CN/setup)，完成后点击「重新检测」。

首次打开无需配置密钥即可查看胶囊和内置模型。没有可发现的线路时，打开线路面板按提示导入。启动会话需要已安装的 Claude Code 和可用凭据，首次控制 Terminal 时 macOS 可能请求自动化权限。应用可在进程内使用已安装的 Claude 桌面端字体，缺少时回退到系统字体和苹方，安装包不含字体文件。
