# KLO 重制方案：素材型 Flash 遗产游戏的 Godot 4 复活路线

> 面向《The King's League: Odyssey》（Kurechii, 2013, Kongregate）· 基于资源提取 + 数据驱动重写 · 产出可加 DLC 的干净移植

## 0. 一句话结论

**能做，而且比预想容易，且素材质量被 APK 抬了一档。** SWF 资源占 94.4%、逻辑只占 2.5%，存档本地无后端；而新拿到的 APK 是**同一游戏的 Unity 2017.4.29f1 高清重制版**——64 张 2048 级兵种图集切出 **7376 个现成动画帧**、725 张力图、21 个 WAV，且 IL2CPP metadata 可 dump 出 C# 类名/方法。美术源不再是"100×100 小图"，逻辑规格书也从"混淆 AS3"变成"AS3 + IL2CPP 双源"。推荐路线 **D：资源提取 + Godot 4 玩法重做（2–4 人月）**；Ruffle 0.8.0 实测可完整运行，作"活原版"逐场景对照。

## 1. 资产与工具现状（均实测，非估算）

### 1.1 游戏本体
- 开发商 Kurechii（马来西亚），2013-04-10 Kongregate 首发，800 万–1000 万玩家；移动版 2013-11（Gamenauts 发行，`com.gamenauts.klo`）；续作《King's League II》2019 用 Unity 上 Steam。无官方 HTML5 版。
- 玩法：120 天倒计时赛季 · 5 大系 40+ 职业（T1→T2/T3 分支）· 自动结算战斗 · 金币升设施 / 钻石升士兵与技能 · 解放村庄城市 · 联赛晋级（Village→King's League）· 任务/地牢/黑市/Battlethon · 60+ 成就。
- 存档：SWF 用本地 SharedObject（`.sol`），APK 用 `PlayerPrefs.txt`（已解码），**都无服务端**——复活不需要后端。

### 1.2 SWF 结构（独立解析 + FFDec 双向验证，全部吻合）
| 项 | 值 |
|---|---|
| 签名/版本 | FWS 未压缩 / SWF v12（AS3/AVM2） |
| 文件 | 27,497,670 B，舞台 700×480 @ 60fps，主时间轴 4 帧 |
| 资源 / 逻辑 | **94.36% / 2.52%**（DoABC 692,667 B / 2 块） |
| 位图 | DefineBitsJPEG3 ×4490（14.4MB）+ JPEG2 ×69 + Lossless2 ×251 |
| 矢量 | DefineShape(+2/3/4) ×54,884（4.6MB） |
| 动画 | DefineSprite ×2248；嵌套可播帧 15,620 |
| 音频/字体 | DefineSound ×22（2.4MB）/ DefineFont3 ×5（Pluto 系列） |
| 脚本 | DoABC ×2 → 537 个 .as 文件 / 约 519–538 类 / 3,321 方法 |
| 混淆 | SecureSWF 风格：包名混淆 + 174 类控制流平坦化；字符串 100% 合法 UTF-8、字段名/`[Embed]` 可读 |

### 1.3 素材双源（`raw/swf/` + `raw/apk/`）
| 来源 | 内容 | 用途 |
|---|---|---|
| `raw/swf/`（FFDec 26.6） | 4,844 图（多 100×100）、22 音频、5 TTF、537 脚本、386 文本 | **AS 规格书**；可训 LoRA 的高清去重图约 173 张 |
| `raw/apk/`（Unity 解包） | **64 兵种图集 → 7376 帧已切好**（`frames/`，92.8MB；Archer 116 / Kni 121 / Bishop 126 / King 94 / Phantom 107 / UHero 93，全部朝右）；**725 张力图**（含 22 张 2048² 场景图 capital/city/village/king_chamber/MapAtlas、36 UI Atlas）；34 Sprite；**21 WAV**；5 TextAsset | **主美术源**（高清、帧序列直接可用） |
| `raw/apk/unpacked/PlayerPrefs.decoded.txt` | 964 个键值（Gold0/1、TempGold、PlayerNameSaveGameSlot、QuestStoryPkid、QuestReputation、AchManagerSave 含成就全文、TutorialShownLevelUp…） | **存档设计模板** |

