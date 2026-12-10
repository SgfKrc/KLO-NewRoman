# KLO 64 兵种 classStatBonuses 提取报告

> 结论：**47/64 确证提取**，写入 `project/data/class_stats.json`；其余 **17 个在原版中无该条目**（运行时为 0），非读取失败。全程静态分析，未执行任何下载/程序内容，无编造数值。
>
> JSON 契约：顶层键即 `unit_id`（与 `units.json` 的 snake_case 对齐），另带 `_source` / `_confidence` / `_unit_semantics` / `_meta` / `_audit`；`_audit` 含每条目的 `display_name`、`tier`、`adv_classes`、原始字符串，可直接用于修正 `units.json`。

## 1. 关键更正：数据不在 Inspector 数组

原假设（`UnitInfo[] infos` 为场景 Inspector 序列化）不成立：

- `ClassAdvHelper.Awake()` @0x4CCE64 先调 `InsertData()`，再 `str x0,[x19,#0x18]` —— **`infos` 被 `classAdvData.ToArray()` 覆盖**，场景里的值不参与游戏逻辑。
- `dump.cs` 显示真实数据源是 `InsertData()` @0x4CCF48 的硬编码：47 次 `new UnitInfo()` + `UnitInfo.Init(...)`。
- 场景侧旁证：level0–4 的 MonoBehaviour 序列化块最大仅 828/1028 B，装不下 47 条 UnitInfo；场景内也搜不到含数据的 `ClassAdvHelper` 实例。

因此 **typetree / Ghidra / Frida 三条路线都不需要**，直接反汇编 IL2CPP 即可。

## 2. 数值载体：字符串字面量

`ClassStatBonuses.Init(string rawData)` @0x4D12B4 先按 `'%'`（0x25）切分，再对每段按 `':'`（0x3A）切分，用 `String.GetHashCode()` switch 匹配键名，`int.Parse` 取值，未出现的键保持 0。

原始字符串即游戏内进阶界面的展示文案：

```
Physical Defense : 10%Magic Defense : 10%Max Hp : 10%Knock Back Resistance : 30%
Physical Attack: 20%Attack Speed: 10%Critical Rate : 15% Critical Damage :10%
```

键名存在书写变体（`Physical Attack:` / `Knockback Power :15%` / `Knock Back Resistance`），解析时统一空白后匹配，11 项均可识别。

## 3. 提取方法（可复现）

`tmp/il2cpp/`：

| 脚本 | 作用 |
|---|---|
| `extract_insertdata.py` | capstone 反汇编 0x4CCF48，顺序模拟 `ADRP/ADD/LDR/MOV/NEWARR/STP`，还原 47 次 `UnitInfo.Init` 全部实参 |
| `build_class_stats.py` | 解析 bonus 字符串 → 11 字段，映射 UnitEnum→units.json 键，写 JSON |
| `scan_callers.py` | 全 `.text` BL 扫描，证明数据来源唯一 |
| `verify_class_stats.py` | 独立实现复算 + 量级校验 |

**难点与解法**：Metadata v24 的字符串指针槽在 `.bss`，文件内为未初始化值，静态无法解引用。但槽的**初始值**恰等于 Il2CppDumper 输出的 `ScriptString.Address`，故把「不可映射的槽地址」直接当作字符串标识，即可命中 `stringliteral.json`（已验证 `*(0x1534088)=0x160E390` → `Physical Defense : 10%…`）。

## 4. 证据链

1. `ClassStatBonuses.Init(string)` **47 处调用** == `UnitInfo.Init` 47 处，位置全在 InsertData 内。
2. 全 `.text` BL 扫描：`Init(int×11)` 重载 **0 调用**。
3. `UnitInfo..ctor` 48 处 = 47（InsertData）+ 1（`GetUnitInfo` 的 `Dictionary.TryGetValue` 未命中后新建空对象）。
4. 进阶链自适应闭合：`Warrior→[Lancer,Spearman]→[Gladiator,Berserker]`、`Magician→[Wizard,Cleric]→[Sage,Bishop]`、`Archer→[Ranger,Hunter]→[Sniper,Sentinel]`、`Knight→Templar→Paladin`、`Thief(T2)→Assassin`。
5. 独立实现重解析 47 条，**0 处不一致**；值域 0–50 且全为 5 的倍数。

## 5. 量级验证（对照 `docs/il2cpp-spec.md` §3.2）

数值语义为**百分比加成**（10 = +10%）：字符串本身带 `%` 且是 UI 展示文案，应用后落在合理区间。

| 兵种 | 加成 | 基准→结果 |
|---|---|---|
| knight (T1) | maxHp 10% | BaseHp 20 → 22 |
| archer (T1) | criticalRate 10% | BaseCriticalRate 10 → 11 |
| warrior (T1) | movement 10% | BaseMovementSpd 138 → 151.8 |
| dragoon (T3) | maxHp 50% / movement 25% | 30.0 / 172.5 |
| thief (T2) | criticalRate 20% | 12.0 |
| abyss_knight (T3) | maxHp 30% / critRate 20% | 26.0 / 12.0 |

均无量级异常：全 0、负值、超出 100 等错位特征均未出现，可排除读取偏移。

## 6. 缺失的 17 个兵种

`king`、`gold_knight_1..5`、`black_archer`、`bandit_archer`、`bandit_mage`、`bandit_warrior`、`drake_blue`、`drake_red`、`black_knight`、`black_mage`、`black_templar`、`black_warrior`、`kuregon`。

InsertData 只插入 `UnitEnum 0..46`；`GetUnitInfo` 对 47..63 走字典未命中分支返回**空 UnitInfo**，故其 classStatBonuses 原版即为 0。这些是敌方/特殊 NPC，战斗数值由 `UnitGenerator` 按 STR/STA/INT/AGI 程序化分配，不走职业加成。

**建议**：重制版对这 17 个直接取 0，或按对应普通职业复制（BlackKnight≈Knight 等）；后者属设计决策，不应写进本表。

## 7. 附带发现：`units.json` 需要修正

APK 内权威值（已写入 JSON `_audit`）与现有 `units.json` 冲突：

- **tier 错**：`spearman` 应为 **2**（现 3）、`gladiator` 应为 **3**（现 2），二者写反。
- **advClasses 错**：`warrior` 应为 `[lancer, spearman]`；`lancer` 应为 `[gladiator]`；`gladiator` 应为 `[]`。
- **displayName 为占位**：如 `royal_knight` 实为 `Templar`、`kurestal_knight` 实为 `Paladin`、`thief` 实为 `Rogue`、`kurestal_maiden` 实为 `Sage`、`abyss_knight` 实为 `Obsidian Knight`、`android_guy` 实为 `Androknight`。

## 8. 限制

- 百分比加成的**应用位置**（单位基础值乘算 or 战斗计算时叠加）尚未反汇编定位；`TrainingManager.CheckFullUpgradeLevelUPAndClassAdv` 内未见直接读取该结构，建议后续查 `UnitBattleManager` 初始化链。
- SWF 侧 `returnClassStats()` 是「4 维属性→战斗属性」的成长公式，与本次职业加成不是同一张表，故未用于交叉验证。
