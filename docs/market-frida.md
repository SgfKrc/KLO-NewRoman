# 黑市汇率表：静态解出报告（还原度审计 A6 · 材料缺口）

> 目标：解出 KLO 移动版（Unity IL2CPP）黑市的 Inspector 字段——两张 base 汇率表、`iBasePercentage`、
> `interval` / `availableDuration`。**结论：全部解出，confidence high。**
> 复现脚本 `tmp/market/dump_market_tables.py`（只读 libil2cpp.so + global-metadata.dat）。

## 0. 结果

| 字段（偏移） | 真值 | 语义 |
|---|---|---|
| `baseMoneyForCrystal` (0xE8) | `[[1200,1],[5900,5],[11600,10],[22600,20],[55000,50]]` | 付金币 → 得库雷斯塔 |
| `baseCrystalForMoney` (0xE0) | `[[2,1000],[4,2000],[9,5000],[16,10000],[30,20000]]` | 付库雷斯塔 → 得金币 |
| `iBasePercentage` (0xB8) | `5.0f` | `CalculateBonus` 的百分比系数 |
| `BlackMarketController.interval` | `28` | 每 28 天一轮 |
| `availableDuration` | `14` | 每轮开放 14 天 |

与 2013 Flash 版对照：**水晶→金完全一致**（2/4/9/16/30 ↔ 1000/2000/5000/10000/20000）；
**金→水晶移动版更贵**（Flash 800/3900/7500/14400/34000，移动版 1200/5900/11600/22600/55000）。
两版同构不同值——这正是不能拿 Flash 表冒充移动版的原因。

## 1. 关键判断：卡点不在 typetree

「UnityPy 读不到 MonoBehaviour typetree → 全 null」是现象，不是根因。实测场景
`9d0bda44e4a344de5aab8f67ea6b38dc` 里 BlackMarketManager 实例（pathID 7620）的序列化数据
**236 字节 = 32 头 + 216 字段**，手工解析恰好是 14 个 public 字段：
11 个 PPtr（cam…questDetails）+ `tradeRatio[5]`（5×PPtr）+ 2 个 enum，**一个字节不剩**。

用 DummyDll + dnfile 核对字段 flags：`baseMoneyForCrystal` / `iBasePercentage` 等全是 `private`，
没有 `[SerializeField]` → **Inspector 里根本没有这些值**，Unity 的 typetree 也永远读不到。
真值来自 C# 字段初始化器：

```
.ctor(0x4B8934)  new float[5,2]（维度常量 0x10460C0 = {5,2}）
              → RuntimeHelpers.InitializeArray(array, fieldInfo)
              → metadata FieldDefaultValues[fieldIndex] → dataIndex
              → fieldAndParameterDefaultValueData[dataIndex]（10 个 float）
```

## 2. 静态方法（五步）

1. **定位脚本**：`globalgamemanagers.assets` 的 MonoScript 表 → `BlackMarketManager` pathID 1109、
   `BlackMarketController` pathID 245。
2. **读场景序列化数据**：扫 bin/Data 全部 bundle，按 `m_Script.pathID == 1109/245` 找实例；
   手工解析（PPtr = fileID int32 + pathID int64；m_Enabled 1 字节；m_Name 对齐字符串）。
   BlackMarketController 的 raw 尾部 `0e000000 1c000000` = **14 / 28**（两个实例一致）。
3. **反汇编 .ctor**：`0x4B8974 mov w8,#0x40a00000` → `0x4B8980 str w8,[x19,#0xb8]` = `iBasePercentage 5.0f`；
   4 次 `InitializeArray`（0x4B89A8 / 0x4B89E4 / 0x4B8A60 / 0x4B8A9C）按
   `crystalForMoneyList → moneyForCrystalList → baseCrystalForMoney → baseMoneyForCrystal` 赋值。