> APK 身份：Kurechii 开发 / Gamenauts 发行，`com.gamenauts.klo.gtx` v1.1.2(code 26)，Unity 2017.4.29f1 + IL2CPP，**360 加固**（StubApp + libjiagu，只护 Java 层，不碰 Unity 资源）；证书为重签假主体（渠道包）。**bin/Data 是标准 Unity 2017.4 SerializedFile**（off0=metadata_size、off4=file_size、off8=version 17、off20="2017.4.29f1"）；`sharedassets0/4` 被切成 1MB 分片，已按序拼接。

### 1.4 工具链（共享，不复制）
- Godot **4.7.2 stable**：`F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64.exe`
- FFDec **26.6.0**：`F:\sgfd8314\godot_game\tools\ffdec\`（JDK 21 下正常；11.3.0 在 JDK 21 崩，已弃用）
- Ruffle **0.8.0**：`F:\sgfd8314\godot_game\tools\ruffle\`（实测可进游戏）
- 美术：`/h/sdcpp`（cli2.exe, CUDA0 8GB）、`/h/LoRAlab`（Python 3.12 + torch 2.13+cu126）、`/h/qlh_models/qwen-image-2.1`（**非商用许可**，见 §6）

### 1.5 逻辑规格双源
- **SWF AS3**：类结构/字段名/字符串 + 数据表类（`§_-RR§` 包：世界地图/领地/围城，含常量数组）
- **APK IL2CPP**：`bin/Data/Managed/Metadata/global-metadata.dat`（5.6MB，metadata v24，string 池 568KB / 35,899 条，methods 1.83MB）→ Il2CppDumper（`--metadata-version 24`）可出 `dump.cs`；已命中 `BattleManager` / `ClassDatabaseManager` / `PlayerPrefsX` / `SaveGameCollector` 等类名

## 2. 路线判定

| 路线 | 工程量 | 保真度 | 风险 | 结论 |
|---|---|---|---|---|
| A. FFDec→GDScript 逐行重写 | 6–10 人月 | 高 | 平坦化 goto 汤 + 2248 sprite 时间轴 | 仅当规格书，不采用 |
| B. OpenFL/Haxe 重编译 | — | — | `§§goto` 非合法 AS3 源码，编不过 | **不可行** |
| C. Ruffle + Godot 外壳 | 1–2 周 | 100% | 违背"不用模拟器"；gdCEF/Aether 可嵌 | 不采用（留作参考） |
| **D. 资源提取 + Godot 玩法重做** | **2–4 人月** | **90%+** | 逻辑逆向 + UI 还原 | **推荐（规格书双源：AS3 + IL2CPP）** |
| E. 纯 Godot 新美术重制 | 3–6 人月 | 精神续作 | 美术产能 | 备选 |

## 3. 干净移植架构

### 3.1 目录结构
```
res://
├── scenes/
│   ├── boot.tscn                # 启动/资源加载
│   ├── main_menu.tscn           # 主菜单
│   ├── world_map.tscn           # 世界地图（村庄/城镇/城市/首都/围城节点）
│   ├── battle.tscn              # 自动战斗结算
│   └── ui/                      # HUD、弹窗、对话框、九宫格
├── scripts/
│   ├── autoload/                # 全局单例
│   │   ├── game_state.gd        # 状态机：MENU / MAP / BATTLE / RESULT
│   │   ├── save_system.gd       # JSON 存档 + 版本迁移（对齐 PlayerPrefs/.sol 结构）
│   │   ├── audio_bus.gd         # BGM/SFX（复用原素材）
│   │   └── content_db.gd        # 内容数据库（加载 data/*.json）
│   ├── data/                    # 数据定义（Resource 或纯字典）
│   │   ├── unit_def.gd          # 兵种：职业/阶位/数值/技能/动画前缀
│   │   ├── tier_def.gd          # T1→T2/T3 进阶树
│   │   ├── location_def.gd      # 领地类型/产出/围城
│   │   ├── event_def.gd         # 联赛/Battlethon/任务/黑市/成就
│   │   └── text_def.gd          # 文本表（含中文）
│   └── systems/
│       ├── economy_system.gd    # 金币/钻石/资源
│       ├── training_system.gd   # 招募/训练/进阶
│       ├── battle_system.gd     # 自动结算
│       ├── map_system.gd        # 地图推进/解放/围城
│       ├── league_system.gd     # 联赛晋级
│       └── achievement_system.gd
├── data/                        # 数据文件（DLC 扩展点）
│   ├── units.json / tiers.json / locations.json
│   ├── events.json / achievements.json / text_zh.json / balance.json
├── assets/                      # 素材（原素材 + 生成素材）
│   ├── images/  audio/  fonts/  ui/  sprites/（APK 帧 → SpriteFrames）
└── docs/
```

### 3.2 DLC 扩展点（零代码加内容）
- **新兵种**：`units.json` 加条目（职业/阶位/数值/技能/动画前缀）+ `assets/sprites` 加帧 + `text_zh.json` 加名称 → 训练/战斗/图鉴自动出现
- **新领地**：`locations.json` + 地图坐标 + 产出权重
- **新事件**：`events.json`（触发条件/奖励/文本/演出 id）
- **新成就/联赛**：`achievements.json` / `league_system` 配置

### 3.3 关键设计约定
- **数据与逻辑分离**：所有数值/名称/条件进 JSON，代码只读数据——"干净"与"DLC 可扩展"的根基
- **状态机**：对齐原版 `主菜单 → inGameState → 结算`（主类字段：`ui_mainMenu / inGameState / saveGameSys / soundSystem / ui_transition`）
- **存档**：以 `PlayerPrefs.decoded.txt`（964 键）为字段模板，设计 JSON 映射 + 版本迁移；`Gold0/1`、`QuestStoryPkid*`、`AchManagerSave*` 直接对应系统
- **动画**：**APK 已把 7376 帧切好**——按「兵种目录 + 帧序」生成 `SpriteFrames.tres`，AnimatedSprite2D 直接用；不再需要从 Flash 时间轴还原兵种动画（UI 动画仍需逐个还原）
- **文本**：文字永不交给生图，文本走 JSON/字体渲染

## 4. 分阶段计划（6–10 周）

| 阶段 | 内容 | 产出 | 状态 |
|---|---|---|---|
| 0 规格 | Ruffle 录屏 + `.sol`/PlayerPrefs 结构 + **Il2CppDumper 出 dump.cs** + AS3 常量提取 | 数据表 JSON 初稿 + 玩法规格书 | ✅ 已完成（il2cpp-spec / data-extract / stat-formula / unit-generation） |
| 1 资产化 | APK 7376 帧 → SpriteFrames；场景图/UI Atlas 整理；九宫格；Godot 导入 | Godot 可用素材库 | ✅ 已完成（64 兵种 7376 帧 + 场景/UI 裁切 + 九宫格） |
| 2 核心系统 | 天数/经济/招募/进阶/训练/自动战斗/攻城/联赛/存档 | 可跑完整一局（无美术） | ✅ 已完成（训练/战斗/存档/世界地图/联赛/围城/任务/成就 + 真实数值） |
| 3 UI 与演出 | 主菜单/地图/战斗 UI 还原、动画、音效、特效 | 视觉完整版 | 🔄 主要完成（4 场景素材重做 + BGM/音效；战斗演出细化待续） |
| 4 验收 | 与 Ruffle 录像逐场景对比、数值校验、成就/存档测试 | 可发布重制版 | ⏳ |

**建议先做**：阶段 0 + 阶段 1 的「Archer T1→T2A/T2B 一条职业线 + 1 个领地 + 自动战斗」垂直切片，2 周内验证「数据驱动 + APK 帧还原」成立，再全力铺开。

## 5. DLC 美术管线（原素材 → LoRA → 生成）

详见 [artgen-workflow.md](artgen-workflow.md)，要点：
1. **筛图**：SWF 里取内容长边 ≥128px 的 236 张，dHash 去重 → **~173 张**训练集；先 `alpha_composite` 到纯色底（FFDec 导出透明区 RGB 是垃圾色）。**APK 高清帧可作为补充/精修素材**（风格同源）
2. **训练**：一个风格 LoRA（触发词如 `kloflat`），rank16 / alpha16 / lr3e-4 / cosine warmup100 / 900 步 / 512² 面积桶，4060 约 **55–65 分钟**，产物约 84MB
3. **生成**：sd.cpp CLI 必须 prompt 内嵌 `<lora:名:权重>`（不加 tag 等于没加载，已实测）；服务端只认结构化 `lora[]`；1024² 26 步约 2 分钟
4. **验收**：KLO 色板（`#291E3B` 深紫 / `#694693` 紫 / `#E1A557` 金 / `#D5531C` 橙 / `#F5F3F5` 米白）做 ΔE 中位 ≤12、色相直方图余弦 ≥0.75、每类 20 张盲评 ≥70%
5. **DLC 场景**：新兵种立绘/新领地背景/新 UI 边框，各出提示词模板与正负词

