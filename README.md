# OpenMoyu · 你的 AI 娘桌面摸鱼伴侣

> ⚠️ **说明：本项目目前尚未开发完毕，仅用于自用娱乐，不是正式发布版本。功能、界面和接口都还可能随时调整。**

盯着终端等 AI 写代码太无聊？OpenMoyu 把你的 OpenCode 工作状态变成桌面上会随时换装的二次元 AI 娘——模型负责干活，她负责陪你摸鱼。

MacBook 上的菜单栏 + 桌面宠物应用。直接通过 tailnet 读取 Mac mini 的 OpenCode 服务，
根据活跃会话的模型与运行状态切换角色动画、头顶气泡和菜单栏图标。

## 功能

- 顶部菜单栏：单色小鱼图标 + 两字状态（干活 / 思考 / 整理 / 等你 / 完成 / 出错 / 空闲 / 离线 / 连接）
  - 干活中：身后速度线摆动；思考中：头顶问号；整理中：纸页；等你确认：感叹号闪烁；完成 / 出错：对勾 / 叉
- 桌面透明角色：可在屏幕间置顶、拖动、点击互动、双击打开 OpenCode
- 四套统一画风形象：蓝毛小女仆（DeepSeek）、花花娘（Claude）、白龙娘（GPT）、猫娘（Gemini）
- 设置窗口（菜单栏「设置…」）：
  - 形象模式：自动跟随当前活跃模型 / 固定形象
  - 宠物大小：60%–180% 实时缩放
  - 气泡透明度：30%–100% 可调（只影响气泡底色和尾巴内部，文字与描边保持清晰）
  - 查看当前活跃模型
- 多模型同时活跃：主角色跟随最近活跃模型，设置页列出同时活跃的模型；切换角色时带缩放淡出/弹入闪光动画
- 头顶像素气泡（两行左对齐）：
  - 样式：深色方框 + 米白描边 + 1px 黑色外轮廓 + 小圆角 + 右下硬阴影 + 底部尖头尾巴
  - 第一行：干活中直接显示子任务（图标 + 文字 + 数量，同类合并为 ×N，最多 3 类，超出折叠为 +N）；动作只展示分类：跑命令 / 跑代码 / 改文件 / 搜代码 / 查资料 / 开浏览器 / 读文件 / 派任务 / 用技能 / 记待办 / 外部工具；还没有子任务时显示扳手图标 +「干活中」；其他状态显示状态文字 + 状态图标
  - 第二行：会话标题（多个会话聚合为「N 个对话」）+ 本次运行时长；子代理会话归并到父对话，不单独计数
  - 等你确认优先级最高（挂起的权限或提问），直接显示等待原因（如「等你确认：改文件」「等你回答：xxx」），完成后清除；空闲、离线、连接中自动隐藏
  - 动效：子任务图标和文字从左到右逐个波浪弹跳；思考 / 等你确认图标闪烁；出错抖动；搞定啦对勾跳动并从顶部迸出彩带
  - 悬停查看各任务分类与等待详情

## 两条技术线

- **Electron 版**：`OpenMoyu.app`（Web 技术，直接播放透明 WebM）
- **Swift 原生版**：`OpenMoyu.app`（纯 AppKit/SwiftUI + AVPlayer，目标是把资源占用压到最低）

## 目录

```
main.js                  Electron 主进程（状态机、SSE、托盘、设置窗口）
preload.js               渲染进程 IPC 桥
renderer/pet.html        桌面宠物窗口
renderer/settings.html   设置窗口
swift/Sources/           Swift 原生版源码（Models / PetController / PetWindow / SettingsView / MenuBarIcon / main）
assets/trayTemplate*.png 菜单栏图标
assets/anims/            fish-pet 提取的 DeepSeek 动画（约 27MB，不进 git）
assets/skins/            aboutme-pets 转换的 Claude/GPT/Gemini 动画（约 23MB，不进 git）
assets/swift/            Swift 版用的 HEVC 透明 .mov 动画 + skins.json（约 124MB，不进 git）
tools/extract-fish-assets.py   从 fish-pet 提取动画素材
tools/build-aboutme-skins.py   下载 aboutme-pets 角色动作并转透明 WebM
tools/build-swift-assets.py    把 WebM 转成 HEVC 透明 .mov，并生成 Swift 清单
tools/package-mac.sh           打包 Electron 版 OpenMoyu.app
tools/package-swift.sh         编译 Swift 版 OpenMoyu.app（默认 universal：arm64 + x86_64）
THIRD_PARTY_NOTICES.md   第三方素材署名与许可
```

## 开发 / 打包

```bash
npm install                 # 安装 Electron（MacBook x64）
npm run build:assets        # 生成 assets/skins（需要 ffmpeg + Pillow）
python3 tools/extract-fish-assets.py <fish-pet 的 gui-experimental.cjs 路径> assets/anims
npm start
npm run package:mac         # 产出 dist/OpenMoyu.app

# Swift 原生版（在 Mac mini 上编译 universal：Apple Silicon + Intel）
python3 tools/build-swift-assets.py   # 生成 assets/swift（HEVC 透明 mov + skins.json）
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

默认使用**本地 OpenCode 服务**：程序会自动读取 `~/.local/state/opencode/service.json`
里的实际地址和密码，不需要手动配置。

需要连接远程/自定义服务时，在「设置… → OpenCode 服务」里选择「自定义 / 远程服务」，
填写服务地址（`http://IP:端口`）和密码（对应 OpenCode 的 `OPENCODE_SERVER_PASSWORD`），
可以点「测试连接」先验证。旧版配置文件没有 `connectionMode` 时，会把原来填过的远程地址
自动保留为自定义模式。

## 配置

`~/Library/Application Support/OpenMoyu/config.json`：

```json
{
  "connectionMode": "local",
  "opencodeUrl": "",
  "opencodePassword": "",
  "tokenHubUrl": "",
  "skinMode": "auto",
  "skinId": "deepseek",
  "scale": 1,
  "petVisible": true,
  "alwaysOnTop": true,
  "pos": null
}
```

- `connectionMode`：`local`（自动检测本地服务）或 `custom`（使用下面的 `opencodeUrl` / `opencodePassword`）
- `tokenHubUrl`：可选的 Token Hub 看板链接，填写后菜单栏会出现「打开 Token Hub 看板」

首次启动会自动从旧目录 `OpenCodePet/config.json` 迁移配置（如果新目录还没有配置）。

## 素材许可

角色动画来自 aboutme-pets / crosspet（CC BY-NC-SA 4.0）与 fish-pet / dsh-pet，
**仅限个人与非商业使用**，公开分享须保留署名并采用相同许可。详见 `THIRD_PARTY_NOTICES.md`。