4. **解析 metadata v24**（sanity 0xFAB11BAF / version 24）：
   - header 27 对 (offset,size)；`fields` 表实测**项宽 16 字节** `{nameRel, token, 0, typeIndex}`，
     字符串是相对 `string` 区起点的字节偏移（不是索引）；
   - `FieldDefaultValues` 项 12 字节 `{fieldIndex, typeIndex, dataIndex}`；
   - 4 张 5×2 表的 default data 挂在 `<PrivateImplementationDetails>` 的 `$ArrayType$40` 哈希字段上
     （fieldIndex 21884–21887，dataIndex 0x1468E/0x146B6/0x146DE/0x14706），**不是**挂在 base 字段本身。
5. **定列语义**：反汇编 `GetTradeInRatio(0x4BA3A8)`——`iTradeInValue = 表[row,0]`（付）、
   `iReturnValue = 表[row,1]`（得）、`iReturnBonus = bonus 表[row]`；`Initialization(0x4BA1B4)`
   里 `crystalForMoneyList = baseCrystalForMoney`、`moneyForCrystalList = baseMoneyForCrystal`
   → 列 0 = 支付量、列 1 = 得到量，bonus 只加在得到量上。

## 3. 交叉验证（置信度依据）

- **自洽**：`baseMoneyForCrystal` 第 2 列 = 1/5/10/20/50（水晶量），`baseCrystalForMoney` 第 2 列
  = 1000…20000（金币量），与方向定义吻合；脚本里写成硬断言。
- **派生表自洽**：`CalculateBonus(0x4BAA2C)` = `floor(value×(iBasePercentage×bonusType)/100)`
  （除数常量 0x103D624 = 100.0）。金鳞 Honoured（水晶 bonus 2）→ 额外水晶 `[0,0,1,2,5]`；
  暗影 Honoured（金币 bonus 2）→ 额外金币 `[100,200,500,1000,2000]`，量级合理。
- **timing 语义**：`OnDayPassed(0x4B86D4)`——累计天数 ≥ interval → 取模归零 + SetState(Available)；
  Available 态下 duration 倒计时 ≤0 → 关闭。与 Flash 版 28 天周期一致。
- 结论：表 / `iBasePercentage` / timing 均为 **high**（metadata 默认值 + 反汇编 + 场景数据三源互证）。

## 4. 动态（Frida）路线：不可行

- `pip show frida` → 未安装；`adb devices` → 无设备；常见模拟器目录（BlueStacks/LDPlayer/Nox/SDK）均不存在。
- 即使补装 frida，也没有可 spawn 的 Android 目标；本机只有 Windows 侧 APK 文件。
- 真值已由静态路线解出，动态路线只剩「运行时复核」价值。若将来有设备，hook 点：
  `BlackMarketManager.Initialization` 入口读 `[this+0xE0]/[this+0xE8]`（float[5,2]），
  或 `Awake` 后读 `iBasePercentage`（`[this+0xB8]`）。

## 5. 卡点与遗留

1. `bMSelection` 语义仍是推测（存档样本 0），未解。
2. `titleNameList` / `questNameList` / `tradeIconOption` 等文案数组是 private 无 SerializeField，
   值由 .ctor 逐条字符串赋值——可继续从 .ctor 常量池提取，本轮未做（不属汇率表缺口）。
3. 场景脚本 `scripts/scenes/market.gd` 里仍有「未导出 → 不可成交」的硬编码文案（约 396 行与
   `_refresh` 的 else 分支），真值接入后应改为显示数据来源；该文件不在本任务写权限内，需 lead 处理。
4. 世界地图/Hub 若展示黑市开放状态，应按 28/14 语义接线（`MarketSystem.availability` 已实现）。

## 6. 复现

```bash
python F:/sgfd8314/klo_remake/tmp/market/dump_market_tables.py
```

脚本只读 `raw/apk/lib/arm64-v8a/libil2cpp.so` 与
`raw/apk/assets/bin/Data/Managed/Metadata/global-metadata.dat`，输出两张表 + `iBasePercentage` + timing，
并对「列语义」与「iBasePercentage 指令」做硬断言。工程侧真值落在 `data/market.json`
（`tables.*` / `base_percentage` / `timing.*`，附 `_evidence` 证据链），
`MarketSystem.quote()` 已改为「付 = 列 0、得 = 列 1 + bonus」并启用成交。
