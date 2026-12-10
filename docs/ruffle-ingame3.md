# Ruffle 补截报告 3：围城 ✅ / 黑市 ❌ / 终局 ❌（2026-12-08 晚）

> 承接 `docs/ruffle-ingame2.md`。本轮目标：黑市、围城（+终局）。
> 结果：**围城拿到**（`tmp/shots/orig/ingame_siege.png`，1:1、真实界面）；**黑市仍未拿到**（根因已定位，
> 但注入到能触发的那一步时读档卡死，见 §4）；**终局未动**（需第 4 层联赛，本轮未推进到）。
> 存档：注入前备份 `tmp/TKLO_01a.sol.bak3`（8051B）与游戏真实存档 `tmp/TKLO_01a.sol.bak4_real`（8079B）；
> **结束时已从 `tmp/TKLO_01a.sol.bak` 还原**（8051B，黑市计数 7 / activatedBoo=false / TotalLeagueWentThrough=0）。

## 1. 关键突破：围城的真实触发链（不再靠猜「点地图」）

AS3 复核（`§_-3A§` = tklEventSystem）：

- `§_-MT§.dailyEventChecker()` 每天依次调用 `§_-61§.nextDay()`（围城）与 `§_-2g§.nextDay()`（黑市）。
- 围城 `§_-8X§.nextDay()`：`activatedBoo && !_UnderSiegedBoo` 时，`_onGoingDays < §_-Lo§`（首轮 35）就 +1，
  **到达 35 天**才 `returnRandTerriForSiege()` → `addUnderSiegeEventIcon(...)` + `setSiegeCityRed(...)` + `_UnderSiegedBoo=true`。
- 黑市 `§_-Dk§.nextDay()`：同构，`_CountDownUntilNextMarket <= 28` 就 +1，**到 29** 才 `addBlackMarketIcon()`。
- **真正的门槛**是 `activatedBoo`：只在 `§_-QH§.UnlockFeatures()` 里、满足
  `d_CurrentLeagueState==1 && d_NoLeague==true && d_TotalLeagueWentThrough>2` 时由
  `tklEventSystem.ActivateBlackMarket()` / `ActivateUnderSiegeSystem()` 置 true。即**打穿 3 层联赛后**。

## 2. 方法：AMF3 存档读写 + 最小注入

- 工具：`tmp/sol_tool.py`（AMF3/SOL 解析：magic `00BF`、`[2:6]=len(=size-6)`、`[6:10]="TCSO"`、
  `[16:18]=name len`、body 从 30 起是「裸 U29 键名 + AMF3 值」序列，键名与对象键都不带 0x06 marker；
  traits 头 `U29 = count<<4 | dynamic<<3 | ext<<2 | 3`，trait-ref 复用 `(index<<2)|1`）。
- 注入：`tmp/sol_inject.py`（等长字节替换 + 改 header 长度）；每次注入前备份、注入后写回
  `%LOCALAPPDATA%\ruffle\SharedObjects\localhost\#kurechii\TKLO_01a.sol`，再重启 Ruffle 读档。
- 实测有效的注入（围城）：
  - `UnderSiegeSaveData.activatedBoo = true`（bool `0x02→0x03`）
  - `UnderSiegeSaveData._onGoingDays = 35`（int `04 00→04 23`）
  → 读档后**点地图推进 1 天**，地图中心立即出现白色围城图标（`addUnderSiegeEventIcon` 生效），
  城镇被 `setSiegeCityRed` 染红。
- 截图路径：地图 → 点**被染红的金色城镇**（约 (100,182)）→ 打开 `ui_siegeUI`（`§_-Hx§.§_-R7§` 分支：
  `§_-Ty§[i].siegeState == §_-6k§` 且 `dotMC.name != mp_capital1MC` 时进围城 UI）。
  点击白色图标本身**无效**（事件 target 不是 `Event_Siege`，会落到地图 → 推进一天/弹联赛对阵）。

## 3. 围城界面（`ingame_siege.png`，700×480 1:1）

紫色标题条弹窗；左上是领地缩略图（金色城堡）+ 右侧图标；左栏标题只剩「!」（CN 缺字）；右栏：
难度 ★（1 星）、角色 `ATTACKER`、攻城开销 **−210 金**、需要时间 **3 DAYS**；分隔线下
**HILLTOWN** 月收益 `+400 金 / +2 水晶 / +1`；底部双按钮「后退」「遭遇 −210」。

## 4. 卡点：黑市（如实）

