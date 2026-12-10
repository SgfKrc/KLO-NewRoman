# 训练/设施/日循环/联赛接线（B1·B5·B6·B11）

只写 `systems/{training,day_loop,league,upgrade_facility}.gd`、`scenes/{training,league}.gd`、
`tests/test_{training_wire,training,training_flow,league}.gd` 与本文件。

## 训练曲线（B1）
- 事实源 `DayLoopSystem.TRAINING_DAYS/TRAINING_TP`（12 档真实值）；`TrainingSystem.training_curve()`
  运行时 load 读取，不硬编码。
- plan/start_training/advance_training 委托 DayLoopSystem → 训练场与日循环同一「买天数/推进/结业」语义。
- 训练场：12 档下拉 +「开始训练（N 天/X TP）」+ 说明行；买后按天推进，满 N 天结业，可再开训。
- 等级 XP 仍占位：训练每天 50×设施倍率 XP，桥接 Lv.5 进阶。

## 设施效果（B5）
`DayLoopSystem.facility_effects(save,ctx)` 统一消费 `UpgradeFacilitySystem.effects`：
- max_tp_bonus +3/+6 → TP 月刷新上限（原有）
- training_effectiveness ×2 → `_xp_per_day`/`apply_training_xp`/`TrainingSystem.daily_xp`
- siege_loot ×1.2 / siege_cost ×0.8 → `apply_siege_loot`/`apply_siege_cost` + 围城钩子倍率
- quest_reputation ×2 → `apply_quest_reputation` + 任务钩子倍率 + `quest_reputation_award`
  （读 quests.json 的 rep_points 算出实际声望点）
- quest_reward null → `apply_quest_reward`/`quest_reward_award` 原值 + `multiplier_known=false`

`advance_days` 返回 effects 摘要；联赛底部显示摘要；UpgradeFacilitySystem 新增
`apply_training_xp`/`effects_from_save`。

## 日循环 tick（B6）
新增 `tick_day(ctx)`/`tick_days(days,ctx)`（=advance_days 别名）：日历+钩子+TP 月刷新+训练/联赛倒计时。
训练场与联赛推进按钮改调 tick_day；旧 advance/tick 签名保留。

## 联赛首场间隔（B11）
`first_match_days`（village 14/其余 42）、`subsequent_days`=28；new_season 用首场间隔，
resolve_match 后重置 28。`_hook_league` 递减联赛自身 days_left（不被日历覆盖），老档按层内首场
间隔初始化；界面显示首场/后续间隔。

## 测试
- 新增 `test_training_wire`（8 组：曲线、tick 语义、设施效果+apply_*、训练×2、围城/任务钩子、
  首场 14/42、训练场买 6 天/3 TP→结业→再开训、联赛场景 14→13+摘要）。
- 更新 `test_training`/`test_training_flow`/`test_league`（曲线委托、买天数、首场间隔）。
- 全量 27+1 headless 全绿。

## 遗留
1. 围城/任务结算点不在所有权：倍率已由 apply_* 与钩子返回值暴露，结算点一行接入；围城奖励未导出。
2. quest3 奖励倍率未导出 → null。
3. DaysTrained 属性效果未导出：只推进天数+桥接 XP。
4. 等级 XP 曲线（100/×1.5）占位。
5. 首场间隔与日历 daysB4Match 独立递减；宣战以日历为准（medium）。

验证：`$G --headless --path <project> --script res://tests/test_training_wire.gd`
