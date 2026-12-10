class_name UpgradeFacilitySystem
extends RefCounted
## 升级设施（UpgradeFacility）—— 纯逻辑层，不依赖场景，可 headless 单测。
##
## 原版模型（不是 5 座职业建筑；那套是 UpgradeClass，存档键 UpgradeKnight 等）：
##   4 条设施线 × 4 级 = 16 项 UpgradeItem
##     ADMIN(0) / TRAINING(1) / BATTLE(2) / QUEST(3)
##   数值来源（全部可溯源，未导出的不补）：
##   - 费用：APK Lobby 场景里 UpgradeFacilityManager 的序列化数组，四条均为 [1500,3000,20000,50000] Gold；
##     `GetUpgradeCost` 反汇编（0x775014）→ `costs[currentCount + 1]`，count 从 -1 起。
##   - 上限：`Upgrade`（0x7764F8）→ count >= costs.Length 返回 false；满级成本哨兵 999999999。
##   - 存档：PlayerPrefs `UpgradeFacilitySave` = "c_admin,c_training,c_battle,c_quest"（实值 -1,-1,-1,-1）。
##   - 效果：stringliteral 的 16 条原文；常量 SIEGE_LOOT_IMPROVE_MULTIPLIER=1.2、SIEGE_COST_REDUCTION_MULTIPLIER=0.8、
##     MAX TP +3/+6、训练效果 ×2。未导出倍率（quest3 奖励、battle3 天数）保持 null。
##
## 状态 Dictionary（与存档键一一对应）：
##   { "admin": -1, "training": -1, "battle": -1, "quest": -1 }   # count = 已购级数 - 1
##   count = -1 未升级，count = 3 满级（4 级）
##
## 与现有系统的关系：只提供纯函数 + 聚合效果（max_tp_bonus / siege_loot_multiplier / ...），
## 由 day_loop / training / siege / quest 在接入口自行消费；本系统不写存档、不改全局状态。

const DATA_PATH := "res://data/upgrade_facility.json"

const CATEGORIES := ["admin", "training", "battle", "quest"]
const COUNT_MIN := -1
const DEFAULT_SENTINEL := 999999999

## 设施存档键：**唯一事实源**（与 PlayerPrefs `UpgradeFacilitySave` 对齐）。
## 历史遗留：`facilities`（招募界面 F1 调试键）与 `upgrade_facility_raw`（逗号串）只作**只读兼容**，
## 一旦写入就迁到 SAVE_KEY 并删除旧键 —— 不双写，避免出现两份互相不同步的事实源（A3）。
const SAVE_KEY := "upgrade_facility"
const LEGACY_SAVE_KEYS := ["facilities", "upgrade_facility_raw"]


## 读数据（缺文件返回空字典，调用方决定降级行为）。
static func load_data() -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("[UpgradeFacility] 数据缺失: %s" % DATA_PATH)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return parsed if parsed is Dictionary else {}


## 初始状态：四条线 count 都是 -1（对齐 PlayerPrefs 实值 -1,-1,-1,-1）。
static func new_state() -> Dictionary:
	var s := {}
	for c in CATEGORIES:
		s[c] = COUNT_MIN
	return s


static func category_of(data: Dictionary, cat_id: String) -> Dictionary:
	for c in data.get("categories", []):
		if String(c.get("id", "")) == cat_id:
			return c
	return {}


static func categories_of(data: Dictionary) -> Array:
	return data.get("categories", [])


## 显示等级（0..4）：count + 1；越界夹到 [0,4]。
static func level_of(state: Dictionary, cat_id: String) -> int:
	var count := int(state.get(cat_id, COUNT_MIN))
	var lvl := count + 1
	return clampi(lvl, 0, 4)


static func is_max(state: Dictionary, data: Dictionary, cat_id: String) -> bool:
	var c := category_of(data, cat_id)
	var costs: Array = c.get("costs", [])
	if costs.is_empty():
		return true
	return int(state.get(cat_id, COUNT_MIN)) >= costs.size() - 1


