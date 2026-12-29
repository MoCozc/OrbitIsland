<a id="readme-top"></a>

<div align="center">

<p>
  <img src="docs/assets/orbitisland/app-icon.png" width="96" alt="OrbitIsland·环屿 App Icon">
</p>

<h1>OrbitIsland·环屿</h1>

<p>
  <strong>为 macOS 打造的宽景 AI 灵动岛 · 集多代理进度监控、网易云滚动歌词、天气、日历、待办、番茄钟与文件暂存于一体</strong>
</p>

<p>
  <img src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Architecture-Apple%20Silicon%20%26%20Intel-0071E3?style=flat-square" alt="Apple Silicon & Intel">
  <img src="https://img.shields.io/badge/Version-v1.0.0-22C55E?style=flat-square" alt="v1.0.0">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-555555?style=flat-square" alt="MIT License"></a>
</p>

<p>
  <a href="#acknowledgments">项目说明</a> ·
  <a href="#modules">核心模块</a> ·
  <a href="#widgets">扩展小组件</a> ·
  <a href="#music-lyrics">歌词精准同步</a> ·
  <a href="#gestures">手势与快捷键</a> ·
  <a href="#install">安装与构建</a> ·
  <a href="#privacy-license">隐私与协议</a> ·
  <a href="README.en.md">English</a>
</p>

<p>
  <img src="docs/assets/orbitisland/hero-panoramic.png" width="100%" alt="OrbitIsland·环屿宽景灵动岛总览：锁定顶部折叠栏宽度，展开后呈现四栏宽景舞台">
</p>

</div>

---

<a id="acknowledgments"></a>

## 项目说明与致谢

