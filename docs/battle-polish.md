# 战斗细化：King loopHold / RoyalGuard 装配 / 技能特效

> 依据：libil2cpp.so 反汇编 + dump.cs；数值均可在 `battle_system.gd` 常量注释追溯。

## 0 一句话
补 `battle-skills.md` §4 三处缺口：state 7 loopHold、RoyalGuard 反伤回血装配、技能特效细化。

## 1 反汇编复核（两处文档勘误）
- 状态表 `0x1048DB0` 解出 state 7 → `0x759C60`。
- loopHold Id 位图（`0x75985C`/`0x759C6C`）指令解出 `0x8400004000000000` → **{38,58,63}**；文档记 {38,62,63}。实现取并集，并允许 `loop_hold` 字段覆盖（King=47 不在位图内，场景层显式打开）。
- RoyalGuard：dump.cs 与 `data/recruitment.json` 均为 **Id 40**，文档写 41；回血公式无争议 `max(0,(P_Atk−对手P_Def)×0.3)`、0.5s。Dragoon=43，`Max_Hp×0.08`/60 帧。
- 动画名表无 loopHold（只有 Idle/Attack/Walk/Charge/ChargeLoop…），循环动画只能回退 idle + 特效。

## 2 改动
- **引擎**：新增 `LOOP_HOLD_IDS`、changeToAttack=160、Invoke=0.1s、接触阈值 70；单位加 `enum_id/loop_hold/timer/cycles/contact_done`，按 Id 自动判定、显式字段优先。进入 hold 区间置 `state=loop_hold` 并每 0.1s 发事件；`≥160` 留循环按 holdTime 出手，`[150,160)` 恢复 P_Atk 回 moving，`<150` 进 attack，`<70` 触发一次接触协程（`>150` 复位）；近战 loopHold 沿用接触互击。hold_time=0 时出手兜底 0.5s。
- **事件**：新增 `loop_hold {unit,side,x,cycle,dist,contact?}`。
- **场景**：unit_id→enum_id（`unit_generation.json` 的 `unit_enum.names`，与 dump.cs 逐项一致）；royal_guard 装 0.3/0.5s，dragoon 装 0.08/1s，king 开 loop_hold；按单位加载 `assets/units/<kind>/<kind>_frames.tres`（缺失回退阵营默认）；动画优先 loopHold→ChargeLoop→idle。
- **特效**：Blast 三层冲击环+放射火花；Heal 绿闪/绿圈/绿光柱/上升微粒；Regen 区分 Dragoon 绿环与 RoyalGuard 金白护盾环；loopHold 每 0.1s 脉冲环+呼吸缩放，接触时大冲击环+"震击"。

## 3 验证
新增 `tests/test_battle_polish.gd`：13 组 51 项断言（失败 `quit(1)`）。覆盖 Id 判定、0.1s Invoke 间隔、≥160 出手节奏（首发 1.52s）、155 逼近并恢复 P_Atk、<150 出手、<70 接触只一次且 >150 后可再触发、近战互击、RoyalGuard (20−5)×0.3=4.5/0.5s、攻防差≤0 不回血、场景装配字段与 enum_id 40/43/47、动画选择、按单位取帧、真实 `battle.tscn` 内 1.3s ≥2 次回血、King ≥5 次 loopHold 事件且动画回退 idle。既有 `test_battle`/`test_battle_skills` 语义未变。

## 4 遗留
- 接触协程正文未反汇编（仅见 `set_isTrigger(false)`），只还原门控+事件，不另结算伤害。
- loopHold 出手用 cooldown 复刻 WaitFinishHold；AttackSpeed 为空的 0.5s 兜底是工程保护。
- RoyalGuard 按 unit_id 装配，规避 Id 41/40 的数字歧义。
- 工程无 loopHold 动画帧，需美术补；接触判定仍是 1D。
