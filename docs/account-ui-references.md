# 账户与订阅界面参考

2026 年 12 月 24 日查阅。星数为 GitHub 公开 API 当时返回的值。三位作者都在 README 中说明使用 Claude Code 进行 Vibe Coding。只参考公开截图和说明，没有引入上游代码、图像、认证流程或账户数据。

| 项目 | 星数 | 观察及采用方式 |
| --- | ---: | --- |
| [P233/claude-usage-app](https://github.com/P233/claude-usage-app) | 23 | 以套餐标识和两段独立进度区分短窗口与周用量。仅用于模拟预览。 |
| [lionhylra/cc-usage-bar](https://github.com/lionhylra/cc-usage-bar) | 16 | 参考紧凑的指标及重置提示布局。管家没有抓取交互式终端输出。 |
| [MariuszT/headroom-ai](https://github.com/MariuszT/headroom-ai) | 11 | 参考独立账户状态和刷新时间。按默认 CLI 配置、官方账户和桌面端分行，操作按钮与对应状态并列。 |

## 数据边界

主页面取本机 Claude Code 日志，按自然日显示全部线路的调用次数及 Token，包含缓存读写。近 14 天图表的橙色条表示今天，鼠标停留时显示日期和次数。图表不会推算订阅类型、用量百分比及重置时间。

订阅预览是独立的 SwiftUI 视图，仅使用内置示例。切换套餐与用量场景互不影响，不代表任何套餐的实际限额或权益。主控面板与订阅预览共用额度显示组件和「剩余 / 已用」设置。主控面板只在用户点选「查看示例」后展示带有模拟标识的用量。真实认证页只显示 CLI 明确返回的信息。关闭后销毁示例状态，不更新偏好设置。

## 回归

设置环境变量 `BUTLER_STUDIO_CAPTURE` 为已存在的输出目录并运行 `bash scripts/test.sh`。测试用临时目录生成本地日志，注入未登录和模拟网关状态，检查账户页及五种套餐预览。真实付费登录、额度与重置时间未验证。

## 费用与用量面板参考

2026 年 12 月 25 日核对 GitHub 公开星数、截图和 Claude 联合署名提交。署名说明有 AI 参与开发，无法判断整个项目的生成比例。仅参考信息排列与交互，未引入第三方素材或代码。

| 项目 | 星数 | 采用方式 | 开发记录 |
| --- | ---: | --- | --- |
| [AI Token Monitor](https://github.com/soulduse/ai-token-monitor/blob/main/docs/screenshots/overview.png) | 376 | 复用同一张每日趋势图，切换 Token 和费用。 | [提交](https://github.com/soulduse/ai-token-monitor/commit/a53a03ba04cc5e0b77a4fc80ad006207f5be6329) |
| [Usage](https://github.com/aqua5230/usage/blob/main/docs/showcase-v3.en.png) | 404 | 在现有用量行内显示金额，明细按需查看。 | [提交](https://github.com/aqua5230/usage/commit/e0bdfd9f35e7db6b766a2b0d810a404c9585a236) |
| [CCSeva](https://github.com/Iamshankhadeep/ccseva/blob/main/screenshots/dashboard.png) | 808 | 一行并排放置三个摘要数值，延用管家自己的主题。 | [提交](https://github.com/Iamshankhadeep/ccseva/commit/b8f3dd7950cad328990adea6929c4d9394e45bd7) |

## 活跃日历

参考 [AI Token Monitor 的 Activity (8 weeks)](https://github.com/soulduse/ai-token-monitor/blob/main/docs/screenshots/overview.png)。在终端趋势图和日历间切换，日历从周一开始，显示本周及前七周，未来日期留空。色阶按每日总 Token 的非零样本分位数划分，零用量单独显示。鼠标经过时预览，点击可固定一天。整块区域统一跟踪鼠标，留白保持上一个有效日期。总 Token 已含缓存读写。原调用、模型和费用统计仍保留 30 天窗口。额度条和日历使用当前主题的趋势图颜色。

参考 [首页传入的 8 周参数](https://github.com/soulduse/ai-token-monitor/blob/main/src/App.tsx)、[按周排列与分位数分档](https://github.com/soulduse/ai-token-monitor/blob/main/src/components/Heatmap.tsx) 和 [日期格与鼠标反馈](https://github.com/soulduse/ai-token-monitor/blob/main/src/components/HeatmapCell.tsx)。上游为 React，格子 14×14 CSS 像素，悬停放大 1.3 倍。管家使用原生 SwiftUI，沿用柱状图的卡片尺寸，左侧八列热力图每格高度 14 点，右侧显示图例与日期明细，格内只保留色阶。焦点框在日期之间平滑移动，减弱动态效果时关闭过渡。

对照了 [Claud-ometer](https://github.com/deshraj/Claud-ometer/blob/main/screenshots/overview.png)、[Agentlytics](https://github.com/f/agentlytics/blob/master/misc/screenshot.png)、[dsh-usage](https://github.com/Aisland-SJL/dsh-usage/blob/main/docs/images/panel.png) 的公开界面截图。
