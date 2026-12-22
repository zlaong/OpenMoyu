# 第三方素材与开源许可记录

OpenMoyu 的界面代码为本项目自研，但桌宠角色动画使用第三方社区素材，**仅限个人与非商业使用**。

## 1. aboutme-pets（角色动作素材）

- 仓库：https://github.com/hunmer/aboutme-pets
- 使用内容：`pets/claude`、`pets/gpt`、`pets/gemini` 中的待机 / 工作状态 / 点击回应 / 睡觉 / 拖拽动作精灵图，转换为透明 WebM 后打包进应用。
- 授权状态：
  - 仓库没有单独的根 `LICENSE` 文件，授权写在 README「来源与许可」中。
  - 这些角色的**基础立绘形象**来自 https://github.com/lokicorvus/crosspet ，按 **CC BY-NC-SA 4.0** 授权（署名、非商业性使用、相同方式共享）。
  - 动作素材由 aboutme-pets 作者基于上述形象生成，沿用非商业限制。
  - 仓库里的转换 / 预览工具脚本为 MIT（内置 ffmpeg 为 GPL v3，rembg 为 MIT）。

## 2. CrossPet（角色立绘来源）

- 仓库：https://github.com/lokicorvus/crosspet
- 授权：代码 MIT；角色立绘 **CC BY-NC-SA 4.0**（`characters/LICENSE.md`）。
- 我们的使用方式：使用角色立绘的动画衍生素材，以及 `characters/{claude,gpt,gemini,deepseek}/avatar.webp` 头像（放在 `assets/avatars/`，用于菜单栏面板与对话卡片头像）；公开分享这些素材时必须署名并保持相同许可。

## 3. dsh-pet / fish-pet / DeepWhale-Desktop（当前“鲸鱼娘”DeepSeek 形象）

- 上游仓库：https://github.com/PC2005-cloud/dsh-pet （角色设计署名 ZipZipPipe，角色原型 https://github.com/vlln/whale-girl）
- fish-pet 仓库：https://github.com/heimoshuiyu/fish-pet （代码 MIT；动画 / 音效素材来自 dsh-pet，**禁止商用**，公开渠道分发须署名 dsh-pet）
- 当前应用内 `assets/anims` 的 109 段透明 WebM 动画（960×540 VP9-alpha）取自 DeepWhale-Desktop 基于 dsh-pet 1280×720 绿幕母版重制的 960×540 版本（含去水印、绿幕抠像、despill 去绿边）：
  - 仓库：https://github.com/Leviathan173/DeepSeek-Balance-Whale-Widget-Anywhere
  - 目录：`desktop/public/pet/`（commit `c1e6f9406537d84dd827de4e963cbea5f9bc36f3`）
  - 许可：MIT（Copyright (c) 2026 PC2005-cloud），保留 dsh-pet、ZipZipPipe、vlln/whale-girl 署名；素材同样禁止商用。
- 动作文件名与上游中文动作名的对应关系记录在 `assets/anims/PROVENANCE.md`。旧版 fish-pet 提取的 480×270 资产已替换。

## 使用边界（重要）

- ✅ 个人自用、修改、本地运行：允许。
- ✅ 免费公开分享：允许，但必须保留 crosspet、aboutme-pets、dsh-pet 的署名与 CC BY-NC-SA 4.0 许可声明，且衍生素材按相同许可共享。
- ❌ 商业用途：禁止（包括付费产品、广告、打包售卖等）。
- 角色是 Claude / GPT / Gemini / DeepSeek 等品牌的同人拟人，品牌与商标权归各自权利人，非官方合作。

完整许可文本：
- CC BY-NC-SA 4.0：https://creativecommons.org/licenses/by-nc-sa/4.0/
- crosspet 角色许可：https://github.com/lokicorvus/crosspet/blob/main/characters/LICENSE.md
- dsh-pet 许可：https://github.com/PC2005-cloud/dsh-pet
