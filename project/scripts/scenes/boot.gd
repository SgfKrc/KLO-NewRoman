extends Node
## 启动场景：初始化内容库与存档，切到启动页。
## 所有全局初始化都在这里收口，避免 autoload 之间互相依赖启动顺序。
##
## 流程（B3，原版 标题页 → 主菜单 → 存档槽 → 难度 → 开场漫画）：
##   boot → splash（Kurechii 淡入 + 开始奥德赛）→ main_menu → 槽位/难度 → comic → Hub

## 测试钩子：false 时只做初始化不切场景（headless 测试用）
var navigate := true


func _ready() -> void:
	print("[Boot] KLO Remake 启动")
	ContentDB.load_all()
	SaveSystem.load_game()   # 内部会把旧单档 savegame.json 迁移到 slot 0
	if not navigate:
		return
	GameState.goto_splash()
