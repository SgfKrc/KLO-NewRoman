# 主菜单 / 3 存档槽 / 开场漫画 / 启动页 / 制作组页

对应审计 `docs/restore-audit.md` P1 的 B2（主菜单布局/赞助/版权/音量）、B3（启动流程+3 槽+漫画）、C2（主行动橙）。
证据：`tmp/shots/orig/o1_menu`（启动页）、`o4_town`（主菜单）、`o8_b`（3 槽）、`o9_b`（难度）、`o10_c`（漫画）；本轮截图 `tmp/shots/menu/`。

## 1. 改动

| 文件 | 内容 |
|---|---|
| `save_system.gd` | 3 槽 `user://savegame_<n>.json`；`new_game/load_game/save_game/delete_slot/slot_summary/latest_slot/has_slot`；旧单档迁移；v1→v2 |
| `game_state.gd` | 枚举尾部追加 `SPLASH/COMIC/CREDITS` + `goto_splash/goto_comic/goto_credits` |
| `main_menu.gd` | 按 o4_town 重排 + 槽位面板（3 卡 → 难度 → 开始） |
| `splash.gd`/`comic.gd`/`credits.gd` + 三个 `.tscn` | 启动页 / 开场漫画 / 制作组页 |
| `boot.gd` | boot → splash |
| `klo_ui.gd` | `style_button("action")`（橙 #FEBD00）、`pic/tiled/plate_button/icon_button/set_icon/modal_mask`、图集常量、`COPYRIGHT_LINE` |
| `tests/test_menu_save.gd` | 新增 127 项断言 |

流程：`boot → splash → main_menu`；新游戏 `开始游戏 → 槽位（新建/覆盖）→ 难度 → 落盘 → comic → Hub`；`继续游戏` 读最近槽；`制作组` → credits。

## 2. 存档

- 原子写（`.tmp` → rename，旧档留 `.bak`）；旧单档 `user://savegame.json` 首次加载迁到槽 0，旧文件留作备份，槽 0 已存在则不覆盖（幂等）。
- `_version` 1→2 补默认字段 + `_slot`/`_saved_at`（浮点秒，同秒写多槽也能排序出「最近槽」）。
- 兼容：`has_save()` 无参 = 任一槽有档；`load_game()/save_game()` 无参沿用旧语义（读/写当前槽），**各系统既有调用不用改签名**。
- 槽卡：空槽=原版 `slot_new`「新游戏」；有档=`slot_save`+「存档 N · 第 X 天」+「覆盖」；点有档卡=继续该档。

## 3. 素材（只读裁切，未改原图）

| 元素 | 来源 |
|---|---|
| 背景/logo/START GAME/CREDITS/NEW GAME/存档卡/音量/社交 | `MainMenuAtlas`（rect 取 `data/ui_sprites.json`，APK 序列化直读） |
| 紫色噪点底纹 | `MainMenuPointAtlas.purple_noise_tile` |
| Kurechii 标识 | `InitAtlas` 连通域实测 `(0,94,516,301)` |
| 制作组 logo/社交/底板 | `CreditAtlas` / `CreditPointAtlas` |
| 漫画 12 帧 | `raw/apk/assets/TKL2Intro.mp4`（1280×720/80s）抽帧 → `assets/intro/comic_01..12.jpg` |
| 版权行 | 原版截图逐字：`COPYRIGHT© 2013 KURECHII STUDIO. ALL RIGHTS RESERVED.` |

## 4. 配色：与审计的一处证据冲突

审计 B2 称「橙色主行动（o4_town 实据）」。实测像素：**o4_town 的「开始游戏」是紫底金边 `rgb(125,100,156)`**；`#FEBD00` 出现在 **o1_menu 的「开始奥德赛」**。
按任务要求主行动做成橙（主菜单开始、难度步开始奥德赛、选中难度卡），次级保持紫。要按 o4_town 回退：把 `main_menu.gd` 里 `"action"` 改成 `"royal"`。
原版 START GAME 贴图自带英文，压在中文下会重叠，故主行动用橙底按钮；`plate_button` 只用于纯贴图点击区（存档卡）。

## 5. 测试

- `tests/test_menu_save.gd`：**127 项全绿**。覆盖 3 槽路径/独立读写/当前槽/最近槽/摘要、旧单档迁移（含幂等）、v1→v2、删槽、槽位动作（new/continue）、`begin_new_game` 不落盘、`confirm_new_game` 落盘到选中槽、四场景节点结构、漫画 12 页翻页与边界、启动页两段切换、版权原文。
- 原有 27 个测试**仍全绿**（`test_battle_wire` 依赖 `Difficulty2`/`StartButton`，名字保留）。全仓 31 个测试 0 失败。
- 截图验证（`tmp/klo_shot_scene.ps1`）：01 菜单、03 槽位、05 难度、07 漫画、10 启动页、11 制作组、12 全链路到 Hub、17 boot→启动页→菜单、20 继续游戏→Hub。

## 6. 遗留

1. **国王立绘**（o4_town 右侧王座）APK 图集无对应 sprite，未做。
2. **PREMIUM CONTENT 徽章 / 077.com logo** 未导出 → 同色面板+原文文字近似（注释已标）。
3. **Kurechii 标识**带不透明白底，未抠色，以白卡呈现。
4. 漫画用原版动画抽帧（英文旁白是原版烧录字幕），SWF 无中文脚本可抄；中文旁白须另译，未擅自添加。
5. 音量：`audio_bus.gd` 只有 Master 总线（不在本任务所有权内），主菜单运行时补开 `Music`/`SFX` 并把现有播放器接过去；若 AudioBus 后续重建播放器需在它内部接总线。
6. 原版「更多游戏/玩国王联赛一代」是外链，未做；难度卡未用 o9_b 头盔图标（未在图集定位到）。
