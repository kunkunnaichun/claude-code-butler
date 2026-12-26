# 材质工坊 · Theme Studio

打开「设置 → 材质工坊」，在「内置」「精选」或「我的」中点一款，左侧就会显示效果。勾号表示正在使用，边框表示正在预览。满意后点右上角「应用」。首次使用精选材质时，点「保存并应用」即可在「我的」中找到它。

## 调整一款材质

1. 在选中行点「自定义」。修改已保存的材质时，点「编辑」。
2. 在「布局」选一个排列方式，或拖动卡片名称排序。每行只有一个开关，用它隐藏或恢复卡片。终端和桌面可以分别排布，共用间距。
3. 只改布局时保留原来的配色。要改颜色、纹理和圆角，去「材质」打开「自定义配色与纹理」。在「信息」里可以改名和填写作者。
4. 点「保存并应用」切换两个面板。要先收藏新作品，选「… → 仅保存到『我的』」。取消编辑会回到刚才预览的材质。

## 导入和分享

双击「示例」中的 `.butlertheme` 文件，或选「… → 导入材质」。导入后先预览。下列四款也可直接在「精选」中试用。

| 作品 | 基底 | 质感 |
| --- | --- | --- |
| 月港 | 液态玻璃 | 夜蓝与月白 |
| 松烟 | 经典黑底 | 墨绿细纹 |
| 杏笺 | 纸张 | 暖杏织纹 |
| 紫电 | 石墨 | 紫色点阵 |

选中作品后，在「…」里点「导出材质包」即可分享文件。已保存的作品可另存副本。删除正在使用的作品前，先应用另一款。

「… → AI 创作」可复制带参数的提示词，交给自己选择的 AI，再粘贴 JSON 预览。扩展包里的 skills/butler-theme 可选用。发送前可检查提示词中的作品名、作者和描述。

## 制作文件

复制示例，旧版材质保留十个字段。包含布局时使用第 2 版，增加 layout 字段，见「月港总览」。使用 UTF-8 JSON，最多 64 KiB。名称不能以点开头或带首尾空格，作者可留空。名称与作者各至多 48 个字符，分别不超过 220、256 字节。禁用路径、代码、链接和控制字符。颜色用 #RRGGBB，浓度 0–80，圆角 0–24，描边 0–100，均为整数。可选值见 theme.schema.json。主面板会根据明暗调整颜色亮度。

## English

In Settings → Theme Studio, select a theme to preview it. The checkmark shows the active theme. Click Apply to use the selection on both dashboards. For a new featured theme, click Save & Apply.

Choose Customize on the selected row, or Edit for a saved theme. In Layout, choose a preset, drag cards to reorder them, or flip a switch to hide or restore a card. Terminal and Desktop have separate layouts and share spacing. In Style, turn on Custom colors & texture to change the original finish. Rename your theme in Info.

Double-click a sample or choose … → Import Theme to preview a file. Save & Apply updates both dashboards. To keep a new theme in Mine without switching, choose … → Save Without Applying.

Use … → Export Theme to share a `.butlertheme` file. AI Design copies a prompt for your preferred AI. Paste the returned JSON to preview it. For manual editing, start with a sample and follow theme.schema.json and the optional skill in skills/butler-theme.
