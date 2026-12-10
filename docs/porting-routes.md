# 《The King's League: Odyssey》复活/移植到 Godot 4 的路线调研

对象：`F:\sgfd8314\The-King's-League-Odyssey.CN.SWF.U77\The-King's-League-Odyssey-cn.swf`（27,497,670 B，FWS 未压缩，SWF v12 = AVM2/AS3，2013-12-17 的 u77 汉化版）。
约束：个人使用；**不用 Flash Player、不接受模拟器**；Windows 本机（JDK 21）；Godot 4。

> 本报告中的"本机实测"数据均由本次调研实际执行得到（脚本在 `docs/klo_analysis/`，导出物在 `klo_extract/`）。

---

## 1. 结论先行

1. **这个 SWF 是完整可解析的 AS3 工程，但被 SecureSWF 处理过**：包名混淆（`§_-5z§`）、`§` 标识符、**控制流平坦化**（174/537 个类文件的方法体被改写成 `while(true)` + `_loc1_/_loc2_` 死分支 + `§§goto(addr)` 的伪代码）。字段名却大量保留语义（`saveGameSys`、`ui_mainMenu`、`btn_OK`、`inGameState`、`LAYER1/2`）。
2. **Ruffle 能跑**（第三方站点已用它上线本作），但它是模拟器 → 只能作"对照原版"，不进交付物。
3. 因平坦化，**A（逐行反编译重写）与 B（OpenFL 重编译）都不可靠**：前者要人工还原 goto 汤，后者需要"合法 AS3"才能编译，而 FFDec 输出含 `§§goto` 非合法语法。
4. 推荐 **D 路线：FFDec 全量资产化 + Godot 4 原生重做玩法**，用 Ruffle 录屏 + 反编译产物做规格与验收。预计 6–10 周（个人节奏）。

---

## 2. 游戏本体

| 项 | 结论 |
|---|---|
| 中文名 / 原名 | 国王联盟：奥德赛 / The King's League: Odyssey |
| 开发 | **Kurechii**（马来西亚独立工作室） |
| 首发 | 2013-04-10，**Kongregate**（同期 Armor Games / Newgrounds） |
| 荣誉 | Kongregate 2013 年 4 月 Game of the Month；Armor Games 2013 Best Action Game；800 万–1000 万玩家 |
| 移动版 | 2013-11 iOS/Android（`com.gamenauts.klo`，付费无 IAP，含 HD 素材与独占角色） |
| 续作 | **King's League II**，2019-11-07 Steam，**Unity** 引擎 |
| 官方 HTML5 版 | **没有**。网页版只以 SWF 形式存在于 Kongregate / Armor Games / u77 等站点 |

**玩法循环**：策略养成 + 自动战斗的"赛季经营"。120 天倒计时推进；招募 5 大系（骑士/战士/盗贼/法师/射手）40+ 职业（T1→T2/T3 双分支进阶）；金币升训练设施（提高属性成长）、钻石升士兵与解锁技能（每槽二选一）；出征解放被黑暗骑士占领的村庄/城市，城市定期产资源；联盟联赛按战力晋级（Village League → King's League），赛季末排名；穿插任务、地牢 Boss、黑市、Battlethon 事件与 60+ 成就。**战斗自动结算**，非实时操作——对重写极有利。

**UI 结构**：纯 `flash.display` 显示列表（176 个 MovieClip 子类、2,248 个 `DefineSprite`），单舞台 + `LAYER1/LAYER2` 分层 + 大量模态弹窗（招募/训练/升级/图鉴/任务/成就/排行榜），位图九宫格 + 时间轴补间。无 Starling/away3d。

**存档**：`SharedObject` 本地 `.sol`，代码中有 `saveGameSys`、`SaveGameData`、`NewMonthSaveGame`、`v130 saved data loaded` 痕迹（按月/版本号序列化的对象）；另有 `LocalConnection` 与 Kongregate 成就上报。**无服务端存档**，复活不需后端。

