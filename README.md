# GTA6Subs · iOS 副屏字幕

把 iPhone 或 iPad 摆在电视旁边，游戏里的电台、路人闲聊、警用无线电会实时变成中英双语字幕。

**离线运行**：不联网、不上传音频，识别全在设备上完成。

> 基于 [lgu7/gta6subs-ios](https://github.com/lgu7/gta6subs-ios) 二次开发，识别引擎与字幕数据来自
> [cuicui-V5/gtavi-radio-zh-android](https://github.com/cuicui-V5/gtavi-radio-zh-android) 与
> [liusihang/Veyra-LocalizationPlus](https://github.com/liusihang/Veyra-LocalizationPlus)。
> 遵循上游 **AGPL-3.0** 许可。

---

## 界面

| 横屏 | 竖屏 |
|:---:|:---:|
| ![横屏](docs/screenshots/main-landscape.jpg) | ![竖屏](docs/screenshots/main-portrait.jpg) |

> 行首的 `NPC CHAT · 无人应答` 是话题标签；`上次会话` 是冷启动时恢复的历史记录。

点历史里的任意一条，就是这段对话的全貌——高亮的那句是你当时听到的：

| 一段 4 句的闲聊 | 另一段 · 无人应答 |
|:---:|:---:|
| ![完整对话 1](docs/screenshots/conversation-1.jpg) | ![完整对话 2](docs/screenshots/conversation-2.jpg) |

## 它能做什么

### 一台不用管的副屏

放上架子、接上电源，它自己开始工作。字幕从上方滚入，屏幕上只有内容——顶栏和状态栏在四秒后自动隐去，碰一下才回来。

### 没听清的那句话，可以回头找

底部常驻一条历史带，记着刚才说过的每一句。点开任意一条，就能看到**这段对话的完整内容**：从头到尾，包括你刚才没注意到的前后文。

> 游戏里那些只有一句的台词，往往藏着世界观。完整对话让你不必再为了听全一段话而站原地不动。

### 不玩游戏的时候，也能听这个世界

打开「演示模式」，它会从字幕库里随机取出一段真实对话，按原本的节奏放给你看——警用调度、路人争吵、深夜电台、歌词。

当成一个关于罪恶城的电台来听也行。

### 同一段路上，两拨人在聊不同的事

街上经常几个人同时开口。字幕不只是把话打出来，还会标出**这句话属于哪段对话**：

```
NPC CHAT · 人群闲聊
我也不知道，感觉自己非去不可，不然她会说我嫉妒她。

NPC CHAT · 旅馆恶语
你个贱逼，给我闭嘴。
```

两段对话交替出现时，靠这个小标签就能分清哪句接哪句，不会读串。

> 话题来自资源包里的 `conversations.bin`（118 个话题 / 35,485 个片段），**89% 的 NPC 台词有归属**。剩下的没有记录，就不显示标签。

### 一眼分清是谁在说话

| 来源 | 颜色 |
|---|---|
| 警用无线电 | 红蓝交替，像真的警灯 |
| 路人对话 | 薄荷绿 |
| 电台节目 | 粉 |
| 电台音乐 | 紫 |

警频的竖条、历史里的标签、底部分隔线**三处同频闪烁**，不用读字就知道有警情。

### 字号、背景、灵敏度都随你

- **字号**：当前一句、历史几句分开调
- **背景**：纯黑（OLED 最省电）/ 暗灰 / 渐变
- **灵敏度**：五档预设，从「极限+」到「极省电」，还有增益和静音阈值两个滑杆

### 更新字幕数据，不用重装

App 只有 3 MB，字幕库单独放在 `Documents/Packs/`。上游更新了内容，换掉那个文件夹就行，App 不用动。

---

## 安装

### 1. 装 App

下载 Release 里的 `GTA6Subs-unsigned.ipa`，用 TrollStore 或自己的证书签名安装。

### 2. 放字幕库

App 首次启动后会创建 `Documents/Packs/`。把下面两个压缩包解压进去：

| 文件 | 大小 | 下载 |
|---|---:|---|
| `base_packs.zip` | 148 MB | [cuicui-V5 · packs-v1.0.0](https://github.com/cuicui-V5/gtavi-radio-zh-android/releases/tag/packs-v1.0.0) |
| `police_pack.zip` | 2.01 GB | 同上 |

放好后应该是这样：

```
Documents/Packs/
├── radio/     fp_index.bin + subtitles.sqlite + manifest.json
├── music/
├── npc/
└── police/
```

> 手机上直接用「文件」App 拖进去即可；也可以从旧版完整 IPA 里把 `packs/` 整个拷出来复用。

### 3. 允许麦克风

第一次开始识别时点允许。

### 用 LiveContainer 安装

也可以在 **LiveContainer** 里运行，但必须先关掉 LC 的**多任务模式**——开着的话麦克风拿不到音频，表现为「没有声音、识别不出来」。

> LC 内的数据在覆盖安装同一 bundle id 时会保留，`Documents/Packs/` 不用重放。

---

## 怎么用

| 想做什么 | 操作 |
|---|---|
| 看说过的全部内容 | 点右上角 `☰` |
| 展开 / 收起底部历史 | 点右上角 `▣` |
| 改设置 | 点右上角 `⚙` |
| 看某一句的完整对话 | 点历史里的那一条 |
| 回看刚才的字幕 | 在字幕区上滑，停手自动回底 |
| 唤出顶栏和状态栏 | 轻点或滑动屏幕 |
| 不玩游戏时试用 | 设置 → 演示模式 |

---

## 常见问题

**为什么 App 只有 3 MB？**
字幕库 2 GB 单独存放，不打进安装包。好处是更新 App 不用重下 2 GB，更新数据也不用重装 App。

**没有声音/没有字幕？**
先确认 `Documents/Packs/` 里四个库都在；再检查设置里的「灵敏度」是不是被调到了极省电档。

**可以同时用麦克风和 PS5 串流吗？**
可以，两种音源都能识别。串流模式取的是游戏内部音频，准确率更高，但需要在设置里填 PS5 的 IP 和 PSN ID。

**为什么有些 NPC 台词没有话题标签？**
资源包里只有 89% 的片段标注了话题归属，剩下的没有记录。没标签不代表识别失败。

**换设备要重新下载吗？**
`Documents/Packs/` 整个拷过去就行。

---

## 给开发者

```bash
# GitHub Actions：推 main 自动构建
# 本地 / WSL（无需 Mac）：需要 Swift 6.4+、xcodegen、xtool 2.0 beta
export PATH=/opt/swift/usr/bin:$PATH
bash scripts/build-wsl.sh
```

`project-linux.yml` 去掉了 `Assets.xcassets`（Linux 无 `actool`），图标由 `scripts/inject-assets.py` 以散装 PNG 注入。其他实现细节见源码。

---

## 许可

- **代码**：AGPL-3.0，与上游一致
- **字幕与指纹库**：源自游戏音频，**不随本项目分发**，请自行从上游获取
- **商标**：本项目与 Rockstar Games 无关

## 致谢

- [lgu7/gta6subs-ios](https://github.com/lgu7/gta6subs-ios) —— iOS 壳层与串流
- [cuicui-V5/gtavi-radio-zh-android](https://github.com/cuicui-V5/gtavi-radio-zh-android) —— 识别引擎与打包工具
- [liusihang/Veyra-LocalizationPlus](https://github.com/liusihang/Veyra-LocalizationPlus) —— 指纹库
- [liusihang/GTAVI-LocalizationPlus-Translations](https://github.com/liusihang/GTAVI-LocalizationPlus-Translations) —— 字幕翻译
