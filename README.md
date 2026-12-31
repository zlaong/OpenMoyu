<p align="center">
  <img src="assets/icon/AppIcon-1024.png" alt="OpenMoyu App Icon" width="144" height="144" />
</p>

<h1 align="center">OpenMoyu</h1>
<p align="center">你的 AI 娘桌面摸鱼伴侣</p>
<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT" /></a>
  <img src="https://img.shields.io/badge/platform-macOS-black?logo=apple" alt="macOS" />
  <img src="https://img.shields.io/badge/Swift-5-orange?logo=swift&logoColor=white" alt="Swift 5" />
  <img src="https://img.shields.io/badge/Electron-38-47848F?logo=electron&logoColor=white" alt="Electron 38" />
  <img src="https://img.shields.io/badge/assets-CC%20BY--NC--SA%204.0-ff69b4" alt="Assets: CC BY-NC-SA 4.0" />
  <img src="https://img.shields.io/badge/status-personal%20use-ffb347" alt="Personal use" />
</p>

> ⚠️ **说明：本项目目前尚未开发完毕，仅用于自用娱乐，不是正式发布版本。功能、界面、接口和素材都可能随时调整。**

## 项目简介

盯着终端等 AI 写代码太无聊？OpenMoyu 把你的 OpenCode 工作状态变成桌面上会随时换装的二次元 AI 娘——模型负责干活，她负责陪你摸鱼。

这是一个 macOS 菜单栏 + 桌面宠物应用，直接通过 tailnet 读取 Mac mini 上的 OpenCode 服务，根据活跃会话的模型与运行状态切换角色动画、头顶气泡和菜单栏图标；菜单栏面板和主窗口还可以直接处理权限确认、表单提问，并查看每个活跃对话的进度。

## 界面预览

### 主窗口 · 角色与动作预览

![OpenMoyu 主窗口](assets/screenshots/settings-main.png)

宽屏桌面应用布局：左侧固定导航（常规 / 角色 / 桌宠 / OpenCode 服务 / 关于），右侧内容区。角色页上方展示四位角色，下方是**动作预览**——点右侧动作按钮切换动作，点画面可重播。点角色卡片只进入预览（「待切换」），再点右下角「切换为「××」」才会真正切换。

### 菜单栏面板

Animal Crossing 风格的暖色手账面板：顶部是当前活跃角色、台词和三个小操作按钮（打开 OpenCode / 桌宠显隐 / 设置），中间展示待你处理的请求、活跃对话进度和结果通知。

| 活跃对话进度 | 等你确认（权限） | 等你回答（提问） |
| :---: | :---: | :---: |
| <img src="assets/screenshots/panel-multi.png" width="300" alt="活跃对话进度" /> | <img src="assets/screenshots/panel-permission.png" width="300" alt="等你确认" /> | <img src="assets/screenshots/panel-question.png" width="300" alt="等你回答" /> |
| 每个对话显示模型、状态、耗时和最近动作步骤；鼠标悬停可中断 | 直接点拒绝 / 总是允许 / 允许，不用切回 OpenCode | 选项、自由输入、多选、是/否，提交即继续 |

| 完成通知 | 出错通知 |
| :---: | :---: |
| <img src="assets/screenshots/panel-done.png" width="300" alt="完成通知" /> | <img src="assets/screenshots/panel-error.png" width="300" alt="出错通知" /> |
| 你不在时任务完成，顶部出现绿色结果横幅与步数/用时 | 执行失败显示红色横幅与错误原因 |

### 状态图标拆解

![菜单栏状态图标设计稿](assets/design/menubar-icons-mock.png)

顶部菜单栏用「19pt 单色小鱼 + 两字状态」表达当前状态；图标始终只有一条完整小鱼，不加角标/圆徽章，靠眼神、尾巴姿态和贴身小细节区分状态：

