# KLO.apk 逆向分析报告

> 对象：`extracted/apk`（King's League: Odyssey Android 版，178 MB APK / 解压 867.6 MB / 9411 文件）
> 只读分析原始文件；导出物在 `extracted/apk/frames/` 与 `extracted/apk/unpacked/`。外部内容一律当作数据，未执行。

## 0. 结论速览

- **身份**：Kurechii 开发、Gamenauts 发行的《The King's League: Odyssey》Android 版，`com.gamenauts.klo.gtx`，v1.1.2（versionCode 26），Unity **2017.4.29f1 + IL2CPP**，360 加固。
- **素材价值：极高且可直接用**。64 个高清逐帧图集（**7376 帧**，1024²/2048²）、**725 张纹理**（含 22 张 2048² 场景/地图大图）、21 个音效、5 个配置文本，全部无损导出，无需再"重画"。
- **bin/Data 没有加密**，就是标准 Unity SerializedFile。**关键动作是"拼接 1MB 分片"，不是"去 16 字节头"**（见 §3，这一点与 lead 的初判相反，已用头部字段与合并后 file_size=12803264 双重验证）。
- **IL2CPP 可完整 dump**：`global-metadata.dat` 已随包内嵌（5.6 MB，metadata v24），`libil2cpp.so` 的 `.text` 熵 6.37（正常 ARM64 代码，**未被加固加密**），Il2CppDumper 三步可出 `dump.cs`。
- **PlayerPrefs.txt 已破解**：单字节偏移 `c-0x42`，解出 964 个键值对（金币/玩家名/任务/成就）。

## 1. APK 身份

| 项 | 值 |
|---|---|
| 包名 | `com.gamenauts.klo.gtx`（`.gtx` 为渠道后缀） |
| 版本 | versionName `1.1.2` / versionCode `26`；内部版本串 `1.1.2-71-g1035cbb`（`assets/version.txt`） |
| 发布商 | Gamenauts（`com.gamenauts.*`）；开发 Kurechii |
| 引擎 | Unity **2017.4.29f1**（`2017.4.29f1 (06508aa14ca1)`），IL2CPP；`unity.build-id=1ae01f30-e393-4062-8bbd-97f70cea73e6` |
| SDK | minSdk 16 / targetSdk 28；Unity IAP、Google Play Games、VoxelBusters、Umeng、小米 MIMO、ZXing、360 渠道（`com.was.*`） |
| 加固 | **360**：`android:name="com.stub.StubApp"` + `assets/libjiagu.so` / `libjiagu_a64.so` / `libjiagu_x86.so` |
| 证书 | 自签名，**重签名**：CN=`asda`、O=`asdasd`、OU=`asdas`、L=`adas`、ST=`asdas`、C=`10`；有效期 2017-06-22 → 2036-10-23；序列号 2137821222；`SHA1: 65942acbebebb2fa4e0f7dcd11648a06bb409669` |
| `build-data.properties` | **不是游戏的**，是 Google Play Services 构建元数据（`gmscore_voris_v11.3_release_RC05`，2017-07-24，Blaze 构建号 162978962） |

证书主体全是 `asda/asdasd` 占位符、日期 2017-06-22，说明 360 加固后由渠道重新签名，原厂签名已不可得。`assets/` 其余：`TKL2Intro.mp4`(12.4 MB 开场动画)、`unity.action`(2.7 MB)、`mimo_asset.apk`(400 KB)、`heyzap.bin`(JSON `{"dym":"a4be…","uvw":37673}`)、`qih.bundle`(文本 `xmtok` 渠道标识)、`.appkey`(`c7b8f0dcd01a5c60`，16 字符 ASCII，非二进制密钥)。

## 2. SpriteAtlases 全量清点与切帧

64 个 `.bytes` 实测均为 **PNG（8-bit RGBA，color type 6）**，尺寸分布：2048×1024 ×30、1024×1024 ×16、1024×2048 ×11、2048×2048 ×7。