- 在 `activatedBoo=true` + `_CountDownUntilNextMarket=28` 的注入下（`docs/ruffle-ingame2.md` 用的同一存档），
  点图推进后**地图上没有任何可见黑市图标**，点 `(412,333)`（`addBlackMarketIcon` 的硬编码坐标）
  只会推进一天/弹联赛对阵。
- 反证：16 天推进后重新读取游戏自己保存的存档（8071B），`_CountDownUntilNextMarket` **仍是 7**、
  `_GotMarketNow=false`、`activatedBoo=false` —— 说明日常事件链里黑市分支被整体跳过
  （`activatedBoo=false` 时 `§_-Dk§.nextDay()` 直接 return），**计数不会自己走**。
- 试图把「游戏已保存的真实存档（8079B）」的 `_CountDownUntilNextMarket` 改成 28 后，
  读档**卡死在 KURECHII LOGO 屏**（多次 20s+ 无进展）；回滚到 `bak`（8051B）后又能正常进档。
  → 判定：该 8079B 存档是上一轮注入后被游戏回写的混合状态，**结构已不可靠**，不宜在其上继续注入。
- 结论：黑市需要 `activatedBoo=true` 且计数到 29；前者在真实进度下要「打穿 3 层联赛」，
  后者要再等 22 天。本轮没有可用的干净存档同时满足，且注入路径会把存档写坏，**故未拿到黑市界面**。
  下一步建议：在**干净存档**上先打穿 3 层联赛到 `d_NoLeague=true`（此时 `ActivateBlackMarket` 才会真触发），
  再连推 29 天；或改用「注入后立刻截图、不触发游戏保存」的时序（本次连推 16 天触发了保存，把状态写混）。

## 5. 对照差异（围城：原版 → 重制）

| 项 | 原版（`ingame_siege.png`） | 重制（`tmp/shots/restore/04_siege.png`，`project/scenes/siege.tscn`） | 判定 |
|---|---|---|---|
| 形态 | **单领地详情弹窗**（从地图点被围攻/可占领领地进入） | 全屏 14 行领地列表 + 玩家战力/天数/已占 n/14 三格 | **D**：入口形态与信息组织不同 |
| 领地数据 | HILLTOWN 一项；难度 ★1、角色 ATTACKER、开销 −210 金、3 DAYS、月 +400 金/+2 晶/+1 | 14 领地（Hilltown/Luogh/Jainesmire… 地名与原版一致）；难度数值、需天数、敌军 3 体/阵容/战力、费用 | **C**：数据同源（14 = 村庄6+城镇4+城市3+城堡1），表现维度不同 |
| 角色/阵营 | 攻城方 `ATTACKER`（也有防御分支 `DefenderStance`） | 无 ATTACKER/DEFENDER 区分 | **D**：攻/防双态未还原 |
| 成本与时间 | 攻城开销按领地类型定价（此例 210），需 3 天 | 费用 100/300/600/1500 分档，需天数 3–6 | **C**：定价模型可对照，数值不同 |
| 收益 | 月收益 +400 金 / +2 晶 / +1（第三种资源） | 奖励与月度产出**未导出**（界面自注 TODO） | **D**：收益侧缺失 |
| 流程 | 「遭遇 −210」→ 进入战斗（攻/守）；原版是先有地图事件（被围攻）才可进 | 「围城」→ 第 N 天「结算」；无地图事件前置，`data/siege.json.gate` 仅 AVAILABLE+费用 | **D**：原版由事件驱动，重制是常驻列表 |
| 布局/风格 | 紫标题条 + 灰噪底 + 橙卷边；左缩略图/右数据两栏 | 深紫背景 + 红色标题区 + 表格行 + 橙色按钮 | **C**：同一套紫色调，结构不同 |

## 6. 新增可回填事实

- 围城/黑市都是「**日常事件**」：`dailyEventChecker` 每天 +1 计数，围城 35 天（后续 63 天）、黑市 29 天；
  触发时**自动把地图平移到该点**（`shiftTheMap`），围城还会把城镇染红。
- 围城 UI 的入口是「点被染红的城镇图标」，不是围城图标本身；点击围城图标会落到地图（推进一天）。
- 存档：`.sol` 里 `BlackMarketSaveData` / `UnderSiegeSaveData` 字段一一对应 AS3 的 `§_-a6§()` / `§_-M9§()`；
  游戏会在**读档后若干天/战斗结算后**回写存档，注入后要在此前截图，否则被封存成混合状态。