| 状态 | 菜单栏文字 | 小鱼姿态 | 桌宠动作 |
|---|---|---|---|
| 干活中 | 干活 | 身后两条速度线，两帧错位摆动 | 写毛笔字 / 侦探搜索 / 工作加班（按工具分类） |
| 思考中 | 思考 | 上瞟半闭眼 + 两颗小气泡，两帧上冒复位 | 思考冒泡 |
| 整理中 | 整理 | 嘴下叼一张小纸页 | 清点归档 |
| 等你 | 等你 | 眼睛放大 + 尾巴上翘 | 原地踱步张望 |
| 完成 | 完成 | 笑眼弧线 + 整鱼轻仰、尾巴抬高 | 雀跃庆祝 + 头顶喷出彩屑彩带 |
| 出错 | 出错 | 平线眼 + 额前汗滴 + 尾巴下垂 | 垂头叹气冒汗 |
| 空闲 | 空闲 | 普通小鱼 | 待机呼吸 / 打盹 |
| 连接中 | 连接 | 身体前倾 + 尾巴左右摆动，两帧循环 | 等待连接 |
| 离线 | 离线 | 空心描边小鱼 | 哭泣提示 |

### 桌面宠物与头顶双气泡

<p align="center">
  <img src="assets/design/top-hud-mock.png" width="620" alt="桌宠头顶双气泡设计稿" />
</p>

桌面透明角色跟随当前活跃模型换装（如图中 DeepSeek 大肥鱼的侦探搜索动作）。头顶同一个位置会在两种形态之间切换：

- **说话时 · 台词气泡**：暖米白纸团底 + 柔和暖棕投影，左上角斜贴一颗豆形情绪名牌（平常 / 得意 / 吐槽 / 担心 / 安慰），台词里用 `[[ ]]` 标记的关键短语会显示为青蓝色高亮；最多 3 行，只有说话气泡带底部圆润小尖尾。
- **不说话时 · 状态胶囊**：同一套纸团质感的无尾胶囊；单状态显示左侧浅色圆徽章 + 深色状态词，干活中直接排子任务图标与文字（同类合并 `×N`，最多 3 类，超出折叠 `+N`）。
- 两种形态以气泡尾巴尖为同一锚点，切换时旧形态淡出缩小上移，新形态从 86% 回弹到 100%，退场后半程新形态就开始冒出，过渡连贯不空档。

### 头顶图标与状态对照

![手绘贴纸风图标设计稿](assets/design/icon-set-mock.png)

头顶图标改用一套 24×24 圆头粗线的手绘贴纸风矢量图标（单色模板，可按场景染成白色、状态色或子任务蓝），和暖色纸团气泡保持同一套手账语言；对应关系如下：

| 图标 | 对应动作 / 状态 | 说明 |
|---|---|---|
| `>_` 终端 | 跑命令 / 跑代码 | Shell、bash、terminal、execute 等 |
| 铅笔 | 改文件 / 写文件 | edit、write、apply_patch、multiedit 等 |
| 放大镜 | 搜代码 / 找文件 | grep、glob、list、ls、find |
| 地球 | 查资料 / 开浏览器 | webfetch、websearch、fetch、browser |
| 纸页 | 读文件 / 记待办；状态「整理中」 | read、cat、open；todowrite、todo、plan |
| 小旗 | 派任务 | task、subagent |
| 星星 | 用技能；情绪「得意」 | skill；说话气泡豆形名牌 |
| 感叹号 | 问问题 / 等你回答；状态「等你确认」；情绪「担心」 | question、ask；挂起的权限或提问 |
| 齿轮 | 干活 / 外部工具 | 没有具体子任务或未识别工具时的兜底 |
| 扳手 | 状态：干活中 | 干活中但还没有具体子任务时显示 |
| 灯泡 | 状态：思考中 | 模型推理阶段 |
| 对勾 | 状态：搞定啦 | 任务成功完成，胶囊轻弹并喷出彩屑彩带 |
| 叉号 | 状态：出错了 / 离线 | 出错时胶囊左右抖动 |
| 月亮 | 状态：空闲 | 待机打盹 |
| 省略号 | 状态：连接中 | 等待连接 |
| 引号 | 情绪：平常 | 说话气泡豆形名牌 |
| 汗滴 | 情绪：吐槽 | 说话气泡豆形名牌 |
| 爱心 | 情绪：安慰 | 说话气泡豆形名牌 |

