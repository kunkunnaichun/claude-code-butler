# 构建与发布

以下命令在仓库根目录执行。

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
BUTLER_STRESS=3 bash scripts/test.sh --filter repeatedTransitions  # 使用临时数据在七套外观下做 63 轮切换
bash scripts/test.sh  # 运行单元测试（自动兼容 CLT 与中文路径 scratch-path）
bash scripts/build.sh # 编译并生成 dist/Claude Code 管家.app
```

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
