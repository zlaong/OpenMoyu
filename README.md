# OpenCodePet（OpenCode 桌宠）

MacBook 上的菜单栏 + 桌面宠物应用。直接通过 tailnet 读取 Mac mini 的 OpenCode 服务，
根据活跃会话的模型与运行状态切换角色动画和中文气泡。

## 功能

- 顶部菜单栏：状态文字（思考中 / 干活中 / 整理中 / 等你 / 完成 / 出错 / 空闲 / 离线）+ 图标
- 桌面透明角色：可在屏幕间置顶、拖动、点击互动、双击打开 OpenCode
- 四套统一画风形象：蓝毛小女仆（DeepSeek）、花花娘（Claude）、白龙娘（GPT）、猫娘（Gemini）
- 设置窗口（菜单栏「设置…」）：
  - 形象模式：自动跟随当前活跃模型 / 固定形象
  - 宠物大小：60%–180% 实时缩放
  - 查看当前活跃模型
- 多模型同时活跃：主角色跟随最近活跃模型，气泡和设置页列出同时活跃的模型；切换角色时带缩放淡出/弹入闪光动画
- 气泡只在活跃状态显示，空闲自动收起

## 两条技术线

- **Electron 版**：`OpenCodePet.app`（Web 技术，直接播放透明 WebM）
- **Swift 原生版**：`OpenCodePetSwift.app`（纯 AppKit/SwiftUI + AVPlayer，目标是把资源占用压到最低）

## 目录

```
main.js                  Electron 主进程（状态机、SSE、托盘、设置窗口）
preload.js               渲染进程 IPC 桥
renderer/pet.html        桌面宠物窗口
renderer/settings.html   设置窗口
swift/Sources/           Swift 原生版源码（Models / PetController / PetWindow / SettingsView / main）
assets/trayTemplate*.png 菜单栏图标
assets/anims/            fish-pet 提取的 DeepSeek 动画（约 27MB，不进 git）
assets/skins/            aboutme-pets 转换的 Claude/GPT/Gemini 动画（约 23MB，不进 git）
assets/swift/            Swift 版用的 HEVC 透明 .mov 动画 + skins.json（约 124MB，不进 git）
tools/extract-fish-assets.py   从 fish-pet 提取动画素材
tools/build-aboutme-skins.py   下载 aboutme-pets 角色动作并转透明 WebM
tools/build-swift-assets.py    把 WebM 转成 HEVC 透明 .mov，并生成 Swift 清单
tools/package-mac.sh           打包 Electron 版 OpenCodePet.app
tools/package-swift.sh         编译 Swift 版 OpenCodePetSwift.app（默认交叉编译 x86_64）
THIRD_PARTY_NOTICES.md   第三方素材署名与许可
```

## 开发 / 打包

```bash
npm install                 # 安装 Electron（MacBook x64）
npm run build:assets        # 生成 assets/skins（需要 ffmpeg + Pillow）
python3 tools/extract-fish-assets.py <fish-pet 的 gui-experimental.cjs 路径> assets/anims
npm start
npm run package:mac         # 产出 dist/OpenCodePet.app

# Swift 原生版（在 Mac mini 上交叉编译 x86_64）
python3 tools/build-swift-assets.py   # 生成 assets/swift（HEVC 透明 mov + skins.json）
bash tools/package-swift.sh           # 产出 dist/OpenCodePetSwift.app
```

打包产物信息：

| 项目 | Electron 版 | Swift 版 |
|---|---|---|
| App 文件名 | `OpenCodePet.app` | `OpenCodePetSwift.app` |
| 显示名称 | `OpenCode 桌宠` | `OpenCode 桌宠 Swift` |
| 进程 / 可执行文件 | `OpenCodePet` | `OpenCodePetSwift` |
| Bundle ID | `com.zlaong.opencodepet` | `com.zlaong.opencodepet.swift` |
| 安装位置（MacBook） | `~/Applications/OpenCodePet.app` | `~/Applications/OpenCodePetSwift.app` |

本机自用不需要付费开发者账号；只有对外分发才需要公证。

## 配置

`~/Library/Application Support/OpenCodePet/config.json`：

```json
{
  "opencodeUrl": "http://100.97.195.80:4096",
  "opencodePassword": "……",
  "skinMode": "auto",
  "skinId": "deepseek",
  "scale": 1,
  "petVisible": true,
  "alwaysOnTop": true,
  "pos": null
}
```

## 素材许可

角色动画来自 aboutme-pets / crosspet（CC BY-NC-SA 4.0）与 fish-pet / dsh-pet，
**仅限个人与非商业使用**，公开分享须保留署名并采用相同许可。详见 `THIRD_PARTY_NOTICES.md`。