## 6. 风险清单

1. **SecureSWF 平坦化**：174/537 类为 goto 汤 → 数值/规则不靠读代码，靠 Ruffle 录屏 + 字段/字符串/常量池 + PlayerPrefs 结构 + **IL2CPP dump.cs** 反推
2. **时间轴动画量大**：SWF 侧 2248 sprite / 15,620 帧；但 **APK 已切好 7376 帧**，兵种动画直接可用，UI 动画仍需逐个还原
3. **字体**：SWF 的 TTF 是子集、APK 的 Unity Font 无矢量轮廓 → 用系统/开源字体（如 Noto Sans SC）补中文
4. **Kongregate 残留**：API/广告/LocalConnection 数据迁移全部剥离，本地版直接读 JSON 存档
5. **许可**：Qwen-Image 2.1 为 **Qwen Research License（非商用）**；原游戏 IP 仅个人使用——两者都限制商用
6. **透明区垃圾色**：素材筛图、LoRA 训练、Godot 导入前必须先合成底色
7. **APK 是渠道加固包**：证书重签（CN=asda）、`build-data.properties` 是 Google Play Services 的——不影响素材，但不要用它的签名做任何发布
8. **Unity 反编译只到 `dump.cs` 级**：无 C# 源码，逻辑要读 IL 语义重写；好在类名/字段/方法签名齐全