- 同类子任务合并为 `×N`，最多展示 3 类，超出折叠为 `+N`
- 干活中有多枚子任务时不再显示左侧圆徽章，直接以子任务芯片排布并保留逐字波浪弹跳；其他状态显示「圆徽章图标 + 深色状态词」
- 完成时的彩屑和彩带使用固定图层池复用，不再每次完成都新建几十个图层
- 说话气泡与状态胶囊共用同一套纸团质感（米白纸底、浅暖棕细线、柔和投影）；气泡透明度只作用于纸面，文字、图标和豆形名牌始终保持清晰

### 消息通知拆解

| 类型 | 触发时机 | 面板表现 | 可执行操作 |
|---|---|---|---|
| 权限确认 | OpenCode 发起 `permission.asked` / 轮询到挂起权限 | 顶部黄色纸卡「等你确认」，显示动作和资源路径 | 拒绝 / 总是允许 / 允许 ♡ |
| 表单提问 | OpenCode 发起 `form.created` / 轮询到待回答表单 | 顶部蓝色纸卡「等你回答」，按字段渲染选项或输入框 | 选择 / 输入 / 提交回答 |
| 完成通知 | 会话执行成功结束 | 绿色横幅「搞定啦 ✧ 会话名」，显示执行步数和耗时 | 查看（打开 OpenCode）/ 关闭 |
| 出错通知 | 会话执行失败 | 红色横幅「呜…出错了」，直接显示错误原因 | 查看 / 关闭 |

> 等待权限或提问时，菜单栏会切换为「等你」并闪烁感叹号，桌宠气泡和头顶状态同步提示；提交后等待卡片自动消失并恢复后续进度。

## 功能特性

### 菜单栏与菜单栏面板

- 顶部菜单栏：单色小鱼图标 + 两字状态（干活 / 思考 / 整理 / 等你 / 完成 / 出错 / 空闲 / 离线 / 连接）
- 左键和右键都打开同一套菜单栏面板（不再维护第二套原生菜单）
- 面板顶部：当前活跃角色头像、角色名牌、状态胶囊、角色台词；右上角三个小圆按钮：打开 OpenCode、桌宠显隐、设置
- 等你处理：权限请求直接审批、提问表单直接填写提交，支持选项、自由输入、多选、布尔和数字字段
- 活跃对话：最多显示 5 个活跃对话，每个对话展示模型、状态、耗时和最近步骤（已完成 / 进行中），鼠标悬停显示中断按钮
- 结果通知：最近一次完成 / 出错显示在面板顶部，15 分钟内有效，可关闭，点开可跳转 OpenCode
- 空闲 / 离线：空闲显示当前角色打盹插画；离线显示错误原因与重新连接 / 打开设置入口
- 面板高度随内容自适应，内容超出屏幕时自动滚动

### 桌面宠物

- 透明角色窗口：可在屏幕间置顶、拖动、点击互动、双击打开 OpenCode；右键打开轻量菜单（静音 / 贪睡 / 切换角色 / 打开工作台 / 隐藏）
- 四套统一画风形象：大肥鱼（DeepSeek）、花花娘（Claude）、白龙娘（GPT）、猫娘（Gemini）
- 多模型同时活跃：主角色跟随最近活跃模型，切换角色时带缩放淡出 / 弹入效果
- 干活中细分为三档动作：改 / 写文件 → 写毛笔字，搜代码 / 查资料 / 开浏览器 → 侦探搜索，其余 → 工作加班；分类稳定 1.5 秒且当前动画至少播 3 秒后才平滑切换
- 拖拽使用系统原生窗口拖拽，拖动期间暂停气泡与状态刷新，松手后补刷
- 空闲休眠：空闲超过设定分钟数后桌宠自动退场，OpenCode 再次活跃时自动重新进入

### 头顶双气泡（说话气泡 / 状态胶囊）