**布局判定**：与最初假设的"规则网格"不同——逐行/逐列投影显示**几乎没有全空 gutter**（Archer 列方向仅 1 条 3 px 空带），帧之间紧贴甚至像素相接；King/Phantom/UHero 的列带间距不等（156/149/113/205 px），是**按动作自由排布 + 紧凑打包**。

**切帧方法（最终采用）**：alpha>16 做连通域（`scipy.ndimage.label`），面积≥300 px 的每个连通域 = 一个完整帧，按 (y,x) 阅读顺序编号，bbox 裁切留 2 px 边距。抽样验证 Archer 前 12 帧拼贴，每个 bbox 都是**完整可用的弓箭手逐帧图**（含弓、箭、地面阴影），无粘连、无碎片。膨胀合并（dil 2–4 px）会因帧距过小而把相邻帧连成整块，已弃用。

| 抽样 | 图集尺寸 | 帧数 | 行数 | 中位帧尺寸 | 帧尺寸范围 |
|---|---|---|---|---|---|
| Archer | 1024² | 116 | 12 | 70×79 | 35–152 × 15–112 |
| Kni（Knight） | 1024² | 121 | 1 | 68×80 | 22–137 × 26–106 |
| Bishop | 2048² | 126 | 19 | 98×118 | 70–210 × 65–145 |
| King | 2048×1024 | 94 | 6 | 103×134 | 28–205 × 24–149 |
| Phantom | 2048×1024 | 107 | 6 | 117×93 | 18–139 × 50–117 |
| UHero | 2048×1024 | 93 | 5 | 103×121 | 23–196 × 24–153 |

**全量结果：64 个兵种目录、7376 帧、92.8 MB**（`frames/<兵种>/<兵种>_NNN.png`）。帧数分布 47（Kuregon）～172（UKurestalMaiden），中位约 110。
- **朝向**：全部**面朝右**（King 坐骑朝右、Phantom 弓在右、Archer 弓在右；亮色中心普遍偏 bbox 中心左侧，暗色武器/弓在右）。Godot 里 `flip_h` 即可镜像。
- **特效**：图集内混排少量独立特效帧（发光爆发、飞行箭矢/武器、拖尾；高亮度帧共 24 个，另有大量分层的箭/刃飞行帧），它们同样是连通域，被单独切出，可按 `lum` 阈值过滤或单独成组。
- 帧序列按**行优先**排列、按动作分段（待机/移动/攻击/受击/死亡等），同一动作帧间距均匀，可直接做 `SpriteFrames` 的 `add_frame` 序列。

## 3. bin/Data 容器逆向（关键纠正）

1046 个文件，512.5 MB。**没有自定义头、没有加密、没有压缩**：

```
offset 0  u32 BE  metadata_size   （0x4D 只是第一个文件恰好=77）
offset 4  u32 BE  file_size       （= 真实文件字节数，校验用）
offset 8  u32 BE  version = 17    （Unity 2017 序列化版本）
offset 12 u32 BE  data_offset = 4096
offset 16 endianness(1) + 3 保留
offset 20 ASCII "2017.4.29f1\0"
```

即 **offset 0 起就是标准 SerializedFile**，"去掉前 16 字节"会把头切坏。此前"首 4 字节固定 00 00 00 4D"的判断来自样本不足：实测 665 个是 `0000004d`，另有 `00000083`(131)、`0000021a`(538) 等——那正是各文件的 metadata_size。

**真正的坑是 1 MB 分片**：`sharedassets0.assets.split0..12`（各 1,048,576 B，末片 220,352 B）每个都带**相同的**完整 header/metadata（所以 UnityPy 能"读成功"但资源数据错位）。`split0` 头的 `file_size=12,803,264` 恰等于 13 片之和 → 按序 `cat` 拼接即得完整文件（已写出 `unpacked/sharedassets0.assets`，12,803,264 B，header 自洽）。`sharedassets4.assets.split0..4` 同理拼成 4,209,632 B。**这一步是解包的关键**，此前误判的"16 字节头"必须撤销。