**其它技术线索**：TweenMax/TweenLite（Greensock，已被一并混淆）、`lvlboost` 第三方分析 SDK（联网上报，移植可删）、u77 汉化版植入的引流链接。原工程是"主 SWF + 资源 SWF"结构（类上有 `[Embed(source="/_assets/assets.swf", symbol="symbol56657")]`），现已合并进本文件。

---

## 3. 本机实测事实

### 3.1 SWF 结构（tag 级）

| 资源 | 数量 | 体积 |
|---|---|---|
| `DefineShape*`（矢量图形） | 54,884 | 4.6 MB |
| `DefineBitsJPEG3`（带 alpha 位图） | 4,490 | **14.4 MB** |
| `DefineBitsJPEG2` / `Lossless2` | 69 / 251 | 2.4 / 0.9 MB |
| `DefineSprite`（时间轴动画） | 2,248 | 0.59 MB |
| `DefineSound` | 22 | 2.4 MB |
| `DefineFont3`（内嵌字体） | 5 | 28 KB |
| `DefineEditText` / `DefineButton2` | 298 / 30 | — |
| `DoABC`（AS3 字节码） | 2 块 | 692 KB |

ABC 解析：**519 个类**、3,321 个方法定义（实例级 1,654 个）、3,367 个成员槽、176 个 MovieClip 子类。符号类命名规整：`TrainingAvatar_Archer_T1`、`ArcherT2A_ATTACK/IDLE/DIE`、`BGM_Battle`、`SFX_Clash1`、`ui_league`——对"取素材重做"是巨大利好。主类 `com.§_-BY§` 字段直接暴露架构：`soundSystem`、`saveGameSys`、`ui_mainMenu`、`inGameState`、`ui_transition`、`LAYER1/LAYER2`、`kongregate`。

### 3.2 FFDec 实测（26.6.0 + JDK 21）

已在本机跑通（工具解压在 `tools/ffdec/`，导出物在 `klo_extract/`）：

```bat
java -Xmx4g -jar ffdec.jar -cli -export script out\script game.swf   :: 25 秒
java -Xmx4g -jar ffdec.jar -cli -export image  out\image  game.swf   :: 14 秒
java -Xmx4g -jar ffdec.jar -cli -export sound,font out\media game.swf
```

| 产物 | 实测 |
|---|---|
| `script/` | **537 个 .as，16.9 万行，8.2 MB**（单文件最大 10,973 行） |
| `image/` | **4,844 张（4,756 PNG + 88 JPG），44.3 MB** |
| `media/` | 22 MP3 + 1 WAV + 5 TTF，2.3 MB |

itemtype 全表（`-help -all` 实测）：`script, image, shape, morphshape, movie, font, font4, frame, sprite, button, sound, binaryData, symbolClass, text, all, fla, xfl, mxml, flashdevelop, intellij, vscode`。

**反编译可读性（关键）**：`§§goto` 出现在 **174/537** 个文件中。结构层可读——类声明、import、字段名、`[Embed]` 注解、构造器里的 `this.§_-KK§(this.btn_OK)` 都能读懂意图；但大型逻辑类被平坦化成 `while(true){ if(!_loc2_){ §§push(..); §§goto(addr028d); } }`，**人工还原成本极高**。FFDec GUI 的 dead-code 移除/去混淆可改善，但 CLI 无此能力，社区也无成熟的 SecureSWF 自动去平坦化工具。

---

## 4. Ruffle 兼容性（只作参考）

- 官方兼容页：AVM2（AS3）**语言 90% / API 82%**；口径是"多数 AS3 游戏够玩，但远未完成"。
- 本作实证：pexy.io、SilverGames 等站点已用 Ruffle 在线提供本作 → **能加载、能进游戏**。但 4,844 张图 + 2,248 sprite 的渲染性能、内嵌中文字体、音频时序仍需实测。
- 定位：研发期的"活原版"（录屏对照、验证数值、导出 `.sol` 存档结构），**不进交付物**。