## 下一级费用；满级返回 -1（对应原版满级分支返回哨兵 999999999，这里用 -1 表示"不可购买"，
## 同时保留 raw_next_cost() 给出哨兵值以便与存档/反汇编对照）。
static func next_cost(state: Dictionary, data: Dictionary, cat_id: String) -> int:
	var c := category_of(data, cat_id)
	var costs: Array = c.get("costs", [])
	if costs.is_empty():
		return -1
	var count := int(state.get(cat_id, COUNT_MIN))
	var idx := count + 1
	if idx >= costs.size():
		return -1
	return int(costs[idx])


static func raw_next_cost(state: Dictionary, data: Dictionary, cat_id: String) -> int:
	var c := next_cost(state, data, cat_id)
	if c >= 0:
		return c
	return int(data.get("save", {}).get("level_sentinel", DEFAULT_SENTINEL))


## 该级对应的 item（1-based level）；越界返回空字典。
static func item_at(data: Dictionary, cat_id: String, level: int) -> Dictionary:
	var c := category_of(data, cat_id)
	var items: Array = c.get("items", [])
	for it in items:
		if int(it.get("level", 0)) == level:
			return it
	return {}


## 已解锁的最新一项（count 对应的等级），未升级返回空字典。
static func current_item(state: Dictionary, data: Dictionary, cat_id: String) -> Dictionary:
	var lvl := level_of(state, cat_id)
	if lvl <= 0:
		return {}
	return item_at(data, cat_id, lvl)


## 能否升级（只做规则判断，不扣钱）：ok / reason / cost。
static func can_upgrade(state: Dictionary, data: Dictionary, cat_id: String, gold: int) -> Dictionary:
	if not CATEGORIES.has(cat_id):
		return {"ok": false, "reason": "unknown_category"}
	var c := category_of(data, cat_id)
	if c.is_empty():
		return {"ok": false, "reason": "no_category_data"}
	if is_max(state, data, cat_id):
		return {"ok": false, "reason": "max_level", "level": level_of(state, cat_id)}
	var cost := next_cost(state, data, cat_id)
	if gold < cost:
		return {"ok": false, "reason": "not_enough_gold", "cost": cost, "gold": gold, "short": cost - gold}
	return {"ok": true, "reason": "", "cost": cost, "gold": gold,
		"next_level": level_of(state, cat_id) + 1}


## 升级：扣 Gold、count+1，返回新状态与解锁项。
## 原版 Upgrade() 本身不扣款（反汇编确认，扣费在 UI）；本重制把扣款收口到这里，语义等价。
static func upgrade(state: Dictionary, data: Dictionary, cat_id: String, gold: int) -> Dictionary:
	var chk := can_upgrade(state, data, cat_id, gold)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "state": state.duplicate(true), "gold": gold,
			"reason": String(chk.get("reason", "")), "check": chk}
	var s: Dictionary = state.duplicate(true)
	var cost := int(chk["cost"])
	s[cat_id] = int(s.get(cat_id, COUNT_MIN)) + 1
	var lvl := level_of(s, cat_id)
	return {
		"ok": true,
		"state": s,
		"gold": gold - cost,
		"cost": cost,
		"level": lvl,
		"item": current_item(s, data, cat_id),
		"category": category_of(data, cat_id),
		"achievement_check": true,   # 原版 Upgrade 末尾会调 CheckAchievementUnlock()
	}


## 已购级数（0..16），对应原版 GetUpgradesCount()（设施升级总数，EndGame 的 UPGRADES 项用它）。
static func upgraded_count(state: Dictionary) -> int:
	var n := 0
	for c in CATEGORIES:
		n += level_of(state, c)
	return n


## 至少升过 1 级的设施线条数（0..4），对应 GetUpgradedFacilitiesCount()。
static func upgraded_facilities_count(state: Dictionary) -> int:
	var n := 0
	for c in CATEGORIES:
		if level_of(state, c) > 0:
			n += 1
	return n


## 已满级的设施线数（4 条都满 = "Fully upgrade all Facilities." 成就条件）。
static func fully_upgraded_categories(state: Dictionary, data: Dictionary) -> int:
	var n := 0
	for c in CATEGORIES:
		if is_max(state, data, c):
			n += 1
	return n


## 某条线是否已解锁指定能力（kind 例如 "unlock_class_upgrades"）。
static func has_effect(state: Dictionary, data: Dictionary, kind: String) -> bool:
	for c in CATEGORIES:
		var lvl := level_of(state, c)
		for i in range(1, lvl + 1):
			var it := item_at(data, c, i)
			if String(it.get("effect", {}).get("kind", "")) == kind:
				return true
	return false