- 样式：暖米白纸团（`#fffef8`→`#fbf4e4`）+ 浅暖棕细线 + 柔和暖棕投影，无黑色硬描边；仅说话气泡底部带圆润小尖尾，状态胶囊没有尾巴
- 说话时：显示台词气泡，左上角豆形情绪名牌（平常 / 得意 / 吐槽 / 担心 / 安慰）承载情绪图标与情绪词；台词里 `[[重点]]` 会渲染为青蓝色高亮，兼容模型偶尔输出的 Markdown 粗体
- 台词先按整句固定气泡尺寸，再在本地逐字显现（约 0.35–0.6 秒，标点处略停顿），像动森对话一样打字机效果，气泡宽高和换行不会跳动；网络请求仍是非流式一次拿完整句
- 不说话时：显示状态胶囊；空闲 / 思考中 / 整理中 / 等你确认 / 搞定啦 / 出错了 / 连接中 / 离线等单状态显示「圆徽章图标 + 深色状态词」
- 干活中：直接显示子任务芯片（图标 + 文字 + 数量，同类合并为 ×N，最多 3 类，超出折叠为 +N），有多枚子任务时不显示左侧圆徽章
  - 动作分类：跑命令 / 跑代码 / 改文件 / 搜代码 / 查资料 / 开浏览器 / 读文件 / 派任务 / 用技能 / 记待办 / 外部工具
  - 还没有子任务时退回扳手图标 +「干活中」
- 等你确认优先级最高（挂起的权限或提问），状态词直接显示「等你确认」，完成后恢复后续状态
- 动效：子任务图标和文字从左到右逐个波浪弹跳；等你确认图标呼吸脉冲；出错抖动；搞定啦胶囊轻弹并喷出彩屑彩带（图层池复用，最多 24 片彩屑 + 7 条彩带）
- 双气泡切换：两种形态共用头顶插槽，以尾巴尖为锚点做回弹缩放与淡入淡出，旧形态淡出后半程新形态就已开始冒出
- 透明度：只影响纸面底色和投影，文字、图标、豆形名牌始终保持清晰

### 小监工工作台（主窗口）

原设置窗口升级为「小监工工作台」，关闭后销毁窗口与预览播放器，桌宠和菜单栏继续在后台运行：

- **今日页**：正在盯的会话、等你拍板、今日完成与说话花费；最近播报、今日小结与桌宠当前状态
- **会话页**：每个会话的一句话结论、执行思路关键节点（可标记「这里走偏了」）、执行步骤与统计，支持复制复盘与打开 OpenCode
- **播报记录页**：桌宠说过的每句台词按时间线留存，按总结 / 等你 / 完成 / 出错筛选，点任意一条跳回对应会话复盘
- **角色与播报页**：四位角色 2×2 卡片与动作预览；播报话量（安静 / 标准 / 话多）、语气倾向（平常 / 轻度吐槽 / 多些鼓励）、播报时机开关与实时台词预览
- **设置**：收拢原常规（窗口置顶、开机自启动、刷新状态、Token Hub、退出）、桌宠界面（大小、气泡透明度、轮廓光晕、省电、空闲休眠、位置重置）、桌宠模型（说话开关、服务地址 / 模型 / 密钥、节奏、Token 消耗与单价）与 OpenCode 服务连接
- **关于页**：当前形象、版本信息、素材署名与许可

播报记录与会话快照本地保存在 `~/Library/Application Support/OpenMoyu/journal.json`，默认保留 30 天。桌宠还支持右键菜单：静音 30 分钟、贪睡 1 小时、切换角色、打开工作台、隐藏桌宠；菜单栏面板的会话卡片新增「查看思路」、底部新增「播报记录与历史通知」入口。

### 窗口与 Dock 行为

- 平时只驻留菜单栏和桌面宠物，不占 Dock
- 打开主窗口（设置页）时临时切换为普通应用，Dock 中显示图标；关闭窗口真正销毁后立即退回纯菜单栏模式，图标和运行小圆点一起消失
- 手动从 Dock / 应用程序启动会弹出主窗口；登录自启动时不弹窗，只后台待命

## 技术架构