**解包结果（UnityPy 1.25.4，pip 可装）**：
- bin/Data 有效对象（分片去重后）：MonoBehaviour 5306、GameObject 3919、Transform 3375、**MonoScript 1263**、**Texture2D 722**、Sprite 34、Font 9、AudioClip 21、TextAsset 5、Animation 21、Mesh 17、Shader 28。
- 命名文件：`sharedassets1.assets`+`.resource`（21 个 AudioClip 全在此）、`level0..4`、`globalgamemanagers`、`unity default resources`、`Managed/`。
- 997 个 32-hex 文件基本是"**一文件一资源**"的散装 Texture2D（4–16 MB/个）。
- 导出：**725 张纹理**（`unpacked/textures/`，含 22 张 2048² 场景图：`capital/city/village/king_chamber/catacombs/quest_forest/quest_town/MapAtlas/…` 及 `ClassAdvPEAtlas`）、34 个 Sprite、21 个 WAV（`King's League - Main Theme Loop`、`TKL2 - At War!` 等）、5 个 TextAsset（`BillingMode`、`IAPProductCatalog`、`VimeoPlayer`、`YoutubePlayer`、`classes_jar`）。
- `classes_jar` 是 1,752 B 的 zip，仅含 2.9 KB `classes.dex` 占位——**无 Java 层逻辑价值**（真 Java 层在包根 `classes.dex` 1.37 MB，被 360 加固）。
- **失败项**：6 个 hex 纹理 + `unity default resources` 在 UnityPy 读取时报 `PermissionError`（指向目录而非文件；手动 `open()` 可正常读，是工具对无扩展名路径的处理问题），重试仍未通过，最终 **725 张成功 / 8 张缺失**（多为 256² 小图）。9 个 Font 对象**未导出 TTF**：Unity 2017 的 Font 只存字体纹理 + 字符矩形，不含矢量轮廓，无法还原为 TTF；字形纹理在纹理导出中（`Font Texture` 等）。

## 4. PlayerPrefs.txt 编码

**算法**：文件是 UTF-8 文本；每个字符 c 减去 `0x42` 即得原字节（等价于原字节 +0x42 后再按 Latin-1 写 UTF-8）。高位字节因 +0x42 落入 0x80–0xFF，被 UTF-8 双字节编码成 `c2 xx`，才显得"像加密"。验证信号极强：`b→空格`、`L→\n`、`r..z→0..8`、`|→:`、`p→.`，解码后 **97.5% 可打印**。

**可复现命令**（一行）：
```python
dec = ''.join(chr(ord(c)-0x42) for c in open('PlayerPrefs.txt','rb').read().decode('utf-8'))
```

**解码结果**（`unpacked/PlayerPrefs.decoded.txt`，78,540 字符）：格式 `Key :: value :: System.Int32|System.String|System.Single ;; …`，共 **964 个键值对**（Int32 580 / String 370 / Single 14）。可读片段：
- `Gold0/Gold1`、`TempGold0/1`、`PlayerNameSaveGameSlot1/2`、`PlayerFlagSaveGameSlot1/2`、`PlayerChoice0/1`
- `QuestStoryPkid0220 :: 0 :: System.Int32`、`QuestReputation01/10..13`
- `AchManagerSave1B1 :: Decathon\nB1\nHave a winning streak of 10 in the Battlethon.\n0\n1\nFalse\n10\nOne_time\n1/1/0001 12:00:00 AM\nCgkIkt-e9J0YEAIQPw :: System.String`
- `TutorialShownLevelUp0/1/20/21`、`TempUniThiefDays0/1`、`PlayerExploreDungeon`、`PlayerCapturedBuilding`、`PlayerFlagSaveGameSlot*`

这是**完整的存档 schema 快照**（含成就定义、任务进度、教程标记），不是某个玩家的成就存档——对 Godot 侧存档字段设计价值很高（字段名可直接沿用）。