---

## 5. AS3 → Godot 的中间路线

**OpenFL/Haxe（B 路线）**：OpenFL 提供 `flash.*` 兼容 API，理论上"AS3 源码 → Haxe → 编译"。但本作反编译产物含 `§§goto/§§push`（AS3 语言里没有 goto），**不是合法源码，无法编译**；必须先手工还原 174 个类的控制流。TweenMax 等库也一并被混淆。加上 Kongregate/u77/lvlboost 需剔除，实际工作量远超"改改就编译"。且产物是 hxcpp/JS，**不是 Godot**。

**as3hx**：MIT，haxelib 1.0.6，Haxe 3.x 时代产物，`delete` 等语义会故意产出不可编译代码，多年停更——只能当语法糖批量替换工具，不能当主线。

**Godot 侧现成工具**：`funexpected/godot-flash-module`（Godot 引擎模块，**原生渲染 SWF 资产**，但不执行 AS3，需自编译引擎）；资产库 *Flash animation* 插件（4.3，把 Flash 动画导入 Godot）。**没有** "SWF 逻辑 → GDScript" 的转换器，也没有成熟的"SWF → Godot"资产管线。

---

## 6. Godot 内嵌 Ruffle（C 路线细节）

- **gdCEF**（Godot 4.2+ GDExtension，CEF 内核，Windows/Linux，MIT）：加载自托管 Ruffle 页面的 WASM 版，可把 Flash 画面嵌进 Godot 窗口。代价：CEF 运行时上百 MB、性能与输入转发。
- **原生嵌入**：Ruffle 的 `ruffle_core` 是 Rust crate；社区已有 **Aether**（Godot 4.7 宿主，`AetherFlashPlayer` 用原生 Ruffle 播放 SWF）作为现成案例，证明可行，但需 Rust + GDExtension 桥。
- **独立进程**：`OS.create_process` 起 ruffle 桌面版，最省事，最不像内嵌，且仍是模拟器。

---

## 7. 方案对比

| 方案 | 保真度 | 工程量 | 技术风险 | 不用模拟器 | 本机可行 |
|---|---|---|---|---|---|
| **A** FFDec 反编译 → GDScript 全量重写 | 行为 85%，画面需重排 | 6–10 人月 | **高**：174 类平坦化 goto 汤；2,248 sprite 时间轴无对应 | ✅ | ✅（但产出慢） |
| **B** OpenFL/Haxe 重编译 | 理论最高 | ≥4 人月 | **很高**：反编译产物非合法 AS3，需先去混淆；TweenMax/第三方需替换；产物非 Godot | ✅ | ⚠️（需 Haxe 工具链，GitHub 受限） |
| **C** Ruffle 模拟 + Godot 外壳 | 100% | 1–2 周 | 低（Ruffle 个别 API 报错、性能） | ❌ | ✅ |
| **D** 资源提取 + Godot 4 玩法重做 | 玩法 85%，美术 100%（原素材），动画 60% | 2–4 人月 | 中（数值/动画重排、UI 重建） | ✅ | ✅ |
| **E** 纯 Godot 重制同类玩法（新美术） | 精神续作 | 3–6 人月 | 中（美术/设计成本最高） | ✅ | ✅ |

---

## 8. 推荐：D 为主线，A 降级为规格，C 只做参照

**理由**：本作可 100% 复用的资产极丰厚（4,844 张带 alpha 位图、22 段音效、5 套字体、规整命名的角色动画符号）；玩法是回合制/自动结算 + 数值养成，不依赖 Flash 运行时特性；而 A 会把大半时间花在平坦化代码与 2,248 个 sprite 时间轴上，B 连源码合法性都成问题，C 违背约束。

**分阶段（个人 6–10 周）**：