- **Electron 版**：`OpenMoyu.app`（Web 技术，直接播放透明 WebM）
- **Swift 原生版**：`OpenMoyu.app`（AppKit/SwiftUI + 自研透明视频播放器，目标是把 Intel 机型资源占用压到最低）
  - 用 `AVAssetReader`（VideoToolbox 硬件解码）读取 `.mov`，拿到 `CVPixelBuffer` 的 IOSurface 零拷贝纹理，再经 Metal shader 直接绘制到 `CAMetalLayer`，不再经过 AVPlayer / AVPlayerLayer / CoreAnimation 的透明视频合成链路
  - 新版高清 DeepSeek 素材（鲸鱼娘）使用「单流拼帧」HEVC：把颜色 YUV 与灰度 alpha 并排拼进同一个 yuv420p 帧（左半颜色 Y、右半 alpha Y，色度复用左侧），只开一个 VideoToolbox 解码会话；相比原来的颜色层 + alpha 层双流（其余角色仍在用），解码会话、读取线程和 IPC 开销减半，Metal shader 同时支持两种素材格式；素材统一为 24fps，播放时钟按屏幕刷新率对齐（能整除 24 的 120/144Hz 屏走 24fps，60Hz 屏保留 60Hz vsync 的 3:2 节奏；低帧率模式隔帧到约 12fps）
  - 早期 HEVC with Alpha 单文件路径（把透明通道作为独立 alpha 层编码、AVAssetReader 解成 32BGRA）在 Intel 机器上实测解码辅助进程明显更慢，现已只保留给旧版低清拖拽素材（a101）使用
  - 每条新版高清动画按整段 alpha 并集包围盒记录裁剪框（`tools/crops.json`），转码时直接裁掉透明画布再编码，播放时再按裁剪框摆回原画布位置；既减少解码像素量，又缩小 GPU 填充面积与 WindowServer 合成脏区域
  - 双显卡 Intel Mac 上优先选择低功耗 / 核显设备，并声明 `NSSupportsAutomaticGraphicsSwitching`，避免唤醒独显
  - 旧版低清 DeepSeek 拖拽素材（960×540 / 24fps）仍走 HEVC-alpha 单文件 + BGRA 路径
  - 设置窗口使用独立的 `SettingsStore` 发布源，只跟随设置数据变化，不被桌宠每秒状态刷新拖累重绘

## 性能实测

在 MacBook Pro 16 英寸（2019，Intel Core i9-9880H / Intel UHD Graphics 630 + AMD Radeon Pro 5500M，macOS 15.8.4，Retina 屏，默认桌宠大小）上对 Swift 原生版做了实测，运行期间保持桌宠动画播放与头顶气泡刷新：

| 指标 | 实测结果 | 备注 |
|---|---|---|
| CPU 占用（单核口径） | 约 5%–13%，平均约 9%（约 0.09 个核心） | `ps` / `top` 的 100% = 1 个核心；这台 8 核 16 线程机器上折合整机约 0.6%，Activity Monitor 看整机占比不到 1%。主要来自桌宠动画视频的硬件解码与 Metal 渲染，气泡/图标刷新几乎不占 CPU |
| 内存占用（RSS） | 稳定约 83MB | 连续采样无持续上涨；物理占用约 68MB，历史峰值约 99MB |
| 动画图层内存 | CoreAnimation 约 0.6MB / 26 个区域 | 彩屑彩带改为图层池复用后不再随完成次数堆积 |
| 显存 / 解码缓冲 | IOKit 约 15.5MB，IOSurface 约 12.8MB | 双缓冲画面与 VideoToolbox 解码缓冲 |
| GPU 占用 | 核显 Intel UHD 630 约 12%，独显 AMD Radeon Pro 5500M 0% | 播放器主动选择低功耗核显设备，避免唤醒独显 |
| 能耗指数 | 约 9–12（系统 `top` POWER） | 与一个核心以内的持续 CPU 占用一致 |
| 泄漏检测 | `leaks` 报告 0 leaks / 0 bytes | 未见内存泄漏 |

与改版前相比：CPU 基本持平（单核口径不到 0.15 核，瓶颈仍在动画视频解码），内存稳定水位从约 108MB 降到约 83MB，动画图层内存从彩屑触发时的 20.6MB / 88 个区域降到约 0.6MB / 26 个区域；完成彩屑不再每次新建约 60 个图层，而是复用固定图层池（24 片彩屑 + 7 条彩带）。

主要优化手段：透明视频硬件解码 + Metal 零拷贝直绘 + 低功耗核显、遮挡/休眠时暂停视频、动画迁移到 Core Animation、彩屑图层池复用、气泡文字与图标位图缓存（图标缓存同时按颜色区分，避免串色）。