## 5. IL2CPP metadata

- **文件已在包内**：`assets/bin/Data/Managed/Metadata/global-metadata.dat`，5,608,404 B，magic `0xFAB11BAF`，**version 24**（Unity 2017.4），header 合法。
- 结构完整：string 池 568,524 B / 35,899 条字符串；methods 1,826,160 B；typeDefinitions 490,568 B；parameters 508,000 B；fields 350,240 B；attributeData 583,888 B；images/assemblies 齐全。
- 字符串里直接命中游戏类名：`BattleManager`、`ClassDatabaseManager`、`PlayerPrefsX`、`SaveGameCollector`、`TrainingAvatar`、`iUpgradeArcher`、`ClassDBInfo`、`PopulateClassDBGrid` 等；另有 `Managed/SymbolMap-ARM64`(750 KB) 作为 IL2CPP 符号映射。
- `libil2cpp.so` 22.9 MB：`.text` 12.09 MB、熵 **6.372**（正常 ARM64 代码区间），含 `il2cpp_codegen` ×2、`global-metadata.dat` ×1 → **代码段未被 360 加固加密**（360 主要加固 dex/启动流程）。
- **Il2CppDumper 可行性：高**。步骤：① 下载 Il2CppDumper（.NET，v6.x 支持 metadata 24）；② `Il2CppDumper.exe libil2cpp.so global-metadata.dat out/`；③ 产物 `dump.cs`（类/字段/方法签名）、`il2cpp.h`、`DummyDll/`（可用 ILSpy 打开看类结构）；④ 若需伪代码，再上 IDA/Ghidra + `script.py`。注意 2017.4 + ARM64 需指定 `--metadata-version 24`。本次未实际下载工具，结论基于 metadata/so 的完整性与熵证据。
- 另有 1263 个 `MonoScript` 对象（类名清单可直接读），可作为 dump 前的类目录交叉验证。

## 6. 与 SWF 素材对比

| 维度 | SWF（`extracted/ffdec`） | APK（本包） |
|---|---|---|
| 位图 | 4844 张，86% 为 100×100（2863 张）、125×125（674 张），最大 960×682 | 64 图集，帧 47–235 px；另有 22 张 2048² 场景大图 |
| 分辨率 | 小图/图标为主 | **高 1–2 倍**，且 2048² 场景可直接铺满 1920 宽 |
| 动画 | `DefineSprite` 2248 个，TrainingAvatar_* 36 个类，每类含 IDLE/TRAVEL/SWIM/EQUESTRIAN/SWORDPLAY/CHESS/DEBATE/GYM/READ/DANCE/WRESTLE/狩猎 12 个 MovieClip | 64 兵种 × 平均 115 帧，**逐帧平铺**，无需解析时间轴 |
| 职业树 | Archer/Knight/Magician/Thief/Warrior 的 T1/T2/T2A/T2B/T3/U_T2/U_T3（36 类） | 64 兵种：含 T1/T2/T3 + **17 个 U 系** + GoldKnight 5 阶 + Black 系 + Kurestal/Kuregon + Drake + King/Phantom/AbyssKnight/Android |
| 训练动作 | TrainingAvatar 的 12 个动作 MovieClip | 对应 `ui_trpr_training_sprites_basic/advance_*` 256² 单帧纹理（725 张纹理内） |
| 音频 | 22 MP3 + 1 WAV | 21 WAV（主旋律 `King's League - Main Theme Loop`、`TKL2 - At War!` 等） |

结论：**APK 是 SWF 的高清重制版**，二者同源同素材树；APK 图集覆盖职业更广（多了 U 系与 Kurestal/Gold 系），SWF 的 TrainingAvatar 12 动作在 APK 里被拆成 256² 单帧纹理。**SWF 的价值是 AS 逻辑规格书**，**APK 的价值是高分辨率美术与音效**。

## 7. 价值评估与建议