**OrbitIsland·环屿** 是基于优秀开源项目 **[RyanZhangNTU/codex-pacer](https://github.com/RyanZhangNTU/codex-pacer)** 进行二次开发与深度扩展的 macOS 原生应用，在此向原作者及所有上游贡献者致以诚挚感谢！

在完整保留多 AI 编程代理实时任务追踪、进度圆环与额度监控核心能力的基础上，本项目面向 macOS 桌面效率场景进行了全面重构与扩展：

- **宽景灵动岛交互架构**：采用「顶部折叠栏锁定宽度 + `720 × 176pt` 宽景展开舞台」设计，收纳 8 大桌面效率与媒体模块。
- **完全独立本地运行**：已断开全部上游自动更新（Sparkle 更新检测已默认关闭）、上游统计与推广连接，不依赖任何第三方服务器或账号登录，所有本地扩展数据均保存在本机。
- **开源协议**：继续遵循 [MIT License](LICENSE) 开源分发。

---

<a id="modules"></a>

## 宽景灵动岛与 8 大核心模块

<p align="center">
  <img src="docs/assets/orbitisland/modules-overview.png" width="100%" alt="OrbitIsland·环屿 8 大核心模块总览">
</p>

灵动岛采用 **「顶部栏锁定宽度 + 下方宽景舞台（`720 × 176pt`）」** 布局设计：

- **展开不挤占菜单栏**：顶部折叠栏宽度在展开前后保持锁定，不会横向拉宽或遮挡系统状态图标。
- **低矮宽幅一屏尽览**：下方横向排布高信息密度模块，兼顾视野与低干扰体验，可通过触控板双指横滑或键盘快捷键瞬间切换。

### 8 大核心模块一览

| 模块 | 核心功能 |
| --- | --- |
| **1. 环屿首页** | 四栏宽景舞台：双色时钟与实时天气、点阵月历、AI 实时任务与多服务配额环、迷你音乐控制器。 |
| **2. AI 任务指挥台** | 左侧汇总 Codex / Claude Code / DeepSeek Harness / WorkBuddy / Antigravity 实时任务（进度圆环、阶段图标、上下文用量、子代理、速度与用时），右侧展示多服务额度环与匀速配速刻度；点击任意任务可一键跳回对应对话窗口。 |
| **3. 音乐与滚动歌词** | 深度适配网易云音乐与系统音频，配备黑胶唱片动效、音频频谱与双语滚动歌词；支持 `media-control` 毫秒级全同步、辅助功能同步以及点击歌词行一键校准。 |
| **4. 天气全景** | 免 Key 接入 Open-Meteo，支持自动定位（含 IP 定位兜底）与手动搜索全球城市，呈现体感/湿度/风速等 2×2 指标与未来 4 小时气温柱。 |
| **5. 日历与时钟** | 双色大时钟、12/24 小时制、农历日期开关、支持周一/周日起始的交互月历（与首页点阵月历统一同步），以及系统日历近期日程时间轴。 |
| **6. 待办清单** | 纯本地 JSON 持久化保存，左侧回车速记与状态筛选，右侧随时勾选完成或清理。 |
| **7. 番茄钟与系统监控** | 自定义专注/短休时长、折叠栏实时倒计时、计时完成灵动横幅提醒与提示音；同屏查看 CPU / 内存 / 电池健康度与自动本地保存的速记便签。 |
| **8. 文件暂存托盘** | 从访达直接把文件拖到折叠状态的灵动岛即可自动展开并切换至暂存页，松手即完成收纳，支持随时拖出至其他应用或一键隔空投送（AirDrop）。 |

### 支持的 AI 编程工具

所有受支持的代理均提供**进度圆环、阶段图标、上下文用量、速度显示、完成/审批提醒与一键切窗**能力：

| AI 工具 | 任务追踪来源 | 额度与用量监控 |
| --- | --- | --- |
| **Codex** | App、CLI、SSH、Dot 任务 | 5 小时与每周额度、匀速配速、预测与重置券 |
| **Claude Code** | App、CLI、SSH、云端项目（含子代理与协作任务） | 5 小时与每周额度、匀速配速与消耗预测 |
| **DeepSeek Harness** | App、CLI | 账户余额、当日分时消费、预算与每轮估算花费 |
| **WorkBuddy** | WorkBuddy 与 WorkBuddy AI | 本月积分、额外积分、到期提醒与每轮积分 |
| **Antigravity** | App、CLI、SSH（含子代理） | 按模型组展示短期与每周额度 |

---

<a id="widgets"></a>

## 扩展小组件详解

<p align="center">
  <img src="docs/assets/orbitisland/widgets-showcase.png" width="100%" alt="OrbitIsland·环屿扩展小组件展示：天气全景、日历时钟、待办清单、番茄专注与系统监控、文件暂存托盘">
</p>

- **天气全景（Open-Meteo）**
  - 基于免费免 API Key 的 Open-Meteo 气象接口，开箱即用。
  - 支持系统自动定位并内置 IP 定位兜底，也可随时手动搜索并切换全球任意城市。
  - 宽景卡片直观呈现体感温度、湿度、风速、紫外线/气压指标与未来 4 小时气温变化柱状图。
- **日历与时钟**
  - 支持 12/24 小时制切换与农历日期显示。
  - 「每周起始日（周一 / 周日）」选项会统一同步作用于**环屿首页的点阵月历**与**日历详情页的交互月历**。
  - 授权系统「日历」权限后，右侧时间轴实时展示近期日程，并在月历对应日期下方标注彩色圆点。
- **待办清单**
  - 所有事项纯本地以 JSON 文件持久化保存，断网可用、重启不丢。
  - 左侧输入框支持回车极速新建，搭配状态筛选；右侧支持随时勾选完成、删除或一键清理已完成项。
- **番茄专注与系统监控**
  - 支持在设置中自定义专注与短休时长；专注进行中可在折叠栏实时显示倒计时，计时结束自动弹出灵动提醒横幅并播放提示音。
  - 同屏实时监测 Mac 的 **CPU 占用、内存使用率与电池电量/健康度**，并附带自动本地保存的速记便签。
- **文件暂存托盘**
  - 无需预先展开灵动岛：从访达或浏览器拖起任意文件经过折叠灵动岛时，面板会自动展开并切入「暂存」页，松手即收纳。
  - 暂存文件可随时拖出到邮件、微信、终端或其他任意窗口，也支持一键调用系统 **AirDrop（隔空投送）** 发送。

---

<a id="music-lyrics"></a>

## 🎵 音乐播放与网易云歌词精准同步指南

<p align="center">
  <img src="docs/assets/orbitisland/music-lyrics-sync.png" width="100%" alt="OrbitIsland·环屿网易云音乐播放与双语滚动歌词同步">
</p>

### 为什么需要配置歌词同步？

1. 从 **macOS 15.4+** 开始，系统收紧了 `MediaRemote` 私有接口权限，限制第三方应用直接读取系统 Now Playing 的精确播放进度与曲目时间轴。
2. 网易云音乐的「菜单栏歌词」采用**图片位图渲染**，系统辅助功能无法从中提取文本内容。

`OrbitIsland·环屿` 在**零权限**下即可通过系统音频状态感知网易云播放/暂停并自动拉取官方 LRC 与双语翻译；为了获得与网易云内拖拽进度条、切歌、暂停完全一致的实时同步体验，提供以下三种方式：

### 方式一（推荐 · 毫秒级全同步）：自行安装 `media-control`

接入开源工具 [`ungive/media-control`](https://github.com/ungive/media-control) 后，无需开启网易云桌面歌词即可实现毫秒级播放进度与歌词全自动同步。

1. **安装 Homebrew**（如本机已安装可跳过）：

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```

2. **通过 Homebrew 安装 `media-control`**：

   ```bash
   brew install media-control
   ```

3. **验证安装路径**（确认输出为 `/opt/homebrew/bin/media-control` 或 `/usr/local/bin/media-control`）：

   ```bash
   which media-control
   ```

4. **重启 `OrbitIsland·环屿`**：
   - 应用启动后会自动检测并接入 `media-control`。
   - 展开音乐模块后，若看到进度条旁亮起**绿色指示点**，即表示实时进度同步已生效——无需开启桌面歌词，在网易云内任意拖动进度条、切歌或暂停，歌词与进度条都会毫秒级实时跟随。

### 方式二（无需命令行工具）：授权辅助功能 + 开启网易云桌面歌词

如果不想安装命令行工具：

1. 打开「**系统设置 → 隐私与安全性 → 辅助功能**」，勾选允许 **`OrbitIsland·环屿`**。
2. 在网易云音乐中开启「**桌面歌词**」（注意：不是菜单栏歌词，因为菜单栏歌词为图片渲染无法读取）。
3. 开启后，灵动岛会自动读取桌面歌词内容并实时校准当前播放进度。

### 方式三（手动校准与偏移微调）

当使用蓝牙耳机存在音频延迟、或临时关闭了桌面歌词且未安装 `media-control` 时：

- **点击即对齐**：在展开的音乐详情页中，直接**点击当前正在唱的那句歌词**，即可一键将时间轴对齐到当前句。
- **默认偏移补偿**：点击音乐页中的「**微调**」按钮，或在「**设置 → 小组件**」中设置默认歌词偏移量，长久补偿蓝牙耳机等音频设备的固有延迟。

---

<a id="gestures"></a>

## 手势、快捷键与折叠栏布局

<p align="center">
  <img src="docs/assets/orbitisland/gestures-shortcuts.png" width="100%" alt="OrbitIsland·环屿手势操作、展开态键盘快捷键与折叠栏布局">
</p>

### 交互手势与形态控制

| 交互方式 | 说明 |
| --- | --- |
| **触控板双指横向轻扫** | 在展开的灵动岛面板上双指左右滑动，顺滑切换各个已启用模块（支持在「设置 → 位置与交互」中反转滑动方向）。 |
| **拖拽文件自动展开** | 从访达拖起文件经过折叠灵动岛时自动展开并切至「暂存」页，松手即完成暂存。 |
| **悬停 / 点击展开与固定常开** | 支持悬停或点击展开；点击顶部固定图标可让宽景面板保持常开，不受失焦或移开鼠标影响。 |
| **刘海岛 / 菜单栏 / 自由停靠** | 支持刘海灵动岛、菜单栏与自由移动三种模式；自由移动模式下可拖到屏幕任意边缘自动吸附停靠，提供纯黑、石墨、液态玻璃外观及四种尺寸。 |

### 展开态键盘快捷键

当灵动岛处于展开且光标不在文本输入框内时生效：

| 快捷键 | 功能 |
| --- | --- |
| `⌘1` ~ `⌘8` | 一键直达第 1 ~ 8 个已启用模块 |
| `←` / `→` | 向左 / 向右切换相邻模块 |
| `Space` | 播放 / 暂停当前音乐 |
| `Esc` | 立即收起展开的灵动岛 |

### 折叠栏左右扩展组件配置

前往「**设置 → 布局 → 折叠栏**」即可自由定制收起状态下显示的信息：

- **左侧扩展区域**：支持开启**实时滚动歌词**与**番茄钟倒计时**，与 AI 任务进度圆环无缝衔接。
- **右侧扩展区域**：支持开启**实时天气图标与当前温度**，与 AI 额度环并排展示。
- **模块显隐控制**：在布局设置中可随时按需开关宽景面板的 8 个模块，仅保留你最常用的工作流。

---

<a id="install"></a>

## 安装与使用

### 方式 A：下载 DMG 安装包（推荐）

1. 前往本仓库 **Releases** 页面下载 `OrbitIsland-1.0.0-macOS.dmg`。
2. 双击打开 DMG 镜像，将 **`OrbitIsland·环屿.app`** 拖入 **`Applications（应用程序）`** 文件夹。
3. **首次打开说明**：本版本为开源自签名发行包，未经过 Apple 付费公证。如果首次打开时 macOS 提示“无法验证开发者”或“文件已损坏”，请在终端执行以下命令清除系统隔离属性后重新打开：

   ```bash
   xattr -cr "/Applications/OrbitIsland·环屿.app"
   ```

### 方式 B：从源码构建

**环境要求**：`macOS 14.0+`、`Swift 6+`（Xcode 16+ 或对应 Swift 工具链）。

1. **克隆仓库**：

   ```bash
   git clone <your-repo-url>
   cd OrbitIsland
   ```

2. **（可选，强烈推荐）配置本机持久签名证书**：
   在本地登录钥匙串中创建自签名代码签名证书 `OrbitIslandLocalDev`，使重新编译后的应用保持稳定的签名标识，避免每次重新构建都需要重新授予「辅助功能」权限：

   ```bash
   bash scripts/native/setup-local-signing.sh
   ```

3. **快速构建应用**：
   构建脚本会自动优先使用 `OrbitIslandLocalDev` 证书签名，并将应用输出至 `dist/OrbitIsland·环屿.app`：

   ```bash
   bash scripts/native/build-fast.sh
   ```

4. **打包分发 DMG 镜像**：

   ```bash
   bash scripts/native/build-dmg.sh
   ```

---

<a id="privacy-license"></a>

## 隐私与开源协议

### 隐私承诺

- **纯本地运行，零统计上报**：无账号系统、无埋点统计、无上游自动更新或推广外链。
- **最小化读取 AI 会话日志**：仅读取本机 AI 编程代理已生成的日志文件，提取并展示任务标题、阶段、耗时与 token 统计，**从不保存或上传你的提示词与对话内容**。
- **本地存储与隔离**：待办清单、速记便签与小组件配置全部本地存储；共享屏幕时可开启「**隐藏项目名称**」隐去敏感工作区信息；天气功能直接向公开免 Key 的 Open-Meteo 获取气象数据。

### 开源协议与声明

- 本项目遵循 **[MIT License](LICENSE)** 开源，基于 **[RyanZhangNTU/codex-pacer](https://github.com/RyanZhangNTU/codex-pacer)** 二次开发。
- 内含 **[Zstandard](https://github.com/facebook/zstd)** 解压组件（BSD 许可）。
- `OrbitIsland·环屿` 为独立开源项目，与 OpenAI、Anthropic、DeepSeek、Google、腾讯及网易无隶属关系；文中提及的商标均归其各自所有者所有。

<div align="center">
  <br>
  <sub><a href="#readme-top">回到顶部 ↑</a></sub>
</div>