测试方法：在真实运行中的 MacBook 上用 `ps` / `top`（采样 `%cpu`、`rss`、POWER；其中 `%cpu` 为单核口径，100% 等于占满 1 个核心，不是整机百分比）、`vmmap --summary`（physical footprint / CoreAnimation / IOKit / IOSurface）、`ioreg -c IOAccelerator`（GPU 利用率与视频上下文数）、`leaks`（泄漏检测）观测。

## 目录结构

```
main.js                         Electron 主进程（状态机、SSE、托盘、设置窗口）
preload.js                      渲染进程 IPC 桥
renderer/pet.html               桌面宠物窗口
renderer/menubar.html           菜单栏状态面板
renderer/settings.html          设置窗口
swift/Sources/                  Swift 原生版源码
  Models.swift                  配置与状态模型
  TransparentVideoPlayer.swift  AVAssetReader + Metal 透明视频播放器（裁剪、循环、帧调度）
  PetController.swift           状态机、OpenCode 连接、菜单栏与窗口控制
  PetWindow.swift               桌宠窗口与头顶双气泡切换
  PetHud.swift                  头顶台词气泡、状态胶囊、豆形名牌与手绘贴纸矢量图标
  PetTalk.swift                 桌宠说话提示词、兼容接口调用与台词清理
  MenuPanelView.swift           菜单栏状态面板
  SettingsView.swift            设置主窗口（侧边栏 + 角色 / 动作预览）
  MenuBarIcon.swift             菜单栏小鱼图标
  main.swift                    应用入口与 Dock / 主窗口生命周期
tools/                          素材清洗、提取、转换与打包脚本
  despill-webm.py               去除绿幕边缘溢色 + alpha bleed，重编码透明 VP9 WebM
  build-swift-assets.py         生成 HEVC 透明 mov + skins.json（含裁剪框）
  crops.json                    新版 DeepSeek 动画的透明区域裁剪框元数据
assets/avatars/                 菜单栏面板与对话卡片使用的角色头像
assets/screenshots/             README 截图
assets/design/                  双气泡与手绘图标设计稿（HTML 源文件 + PNG）
assets/icon/                    App 图标（AppIcon-1024.png / AppIcon.icns）
THIRD_PARTY_NOTICES.md          第三方素材署名与许可
LICENSE                         MIT License（仅覆盖项目代码）
```

> 说明：`assets/anims/`、`assets/skins/`、`assets/swift/` 是大体积动画素材（含转换后的 mov/webm），不纳入 Git 仓库；`tools/crops.json` 为体积很小的裁剪框元数据，随代码仓库提交。

## 开发与打包

```bash
# Electron 版
npm install                 # 安装 Electron
npm run build:assets        # 生成 assets/skins（需要 ffmpeg + Pillow）
python3 tools/extract-fish-assets.py <fish-pet 的 gui-experimental.cjs 路径> assets/anims
npm start
npm run package:mac         # 产出 dist/OpenMoyu.app

# 高清素材清洗（绿幕源 → 透明 VP9 WebM）
python3 tools/despill-webm.py <原始.webm> <输出.webm> [--crf 28]

# Swift 原生版（在 Mac mini 上编译 universal：Apple Silicon + Intel）
python3 tools/build-swift-assets.py   # 生成 assets/swift（DeepSeek 高清动作为单流拼帧 mov，其余角色为颜色层 + alpha 层双 mov，旧版为 HEVC-alpha mov；读取 tools/crops.json）
bash tools/package-swift.sh           # 产出 dist/OpenMoyu.app
```

打包产物信息：

| 项目 | Electron 版 | Swift 版 |
|---|---|---|
| App 文件名 | `OpenMoyu.app` | `OpenMoyu.app` |
| 显示名称 | `OpenMoyu` | `OpenMoyu` |
| 进程 / 可执行文件 | `OpenMoyu` | `OpenMoyu` |
| Bundle ID | `com.zlaong.openmoyu` | `com.zlaong.openmoyu.swift` |
| 安装位置 | `/Applications/OpenMoyu.app` | `/Applications/OpenMoyu.app` |

本机自用不需要付费开发者账号；只有对外分发才需要公证。

## OpenCode 服务连接

默认使用**本地 OpenCode 服务**：程序会自动读取 `~/.local/state/opencode/service.json` 里的实际地址和密码，不需要手动配置。

