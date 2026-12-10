# 兵种 SpriteFrames 全量生成与判定复核

生成器 `tmp/gen_spriteframes.py`（v2 判定），批量验证 `tmp/verify_all_spriteframes.gd`
+ `tmp/check_tres_structure.py`，人眼复核拼图 `tmp/montage_units.py`（图在 `tmp/sf_work/`）。

## 1. 处理结果

- **64 个兵种 / 7376 帧全部生成**，无跳过、无报错。产物：
  `project/assets/units/<slug>/frames/*.png` + `<slug>_frames.tres`
  （引用 `res://assets/units/<slug>/frames/…`，结构与 `archer_frames.tres` 一致）。
- **239 条动画**：idle/attack/die 三条齐备（47 个兵种另有 effect，共 608 帧）。
  loop：idle/attack=true，die/effect=false；speed：8/8/6/8。
- `project/assets/manifest.json` 已并入 64 兵的 tres 路径、帧数、动画名 + 帧数 +
  loop + speed；`unit_catalog` 换成新口径；scenes/ui/audio 未动。
- 逐帧分类明细：`tmp/sf_work/spriteframes_report_v2.json`。

## 2. 判定复核（Hunter / RoyalKnight / BanditMage）

拼图 + 逐帧特征表核对，**三者原判定确实误判**，共 3 个成因，均已修正：

1. **段级绝对规则污染**（主因）。旧版「段内 die 帧 ≥ 2 就整段判 die」把整块待机段
   吞掉：Hunter 0–94 共 95 帧里只有 2 个 die 帧却整段判死 → idle 13/die 115。
   改为**纯占比**（die ≥ 30%、attack ≥ 25%）后 2/95 不再触发。
2. **蓝光 ≠ 死亡**。技能爆发也走蓝光：RoyalKnight 112/115/116、Hunter 131/133/142
   是站立的蓝色技能弧（亮度 130–140 > 中位 118），旧版判 die。现蓝光只作为
   「大面积爆发 → attack」的支持条件。
3. **横向伸展 ≠ 倒下**。长武器把 bbox 拉宽：BanditMage 175×65、RoyalKnight
   106×80 的站立帧被旧版判 die。现 die 需**三项同时成立**：宽高比 >
   max(1.30, 1.40×该兵种中位宽高比)、bbox 高 < 0.90×该兵种中位高、面积 ≥
   0.45×中位面积（法杖/箭矢被切成单体 sprite 时也「又宽又矮」，靠面积下限剔除）。
   全部阈值按兵种自身分布导出。

修正前后（动画帧数）：

| 兵种 | v1 | 修正后 |
|---|---|---|
| Hunter | idle 13 / die 115 / fx 20 | idle 107 / attack 3 / die 18 / fx 20 |
| RoyalKnight | idle 11 / die 80 / fx 30 | idle 70 / attack 6 / die 15 / fx 30 |
| BanditMage | idle 42 / die 84 | idle 86 / attack 10 / die 30 |
| Archer（对照） | 87 / 14 / 10 / 5 | 88 / 20 / 3 / 5 |

另 61 兵种同步重跑，同类污染一并消失（Wizard die 29→26、Windwalker 34→21、
KurestalMaiden 43→27、USentinel 38→23、Gladiator 45→18、Warrior 52→11）；
现全部兵种 idle ≥ 51%、die ≤ 27%。

## 3. 抽查结论

- **BanditMage die 判定正确**：20 个 die 帧是同一「横躺 + 法杖平伸」姿势
  （175×65、宽高比 2.69）；attack 是站立的紫色爆发/白光闪，两类分得很开。
- **RoyalKnight**：die = 头盔前倾、身体横倒带蓝碎屑；attack = 35/47/52 闪光帧 +
  112/113/115/116 蓝色技能弧；effect = 独立刀光/弯月/裸剑（30 帧）。
- **Hunter**：die = 躺倒中箭姿势（18 帧）；effect = 飞行箭矢与火花（20 帧）；
  attack 仅 3 帧（见下兜底）。
- **Godot 4.7.2 headless**：`SUMMARY 64 0 7376 239` —— 64/64 tres 可 load、
  类型正确、必含 idle/attack/die、逐帧纹理非空且尺寸 > 0；纯文本结构校验
  （load_steps / ext 引用 / 磁盘 PNG / 动画顺序）64/64 通过。

## 4. 失败清单 / 低置信项

没有硬失败（无缺 tres、无加载失败、无空动画），但 **17 个兵种用了兜底动画**
（图集里缺该类别帧），manifest 的 `fallbacks` 已逐条记录：

- attack 用「帧级连续 run」兜底（4）：BlackWarrior(2)、Hunter(3)、
  Nightshade(1)、UGladiator(2) —— 动作很短。
- die 用 run 兜底（4）：Champion(1)、FirstGoldKnight(1)、UHunter(1)、USniper(2)。
- die 用 synthetic 兜底（10，**置信最低，只是占位**，按宽高比取最像的 3 帧）：
  FourthGoldKnight、Kuregon、Lancer、Nightshade、Phantom、Spearman、
  ThirdGoldKnight、UCrusader、ULancer、USpearman。

必须说明：`battle.gd` 无条件 `play("attack")` / `play("die")`，缺名字 Godot 会
报错且不显示，所以留少量低置信帧占位优于空动画。

## 5. 后续建议

1. **拿到 ground truth**：`.bytes` 只有像素、帧名无动画语义；应从 Unity
   `sharedassets*.assets` 解出 SpriteAtlas 子图名，按 clip 名归类可直接替换本启发式。
2. **10 个 synthetic die 兵种优先人工过一遍**，目前死亡动画不可信。
3. 代码侧加保护：`if sf.has_animation("die")` 再 play，避免将来缺名崩溃。
4. 校验进 CI：`gen_spriteframes.py --all` → `godot --headless --import` →
   `verify_all_spriteframes.gd`，退出码非 0 即失败。
5. `effect` 只生成了资源、场景未使用；要做技能特效叠加还需定锚点与播放时机。
