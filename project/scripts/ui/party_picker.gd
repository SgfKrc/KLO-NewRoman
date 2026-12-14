extends RefCounted

const Party := preload("res://scripts/systems/party_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")


static func show_members(parent: Control, position: int = -1) -> void:
	if parent.has_node("DialogLayer"):
		return
	var available := Party.members(SaveSystem.data)
	var keys := Party.order(SaveSystem.data, available)
	var capacity := GameState.party_capacity()
	var title := "管理第 %d 位队员" % (position + 1) if position >= 0 else "选择队员"
	var frame := UI.dialog(parent, title, Rect2(182, 66, 916, 588))
	var overlay := frame.get_parent() as UI.Overlay
	var hint := "前 %d 位上阵，点击换位可以调整前后排或换上替补。" % capacity if position >= 0 else "选择要培养的队员。切换队员不会中断正在进行的训练。"
	UI.label(frame, hint, Vector2(28, 76), 860, 16, UI.MUTED)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(26, 116)
	scroll.size = Vector2(866, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	frame.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 7)
	scroll.add_child(list)
	for index in keys.size():
		var key: String = keys[index]
		var unit: Dictionary = available[key]
		var row := Panel.new()
		row.custom_minimum_size = Vector2(840, 68)
		var active := index < capacity
		var focus := index == position or (position < 0 and key == Party.selected(SaveSystem.data))
		row.add_theme_stylebox_override("panel", UI.surface(Color("#38274d") if active else Color("#251e36"), UI.GOLD_HI if focus else Color("#5c496e")))
		list.add_child(row)
		var slot := "上阵 %d" % (index + 1) if active else "替补 %d" % (index - capacity + 1)
		UI.label(row, slot, Vector2(14, 21), 66, 15, UI.GOLD_HI if active else UI.MUTED)
		UI.avatar(row, String(unit.get("base_class", unit.unit_id)), Rect2(86, 7, 54, 54))
		var name_label := UI.label(row, GameState.member_name(unit), Vector2(152, 9), 236, 18, UI.TEXT)
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.tooltip_text = name_label.text
		var training := "训练中" if unit.get("is_in_training", false) else "待命"
		UI.label(row, "%d 级  ·  %d 阶  ·  %s" % [unit.get("level", 1), unit.get("tier", 1), training], Vector2(152, 36), 235, 14, UI.MUTED)
		var stats: Dictionary = unit.get("stats", {})
		var values: PackedStringArray = []
		for field in Party.ATTRIBUTES:
			values.append(str(int(stats.get(Party.ATTRIBUTES[field], stats.get(field, 0)))))
		UI.label(row, "力    体    智    敏", Vector2(385, 10), 156, 14, UI.MUTED)
		UI.label(row, "  /  ".join(values), Vector2(385, 34), 158, 15, UI.TEXT)
		if position >= 0:
			var train := UI.royal_button(row, "训练", Rect2(534, 14, 88, 40), "royal", 16)
			train.name = "Train%d" % index
			train.pressed.connect(_select.bind(key, "training"))
			var promote := UI.royal_button(row, "进阶", Rect2(630, 14, 88, 40), "royal", 16)
			promote.name = "Promote%d" % index
			promote.pressed.connect(_select.bind(key, "classadv"))
			var swap := UI.royal_button(row, "当前位置" if focus else "换位", Rect2(726, 14, 100, 40), "primary", 16)
			swap.name = "Swap%d" % index
			swap.disabled = focus
			swap.pressed.connect(func() -> void:
				if Party.swap(SaveSystem.data, keys[position], key):
					SaveSystem.save_game()
					overlay.close()
					parent.call_deferred("_refresh_dashboard"))
		else:
			var pick := UI.royal_button(row, "当前队员" if focus else "选择", Rect2(670, 14, 156, 40), "primary", 16)
			pick.name = "Select%d" % index
			pick.disabled = focus
			pick.pressed.connect(_select.bind(key, parent.scene_file_path.get_file().get_basename()))
	var close := UI.royal_button(frame, "返回", Rect2(360, 514, 196, 48), "ghost", 18)
	close.pressed.connect(overlay.close)
	close.grab_focus()


static func _select(key: String, scene: String) -> void:
	SaveSystem.data.selected_member = key
	SaveSystem.save_game()
	GameState.goto_scene("res://scenes/%s.tscn" % scene)