需要连接远程 / 自定义服务时，在主窗口「OpenCode 服务」页选择「自定义 / 远程服务」，填写服务地址（`http://IP:端口`）和密码（对应 OpenCode 的 `OPENCODE_SERVER_PASSWORD`），可以点「测试连接」先验证。旧版配置文件没有 `connectionMode` 时，会把原来填过的远程地址自动保留为自定义模式。

## 配置

配置文件位置：`~/Library/Application Support/OpenMoyu/config.json`

```json
{
  "connectionMode": "local",
  "opencodeUrl": "",
  "opencodePassword": "",
  "tokenHubUrl": "",
  "skinMode": "auto",
  "skinId": "deepseek",
  "scale": 1,
  "bubbleOpacity": 1,
  "idleSleepMinutes": 5,
  "petVisible": true,
  "alwaysOnTop": true,
  "pos": null
}
```

- `connectionMode`：`local`（自动检测本地服务）或 `custom`（使用 `opencodeUrl` / `opencodePassword`）
- `skinMode` / `skinId`：自动跟随当前活跃模型，或固定显示指定形象
- `scale`：宠物缩放比例（60%–180%）
- `bubbleOpacity`：气泡与状态胶囊的纸面透明度（0.3–1.0，只影响纸面底色与投影，文字保持清晰）
- `idleSleepMinutes`：空闲多少分钟后自动退场休眠（0 表示关闭，默认 5 分钟）
- `tokenHubUrl`：可选的 Token Hub 看板链接，填写后主窗口与菜单栏会出现看板入口

首次启动会自动从旧目录 `OpenCodePet/config.json` 迁移配置（如果新目录还没有配置）。

## 开源与第三方组件

本项目**代码**采用 [MIT License](LICENSE)；但角色立绘、动画与头像等**素材**采用非商业许可，不适用 MIT。第三方组件与素材清单如下，完整署名与许可见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)：

| 组件 / 素材 | 用途 | 许可 / 说明 |
|---|---|---|
| OpenMoyu 自研代码 | Electron / Swift 应用源码、界面、状态机与工具脚本 | MIT License |
| [Electron](https://www.electronjs.org/) 38 | Electron 版运行时（内置 Chromium / Node.js） | MIT；Chromium / Node.js 遵循各自开源许可，未修改分发 |
| [crosspet](https://github.com/lokicorvus/crosspet) | 角色立绘形象与 `assets/avatars/` 头像素材 | CC BY-NC-SA 4.0（署名、非商业、相同方式共享） |
| [aboutme-pets](https://github.com/hunmer/aboutme-pets) | Claude / GPT / Gemini 角色动作精灵图（转换为 Swift 版透明 `.mov`） | 仓库无独立根 LICENSE，README 声明非商业使用；形象衍生自 crosspet |
| dsh-pet / fish-pet / DeepWhale-Desktop | DeepSeek「大肥鱼」动画素材 | 代码 MIT；动画素材禁止商用；署名 ZipZipPipe、vlln/whale-girl、PC2005-cloud、heimoshuiyu 等（详见 NOTICE） |
| Apple 系统框架与 SF Symbols | AppKit / SwiftUI / AVFoundation / Metal / SF Symbols | Apple SDK 与系统符号许可，仅在 macOS 内运行时使用，不单独分发 |
| macOS 系统字体 | 界面文字（PingFang / Hiragino 等） | Apple 系统字体，不随项目打包分发 |
| 同人声明 | Claude / GPT / Gemini / DeepSeek 等品牌拟人形象 | 非官方同人创作，与各 AI 厂商无关，品牌与商标归各自权利人 |

**使用边界（重要）：**

- ✅ 个人自用、修改、本地运行：允许
- ✅ 免费公开分享：允许，但必须保留 crosspet、aboutme-pets、dsh-pet 等署名与 CC BY-NC-SA 4.0 许可声明，且衍生图片 / 动画素材按相同许可共享
- ❌ 商业用途：禁止（包括付费产品、广告、打包售卖、商业二次分发等）
- ❌ 去除署名、冒用官方名义或使用品牌商标暗示合作：禁止

## License

- 代码：[MIT License](LICENSE)
- 第三方素材：[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)（CC BY-NC-SA 4.0 等非商业许可）