static func unlocked_recruit_places(state: Dictionary, data: Dictionary) -> Array:
	var places: Array = []
	for c in CATEGORIES:
		var lvl := level_of(state, c)
		for i in range(1, lvl + 1):
			var eff: Dictionary = item_at(data, c, i).get("effect", {})
			if String(eff.get("kind", "")) == "unlock_recruit_places":
				for p in eff.get("places", []):
					if not places.has(String(p)):
						places.append(String(p))
	return places


static func unlocked_quest_factions(state: Dictionary, data: Dictionary) -> Array:
	var out: Array = []
	for c in CATEGORIES:
		var lvl := level_of(state, c)
		for i in range(1, lvl + 1):
			var eff: Dictionary = item_at(data, c, i).get("effect", {})
			if String(eff.get("kind", "")) == "unlock_quest_faction":
				var f := String(eff.get("faction", ""))
				if not f.is_empty() and not out.has(f):
					out.append(f)
	return out


## 聚合效果：给 day_loop / training / siege / quest 直接消费。
## 未解锁的项返回中性值（0 / 1.0 / false / null），不返回猜测值。
static func effects(state: Dictionary, data: Dictionary) -> Dictionary:
	var max_tp_bonus := 0
	var out := {
		"max_tp_bonus": 0,
		"territory_income_bonus_pct": 0,
		"territory_crystal_multiplier": 1.0,
		"training_effectiveness_multiplier": 1.0,
		"siege_loot_multiplier": 1.0,
		"siege_cost_multiplier": 1.0,
		"siege_days_multiplier": 1.0,
		"siege_days_multiplier_known": false,
		"quest_reward_multiplier": 1.0,
		"quest_reward_multiplier_known": false,
		"quest_reputation_multiplier": 1.0,
		"unlock_advanced_training": false,
		"unlock_class_upgrades": false,
		"unlock_final_class_advancements": false,
		"recruit_places": [],
		"quest_factions": [],
	}
	for c in CATEGORIES:
		var lvl := level_of(state, c)
		for i in range(1, lvl + 1):
			var eff: Dictionary = item_at(data, c, i).get("effect", {})
			match String(eff.get("kind", "")):
				"max_tp_bonus":
					# 原版 GetMaxTP(0x5B1A98) 两次 IncreaseMaxTP(+3、+6) 是累加（gap-fill 反汇编确认）
					max_tp_bonus += int(eff.get("value", 0))
					out["max_tp_bonus"] = max_tp_bonus
				"territory_income_bonus_pct":
					out["territory_income_bonus_pct"] = int(eff.get("value", 0))
				"territory_crystal_multiplier":
					out["territory_crystal_multiplier"] = float(eff.get("value", 1.0))
				"training_effectiveness_multiplier":
					out["training_effectiveness_multiplier"] = float(eff.get("value", 1.0))
				"siege_loot_multiplier":
					out["siege_loot_multiplier"] = float(eff.get("value", 1.0))
				"siege_cost_reduction":
					out["siege_cost_multiplier"] = float(eff.get("cost_multiplier", 1.0))
					if eff.get("days_multiplier") != null:
						out["siege_days_multiplier"] = float(eff["days_multiplier"])
						out["siege_days_multiplier_known"] = true
				"quest_reward_multiplier":
					if eff.get("value") != null:
						out["quest_reward_multiplier"] = float(eff["value"])
						out["quest_reward_multiplier_known"] = true
				"quest_reputation_multiplier":
					out["quest_reputation_multiplier"] = float(eff.get("value", 1.0))
				"unlock_advanced_training":
					out["unlock_advanced_training"] = true
				"unlock_class_upgrades":
					out["unlock_class_upgrades"] = true
				"unlock_final_class_advancements":
					out["unlock_final_class_advancements"] = true
	out["recruit_places"] = unlocked_recruit_places(state, data)
	out["quest_factions"] = unlocked_quest_factions(state, data)
	return out


## 应用效果到经济数值：只做乘法/加法，不发明基数。
static func apply_siege_loot(amount: int, state: Dictionary, data: Dictionary) -> int:
	var e := effects(state, data)
	return int(round(float(amount) * float(e["siege_loot_multiplier"])))


