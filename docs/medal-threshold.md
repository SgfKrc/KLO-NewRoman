# 成就徽章六档阈值（RankingReqAry）逆向报告

> 结论：原版六档徽章 A0–A5 的阈值表已从 SWF 的 AVM2 P-code 解出，不再依赖「50 级均分」。
> 徽章按成就点 rank 换图；`docs/asset-remaining.md` 遗留 2 的「原版 6 档与重制 50 级不是一套表」已解决（该文件未改）。

## 1. 原版阈值（高置信）

成就管理器 `§_-HH§/§_-Tk§`（`RankingReqAry` / `RankingTitlesArray` 所在类）。

| rank | 阈值来源 | 原版点数区间 |
|---|---|---|
| A0 | — | ≤ 50 |
| A1 | `RankingReqAry[0]` = 50 | 51–200 |
| A2 | `RankingReqAry[1]` = 200 | 201–500 |
| A3 | `RankingReqAry[2]` = 500 | 501–900 |
| A4 | `RankingReqAry[3]` = 900 | 901–1079 |
| A5 | `RankingReqAry[4]` = 全部成就点 | ≥ 1080（满点） |

**填表证据**：构造函数 `RankingReqAry = []`；`§_-4a§` 在遍历 `AchListAry` 累加私有 `§_-1n§`
（全部 `AchPoint` 之和）之后写表，P-code 逐条为
`getproperty RankingReqAry; pushbyte i; <常量>; setproperty`：

```
[0]=pushbyte 50   [1]=pushshort 200   [2]=pushshort 500
[3]=pushshort 900 [4]=getproperty §_-1n§
```

**判定证据**：`§_-OK§` 的 P-code（`ifnge` / `ifngt` 已逐分支模拟确认）：
`pts >= ary[4] → 5`；`pts > ary[3] → 4`；`pts > ary[2] → 3`；`pts > ary[1] → 2`；
`pts > ary[0] → 1`；否则 0。rank 5 是 `>=`，其余是**严格大于**——50 点仍算 A0，51 点才 A1。

**总量证据**：`§_-1n§` = `AchListAry` 全部 67 条的 `AchPoint` 之和 =
10×21 + 15×34 + 30×12 = **1080**；67 = 7+9+6+11+8+11+15（七组成就表）。

**徽章切图证据**：成就窗 `§_-KH§:501` 的 `§_-LC§(AvatarMC, "A" + CurrRankLevel)`；
同函数 500 行的「下一级」文本与 486 行进度分母都用 `RankingReqAry[CurrRankLevel]`，
说明索引就是 rank，A0..A5 即六档徽章 sprite 56534/56466/56396/56324/56246/56166。
六档称号 `RankingTitlesArray` 为「乡镇英雄/城市之主/国都圣骑士/城堡冠军/圣骑士宫殿/联赛传奇」。

## 2. 重制换算（中置信）

重制数据来自 APK，54 条 / 640 点（`data/achievements.json._meta.total_points`），
与 SWF 版 67 条 / 1080 点不同源。绝对阈值直套会让 A4（901）/A5（1080）永远不可达，
因此按占比等比换算（严格大于语义保留）：

| rank | 原版 req | 640 点制「进入该档最少点」 | 重制区间 |
|---|---|---|---|
| A0 | — | — | 0–29 |
| A1 | 50 | 30 | 30–118 |
| A2 | 200 | 119 | 119–296 |
| A3 | 500 | 297 | 297–533 |
| A4 | 900 | 534 | 534–639 |
| A5 | 1080 | 640 | 640（满点） |

公式：`最少点 = floor(req × max / 1080) + 1`。总量回到 1080 时结果自动等于原版（51/201/501/901）。

## 3. 改动

- `scripts/systems/achievement_system.gd`
  - 新增 `RANK_TITLES`、`RANK_REQ_ORIGINAL = [50,200,500,900]`、
    `RANK_REQ_ORIGINAL_MAX_POINTS = 1080`、`RANK_MAX = 5`；
  - 新增 `rank_thresholds(max_points)` / `rank_for_points(points, max_points)` / `rank_title(rank)`；
  - `medal_summary()` 增加 `rank` / `rank_title` / `rank_thresholds` / `next_rank_points`，
    原有 `level`（50 级推断）等字段语义不变。
- `scripts/scenes/achievement.gd`
  - `_medal_tex(rank)` 直接按 rank 取 A0..A5，删除 `floor((level-1)*6/50)` 均分；
  - 调用点改 `_medal_tex(int(ms["rank"]))`，初始 A0；帮助/状态文案标注「徽章为原版还原值，
    等级/收入仍是推断」。
- `tests/test_achievement.gd` 新增 `_test_rank_thresholds`（1080 制逐点边界、640 制换算、称号、
  `medal_summary` 接线、UI 贴图断言）；`tests/test_achievement_wire.gd` 的
  `_test_reward_dashboard` 增加 rank 断言。`data/achievements.json` 未改。

## 4. 复现

```bash
# P-code（FFDec 26.6，类名含 § 需引号；在资料仓 F:\sgfd8314\godot_game 下执行）
java -jar tools/ffdec/ffdec.jar -format script:pcode \
  -selectclass '§_-HH§.§_-Tk§' -export script tmp/pcode/out \
  "F:\sgfd8314\The-King's-League-Odyssey.CN.SWF.U77\The-King's-League-Odyssey-cn.swf"
# 输出：tmp/pcode/out/scripts/§_-HH§/§_-Tk§.pcode
# 测试（在 F:\sgfd8314\klo_remake 下）
project 的 headless 测试：godot --headless --path project --script res://tests/test_achievement.gd
bash tmp/run_tests.sh    # 全量 32 个
```

## 5. 置信度与遗留

- 高：四个阈值常量、满点 = 成就点总和、`>` 与 `>=` 的分支差异、`A{CurrRankLevel}` 切图。
- 中：640 点制的等比换算（假设两版总量差异只来自条目数）。
- 遗留 1：重制 54 条 / 640 点 vs 原版 67 条 / 1080 点（差 13 条 / 440 点）；补齐后阈值自动回归原值。
- 遗留 2：原版「奖章等级 Lv.N / 50」自身公式仍未解出（界面那一行仍是重制推断），
  与六档 rank 是两套表，不要互相推导。
- 遗留 3：原版 `GoldBonus=[0,200,600,1000,1500,2000]`、`CrystalBonus=[0,1,2,3,4,5]` 也按
  `CurrRankLevel` 取（`§_-KH§:498`），是**按 rank 的六档月奖励**；重制当前仍按点数线性给收入，
  未切换——这是后续可选项，不在本次范围。