## 7. 立即下一步

1. **63 兵种 SpriteFrames**：`tmp/gen_spriteframes.py --all`，抽查 Hunter/RoyalKnight/BanditMage 的启发式判定
2. **classStatBonuses 数值**（P0）：Ghidra 载入 `il2cpp.h`+`script.json` 反汇编 `ClassAdvHelper`/`UnitGenerator` 常量池，或 Frida 运行时 dump
3. **UI 还原**：主菜单/地图/战斗按原版布局重排（素材已就位）
4. **系统铺开**：世界地图 → 联赛/围城/任务/成就（数据骨架在 data/）
5. 存档原子写、音频接入（AudioBus 已就绪）

## 8. 参考文档索引

| 文档 | 内容 |
|---|---|
| [slice-status.md](slice-status.md) | 垂直切片当前状态、运行方式、缺口清单、默认裁决、审计记录 |
| [porting-routes.md](porting-routes.md) | 游戏本体 + 路线 A–E 对比 + 推荐计划 |
| [artgen-workflow.md](artgen-workflow.md) | LoRA 训练配方 + sd.cpp 命令 + 验收指标 |
| [apk-analysis.md](apk-analysis.md) | APK 深度分析（身份/加固/图集切帧/解包/PlayerPrefs/IL2CPP） |
| [il2cpp-spec.md](il2cpp-spec.md) | IL2CPP dump 结果与玩法字段规格 |
| [data-extract.md](data-extract.md) | 数据提取方法与置信度 |
| [asset-pipeline.md](asset-pipeline.md) | 帧序验证、SpriteFrames 生成、批量脚本 |
| [../../godot_game/Godot4技术评估.md](../../godot_game/Godot4技术评估.md) | Godot 4 能力边界（2D 光照/像素/性能） |
| [../raw/swf/](../raw/swf/) | SWF 导出素材（图/音/字/脚本/文本） |
| [../raw/apk/frames/](../raw/apk/frames/) | APK 切好的 7376 帧（按兵种） |
| [../tmp/klo_analysis/](../tmp/klo_analysis/) | 独立 SWF/ABC 解析脚本（可复核） |