0. **保真参照（2–3 天）**：Ruffle 桌面版通关录屏；抓 `.sol` 存档结构；FFDec 导出 AS3 作规格书，标注职业表、训练公式、战斗结算、赛季规则。
1. **资产化（1–2 周）**：`-export image,sound,font,shape,frame,symbolClass` 全量导出；按 `TrainingAvatar_* / BGM_* / SFX_* / ui_*` 规整进 `assets/`；九宫格参数整理为 Godot `AtlasTexture` + 主题。
2. **核心系统（2–3 周）**：天数推进、5 系招募与 T1–T3 进阶、设施成长、自动战斗结算（复用原公式）、村庄/城市占领产出、联赛晋级与赛季结算、任务/事件、存档（JSON/`Resource`，字段对齐原 `.sol`）。
3. **UI 与演出（2–4 周）**：单舞台 + 模态弹窗（`Control`/自绘九宫格）、角色逐帧动画（`AnimatedSprite2D`/`AnimationPlayer`）、音效与 BGM。
4. **验收**：与 Ruffle 录像逐场景比对数值与流程，长尾模块（成就/图鉴）按需补。

**风险对策**：①平坦化代码只取**常量与命名**（字段名、`[SaveGameSystem]` 一类字符串、UI 标识），不追调用图；②时间轴动画优先"关键帧 + Tween"，不为每个 sprite 建 Godot 动画；③u77 引流与 `lvlboost` 上报直接丢弃。

---

## 9. 引用

- Kongregate 本作页（2013-04-10 首发）：https://www.kongregate.com/games/kurechii/the-kings-league-odyssey
- App Store 移动版（8M+ 玩家、奖项）：https://apps.apple.com/za/app/kings-league-odyssey/id698470765
- Google Play（内容清单）：https://play.google.com/store/apps/details?id=com.gamenauts.klo
- 续作 King's League II（Steam，2019）：https://store.steampowered.com/app/996080/Kings_League_II/
- SteamDB 引擎信息（Unity）：https://steamdb.info/app/996080/info/
- 中文玩法说明：https://baike.baidu.com/item/国王联盟：奥德赛/1847455
- 攻略/流程（Web 版约 2 小时通关）：http://androidgamify.blogspot.com/2014/07/kings-league-odyssey-walkthrough.html
- Armor Games 任务清单：https://armorgames.com/community/thread/11671705/
- Ruffle 兼容性页：https://ruffle.rs/compatibility/
- Ruffle 仓库：https://github.com/ruffle-rs/ruffle
- 用 Ruffle 在线提供本作：https://pexy.io/game/the-kings-league-odyssey/
- SilverGames 本作（标注 Flash/Ruffle）：https://www.silvergames.com/en/the-king-s-league-odyssey
- FFDec 命令行参数：https://github.com/jindrapetrik/jpexs-decompiler/wiki/Commandline-arguments
- FFDec 发布（26.6.0）：https://github.com/jindrapetrik/jpexs-decompiler
- as3hx：https://github.com/HaxeFoundation/as3hx
- OpenFL 老 Flash 项目转换讨论：https://community.openfl.org/t/converting-older-flash-air-projects/13562
- openfl/swf（SWF 资源解析）：https://github.com/openfl/swf
- gdCEF（Godot 4 的 CEF）：https://godotengine.org/asset-library/asset/2508
- godot-flash-module（Godot 原生 SWF 渲染模块）：https://github.com/funexpected/godot-flash-module
- Aether（Godot 4 + 原生 Ruffle 案例）：https://github.com/aetherkiri/aetherkiri
- Godot 资产库 Flash animation 插件：https://godotengine.org/asset-library/asset/3489

> 兼容性百分比随 Ruffle 版本变化，以官方页面为准；本报告的 tag/ABC/导出统计可重跑 `docs/klo_analysis/*.py` 与上文 FFDec 命令复核。