static func apply_siege_cost(amount: int, state: Dictionary, data: Dictionary) -> int:
	var e := effects(state, data)
	return int(round(float(amount) * float(e["siege_cost_multiplier"])))


static func apply_quest_reward(amount: int, state: Dictionary, data: Dictionary) -> Dictionary:
	var e := effects(state, data)
	var mult := float(e["quest_reward_multiplier"])
	return {
		"amount": int(round(float(amount) * mult)),
		"multiplier": mult,
		"multiplier_known": bool(e["quest_reward_multiplier_known"]),
	}


static func apply_quest_reputation(amount: int, state: Dictionary, data: Dictionary) -> int:
	var e := effects(state, data)
	return int(round(float(amount) * float(e["quest_reputation_multiplier"])))


## 训练效果倍率（training1..4 的 ×2）。
static func training_multiplier(state: Dictionary, data: Dictionary) -> float:
	return float(effects(state, data)["training_effectiveness_multiplier"])


## 训练 XP 应用训练效果倍率（TRAINING_4 的 ×2；只放大效果，不减消耗）。
static func apply_training_xp(amount: int, state: Dictionary, data: Dictionary) -> int:
	return maxi(0, int(round(float(amount) * maxf(0.0, training_multiplier(state, data)))))


## 训练点上限加成（MAX TP；配合 day_loop 的"每月刷新 TP"使用）。
static func max_tp_bonus(state: Dictionary, data: Dictionary) -> int:
	return int(effects(state, data)["max_tp_bonus"])


## 从存档字典一步取效果（day_loop / training / league 的统一消费入口，免重复读键）。
static func effects_from_save(save: Dictionary, data: Dictionary = {}) -> Dictionary:
	var d: Dictionary = data if not data.is_empty() else load_data()
	return effects(state_from_save(save), d)


# ── 存档序列化（对齐 PlayerPrefs 格式 "c,c,c,c"）──────────────
static func serialize(state: Dictionary) -> String:
	var parts: Array[String] = []
	for c in CATEGORIES:
		parts.append(str(int(state.get(c, COUNT_MIN))))
	return ",".join(parts)


static func parse(text: String) -> Dictionary:
	var s := new_state()
	var parts := text.split(",")
	for i in mini(parts.size(), CATEGORIES.size()):
		var v := parts[i].strip_edges()
		if v.is_valid_int():
			s[CATEGORIES[i]] = clampi(v.to_int(), COUNT_MIN, 3)
	return s


# ── 存档读写：所有场景/系统统一走这里（A3 单一事实源）────────────────
## 从任意存档字典读设施状态。
## 读取顺序：SAVE_KEY（Dictionary 或逗号串）→ 旧键（facilities / upgrade_facility_raw，只读兼容）
## → 全未升级。outsiders（招募界面、终局统计）必须调本函数，不要再直接 get("facilities")。
static func state_from_save(save: Dictionary) -> Dictionary:
	var raw = save.get(SAVE_KEY, null)
	if raw is Dictionary:
		return _normalize(raw)
	if raw is String and not String(raw).is_empty():
		return parse(String(raw))
	for key: String in LEGACY_SAVE_KEYS:
		var legacy = save.get(key, null)
		if legacy is Dictionary:
			return _normalize(legacy)
		if legacy is String and not String(legacy).is_empty():
			return parse(String(legacy))
	return new_state()


## 写存档：只写 SAVE_KEY，并清掉旧键（迁移即完成）。调用方随后自行 save_game()。
static func write_to_save(save: Dictionary, state: Dictionary) -> void:
	save[SAVE_KEY] = _normalize(state)
	for key: String in LEGACY_SAVE_KEYS:
		save.erase(key)


## 把任意输入夹成规范状态（4 条线，count ∈ [-1,3]）。
static func _normalize(raw: Dictionary) -> Dictionary:
	var s := new_state()
	for c in CATEGORIES:
		s[c] = clampi(int(raw.get(c, COUNT_MIN)), COUNT_MIN, 3)
	return s