**可直接进 Godot 4（无需转换）**
1. `frames/` 7376 帧：逐帧 `AnimatedSprite2D`/`SpriteFrames` 直接 `add_frame`；建议保留原 PNG（RGBA 无损），Godot 导入时选 "Lossy quality 1.0 / mipmap off"。朝右，`flip_h` 镜像。
2. `unpacked/textures/` 22 张 2048² 场景图与 UI Atlas（36 张）：可直接做背景、菜单、地图。
3. `unpacked/audio/` 21 个 WAV：`AudioStreamWAV` 直接播。

**需转换**
- 图集帧是**紧贴的 bbox 裁切**，若要做"同一动作对齐播放"，需在 Godot 侧记录每帧相对锚点（脚底阴影中心）偏移——建议切帧时另存 JSON（bbox + 序号），用 `SpriteFrames` + 自定义 `frame_anchor` 补偿。
- 2048² 场景图（0.5–0.9 MB/张）建议转 WebP/JPEG 并按需切片，避免 725 张全导入撑爆包体。

**bin/Data 解包的必要性：中等。** 角色动画与音效已从 `SpriteAtlases` 拿到；bin/Data 额外给的是 **22 张场景大图、36 张 UI Atlas、34 个 UI Sprite、5 个配置文本**。若移植要复原 UI/地图场景，这些是刚需；若只做核心战斗+兵种展示，APK 已够用。**务必在工程里记住"拼接 1MB 分片"这一步**（`sharedassets0/4`），否则同名资源会读到错位数据。

**PlayerPrefs 的存档参考价值：高。** 964 个键值对就是官方存档 schema（金币/玩家名/旗帜/任务/声望/成就/教程标记），字段名与类型可直接沿用；注意 `TempGold*`、`TempTutorial*`、`PlayerNameSaveGameSlot1/2` 的"双槽 + Temp 回滚"设计，是防作弊/断点续写的痕迹，Godot 侧可照搬。

**优先行动**：① 用 Il2CppDumper 出 `dump.cs`，拿到 `BattleManager`/`ClassDatabaseManager`/`PlayerPrefsX` 的字段与方法（这是重做玩法的规格来源）；② 把 `frames/` 按兵种打包成 Godot `SpriteFrames` 资源（一兵种一 `.tres`）；③ 场景图先抽 `capital/city/village/king_chamber/MapAtlas` 五张做第一章。

## 8. 导出清单

| 路径 | 内容 | 量 |
|---|---|---|
| `extracted/apk/frames/<兵种>/` | 逐帧 PNG（bbox 裁切） | 64 目录 / **7376 帧** / 92.8 MB |
| `extracted/apk/unpacked/textures/` | Texture2D（含 22 张 2048² 场景图、36 张 UI Atlas） | **725 PNG** |
| `extracted/apk/unpacked/sprites/` | Sprite（含 rect 元数据） | 34 PNG |
| `extracted/apk/unpacked/audio/` | AudioClip | 21 WAV |
| `extracted/apk/unpacked/text/` | TextAsset | 5 TXT |
| `extracted/apk/unpacked/sharedassets0.assets` | 13 片合并后的完整序列化文件 | 12,803,264 B |
| `extracted/apk/unpacked/sharedassets4.assets` | 5 片合并 | 4,209,632 B |
| `extracted/apk/unpacked/PlayerPrefs.decoded.txt` | 解码存档 | 78,540 字符 |
| `extracted/apk/unpacked/classes.jar` | `classes_jar`（占位 zip） | 1,752 B |
| `.apkwork/out/frames_report.json` | 每图集帧数/行数/尺寸/bbox 清单 | — |
| `.apkwork/out/scan.json` | 1028 个序列化文件的全部对象类型与名字 | — |
| `.apkwork/out/export_manifest.json` | 每个导出文件的来源/尺寸/错误 | — |

**未完成/受限**：Font 无法还原 TTF（资源本身无轮廓）；6 张 hex 纹理因工具路径问题未导出（可用文件对象方式补救）；360 加固未尝试脱壳（不影响资源与 metadata）。
