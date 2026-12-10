# 职业进阶界面重做（ClassAdv UI）

按 Ruffle 实拍 `tmp/shots/orig/ingame_class_advance.png`（700×480）重做独立界面。只动
`classadv.gd`、`classadv_system.gd`、`classadv.json`、`test_classadv.gd`；逻辑与存档格式未改。

## 一、实拍 → 重制

取样色（沿用）：标题条 `#8869AD`、页签选中 `#FFC300` / 未选 `#785F99`、网格外框 `#FF9900`、
内底 `#232323`、技能卡 `#3A3A3A`、右栏 `#523B6F`。

| 实拍 | 重制（1280×720） |
|---|---|
| 紫色标题条 + 右上 X | `TitleBar` 44px；`Close` = 返回大厅（Esc 同） |
| 5 页签：骑士/勇士/魔法师/弓箭手/盗贼 | `TAB_ORDER` 取实拍顺序；图标 `uui_classicons_small_*` 白色剪影，选中橙底白字 |
| 3×5 网格：列=等级，上行 A / 中行代价 / 下行 B | 左列 768×网格 460、外框 8px；列宽 153.6、卡 143.6×164、徽章 96×92 |
| 中行「−10」水晶（只当前可买列亮） | 金币图标 + `-{cost}`；已购→金棕「已购」，未解锁→暗 `◆` |
| 右栏整条链 +（付费） | `ChainPanel` 380×544 一级一行；当前金色「当前」，可进阶金色+代价，链外节点「未开放」 |

## 二、数据

新增 `display_chain.lines.knight` 6 段（knight/royal_knight/kurestal_knight/ucrusader/uhero/champion），
实拍名 骑士/圣堂武士/圣骑士/十字军/英雄/冠军 + `paid_note:"(付费)"`；id 全取自现有 `nodes`
（47 条权威链未改），前三级 `live=true`，后三级为展示节点（`_todo` 已注明）。

**价格**：实拍只有当前可买列印 −10。`§_-WE§.as` 的 `§_-7s§=[10,20,40,80,100,999999999]` 已复核，
保留 **10/20/40/80/100**，不按单张截图改成统一 −10。

**货币冲突**：实拍 −10 前是水晶图标，数据 `skill_currency=gold`、代码扣 gold；不改经济，
界面用金币图标，`not_invented` 记 TODO。

系统层新增 `line_root / on_chain / display_chain / chain_paid_note`；无实拍文案的 4 条线由
`advClasses[0]` 单线推导（魔法师→巫师→库雷斯塔少女），右栏底部标「推导链（无实拍）」。

## 三、截图与测试

`classadv_knight.png`（Lv1A+Lv2B 已选）、`classadv_after_advance.png`（进阶到圣骑士）、
`classadv_mage.png`（推导链）、`classadv_compare.png`（与原版并排）。
并排看：标题条/页签/橙框网格/右栏链的位置、配色、比例一致，列序、代价、链序列逐项对上。

`test_classadv.gd` 加场景用例：实例化场景 → 校验 5 页签 / 3×5 节点 / 6 链行，再走
「点链进阶 80→30 + 买 Lv3 950→910」，确认落 `SaveSystem.data` 与 `_line_save`。

## 四、差异与 TODO

1. 技能图标：原版是 SWF 矢量剪影（APK/SWF images 均未导出）→ 标题首字徽记 + 常显标题，标 TODO。
2. 卡片常显标题、链行加「当前/代价/未开放」注记，属可读性补充。
3. 底栏状态条、返回按钮、顶栏资源条（原版在 lobby 底栏与 HUD 里）。
4. 交互：点卡片买分支，点右栏金色节点进阶（原版入口实拍未暴露）。
5. 前置：原版＝战斗总部 Lv2；重制仍 Lv5 + 20/50 Kurestal。
6. 截图用 `APPDATA` 隔离目录，避免与并发会话争用存档。