# ── UI 语义（对齐 SWF §_-3-§.returnUpgradeDetails 与 §_-0u§.§_-Xb§）──────
## 原版设施页每格三态（4 行 × 4 格，逐格用这个判断）：
##   upgraded 已达成（格位 < 当前等级，紫底亮图标）
##   idle     当前可购买的那一档（格位 == 当前等级 + 1，白框、按钮可点）
##   locked   尚未解锁（更高档位，暗框、不可点）
## 与原版 §_-Xb§ 的对应：j=0..3 为格位索引，FacLevel 为已购级数；
##   j < FacLevel → upgraded，j == FacLevel → idle，j > FacLevel → locked。
const TIER_UPGRADED := "upgraded"
const TIER_IDLE := "idle"
const TIER_LOCKED := "locked"

static func tier_state(state: Dictionary, cat_id: String, tier: int) -> String:
	var lvl := level_of(state, cat_id)
	if tier <= lvl:
		return TIER_UPGRADED
	if tier == lvl + 1:
		return TIER_IDLE
	return TIER_LOCKED


## 右栏详情（对齐原版 returnUpgradeDetails 的四元组：设施名 / 等级名 / 描述 / 费用）。
## 返回 {cat, tier, state, title_zh, title_en, desc_zh, desc_en, cost, purchasable, item}。
## cost 语义与原版一致：可购买时 = 该档价格，其余为 -1（原版用 0=已达成 / 1=未解锁 两个哨兵，
## 这里用 -1 表示"不可购买"，并由 purchasable 区分，等价且不会与真实价格 0 混淆）。
static func tier_details(state: Dictionary, data: Dictionary, cat_id: String, tier: int) -> Dictionary:
	var st := tier_state(state, cat_id, tier)
	var it := item_at(data, cat_id, tier)
	var cost := -1
	if st == TIER_IDLE:
		cost = next_cost(state, data, cat_id)
	return {
		"cat": cat_id,
		"tier": tier,
		"state": st,
		"title_zh": String(it.get("title_zh", "")),
		"title_en": String(it.get("title_en", "")),
		"desc_zh": String(it.get("description_zh", "")),
		"desc_en": String(it.get("description_en", "")),
		"icon_sprite": String(it.get("icon_sprite", "")),
		"cost": cost,
		"purchasable": st == TIER_IDLE and cost >= 0,
		"item": it,
	}


## 「可进行升级」条数（对齐原版 calcAvailableFacUpgrade）：未满级且金币够的设施线条数。
static func available_upgrade_count(state: Dictionary, data: Dictionary, gold: int) -> int:
	var n := 0
	for c in CATEGORIES:
		if is_max(state, data, c):
			continue
		if gold >= next_cost(state, data, c):
			n += 1
	return n


## 原版 UI 短名（行标签：主管 / 训练 / 战斗 / 任务）；data.ui.row_labels 缺失时回退 name_zh。
static func row_label(data: Dictionary, cat_id: String) -> String:
	var labels: Dictionary = data.get("ui", {}).get("row_labels", {})
	var v := String(labels.get(cat_id, ""))
	if not v.is_empty():
		return v
	return String(category_of(data, cat_id).get("name_zh", cat_id))


## 右栏面板标题（SWF 原版名：行政办公室 / 训练设施 / 战斗总部 / 任务总汇）。
static func panel_title(data: Dictionary, cat_id: String) -> String:
	var titles: Dictionary = data.get("ui", {}).get("panel_titles", {})
	var v := String(titles.get(cat_id, ""))
	if not v.is_empty():
		return v
	return String(category_of(data, cat_id).get("name_zh", cat_id))


## 行标签图名（AtlasUpgradeFacility 的 ui_upgfac_upgpanel_*）；缺失返回 ""。
static func row_sprite(data: Dictionary, cat_id: String) -> String:
	var sprites: Dictionary = data.get("ui", {}).get("row_sprites", {})
	return String(sprites.get(cat_id, ""))


## 一次性摘要（场景/调试用）。
static func summary(state: Dictionary, data: Dictionary) -> String:
	var parts: Array[String] = []
	for c in CATEGORIES:
		var cat := category_of(data, c)
		var lvl := level_of(state, c)
		var nc := next_cost(state, data, c)
		var cost_txt := "MAX" if nc < 0 else str(nc)
		parts.append("%s %d/4 (%s)" % [String(cat.get("name_zh", c)), lvl, cost_txt])
	return " | ".join(parts)
