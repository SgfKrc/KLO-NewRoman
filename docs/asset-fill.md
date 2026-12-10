# 缺失素材补齐（主菜单/启动页/制作组页）

对应 `docs/menu-save.md` 遗留 1–3。素材只做**只读裁剪**：原版 Ruffle 截图 `tmp/shots/orig/`
与 APK 图集，未生成或修补任何像素。清单 `project/data/menu_intro_assets.json`；
脚本 `tmp/extract_menu_assets.py`。注：徽章在主菜单 `o4_town` 右上（`o1_menu` 无徽章）。

## 1. 产出 assets/intro/

| 文件 | 尺寸 | 来源 | rect | 抠色 | 置信 |
|---|---|---|---|---|---|
| `king_portrait.png` | 157×216 | o4_town 右侧王座 | 714,460,906,692 | 四边区域生长（step20，仅 V<0.90 且 S<0.40 算背景）+ 剔地面黄线 + 填洞 + 最大连通域 + alpha 1px 收缩 + 0.8px 羽化 | medium |
| `premium_badge.png` | 259×218 | o4_town 右上 | 652,228,928,458 | HSV 阈值（S>0.32 或 V>0.93 或 V<0.45）+ 最大连通域 + 填洞 + 羽化 | medium |
| `sponsor_077.png` | 138×34 | o1_menu 底栏 | 544,676,716,744 | 深紫底区域生长（step26，V<0.42，S<0.82）+ 填洞 + 羽化 | medium |
| `kurechii_logo_light.png` | 185×29 | o1_menu 底栏 | 282,680,500,744 | 深紫底区域生长（step34，V<0.45，S<0.92）+ 留 12 个最大连通域 + 羽化 | medium |
| `kurechii_logo.png` | 500×295 | InitAtlas | 0,90,520,392 | 四边泛洪白：外部白底透明、内部白保留 | high |

“区域生长”＝以裁剪框四边为种子、只在背景色域内扩散（逐邻像素差 ≤ step）。它靠**连通性**
而非颜色区分前景/背景，所以白披风阴影与浅紫王座厅相近也不会被抠穿。白字版优先于图集版：
制作组/启动页都是深紫底，图集版的深紫字不可读；`kurechii_logo.png` 留作浅色底备用。

## 2. 接入

| 场景 | 改动 |
|---|---|
| `main_menu.gd` | `_build_king()` 立绘 `(1064,358,198,272)`，z=1；`_build_brand()` 真徽章 `(861,100,297,250)` 替换同色面板，`077.com` 换真图 `(922,40,176,44)` |
| `credits.gd` | 删白色承载卡 `StudioCard`，`KurechiiLogo` 用抠色白字版（360×56，透明底落在紫底板） |
| `splash.gd` | studio 段去白卡、标识 320×50 居中；标题段底栏 180×28，与「赞助 077.com」并排 |

三处同一兜底：`load()` 失败退回旧占位并 `push_warning`。rect 按原版归一化换算
（截图 stage 1010×730 → 1280×720：x×1.2673、y×0.9863）。

## 3. 未导出（如实）

1. 国王立绘图集原件：`MainMenuAtlas` 与全部 725 张 textures 无对应 sprite，只能截图裁剪。
2. 徽章图集原件：`PremiumAtlas` 无此徽章。
3. 二者本质是截图像素：王冠上方有 1–2px 浅色残线，徽章外圈浅粉光晕有极淡残留。

## 4. 验证

截图 `tmp/shots/menu/22_menu_assets.png`、`23_credits_assets.png`、`24_splash_studio.png`、
`25_splash_title.png`；`bash tmp/run_tests.sh` → 32 个 headless 测试全过、0 失败。

## 5. 遗留

1. 立绘压住右侧两名骑士（原版该处是空王座厅）：坐标忠实原版，观感一般，更贴需换背景。
2. `kurechii_logo_light.png` 仅 185×29，放大超 2× 会糊；更清晰需从 SWF 矢量导出。
3. 徽章/立绘为静态位图；原版徽章有 1–2px 浮动动画，未做。
