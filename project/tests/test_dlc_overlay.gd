extends SceneTree
## DLC-1《魔幻神罗》Overlay 测试（docs/dlc-magna-germania.md §6.2）
##   godot --headless --path <project> --script res://tests/test_dlc_overlay.gd
##
## 覆盖：
##   1) JSON 结构：_meta / world_state / electors / factions_override / league_overrides /
##      endgame_climax / hansa / relics / heroes，且与现有 data/*.json 的引用值逐项一致
##      （dungeon.json 的层 id·房间数·难度、market.json 的 5 档真值表）
##   2) 加载开关：ContentDB.load_dlc() 按 SaveSystem.data.dlc_enabled 判定生效；未知 id / 缺键 = 原版
##   3) 覆写生效：LeagueSystem.apply_dlc_overrides 换层名 / 对手名 / 排名表对手名，
##      且场次、晋级档位、league_award 与原版逐值一致（§4.1 保留原版数值）
##   4) 关闭不生效：dlc 为空 → 原样返回入参；原版 league.json 内容不被就地修改
##   5) 存档键：SaveSystem._default_data 带 dlc_enabled=""（新档默认原版）
##   6) 界面：DLC 开启时 league.tscn 显示 DLC 层名与代表名，关闭时显示原版层名与 OSMON

const LeagueSystem := preload("res://scripts/systems/league_system.gd")

const DLC_PATH := "res://data/dlc_magna_germania.json"
const LEAGUE_PATH := "res://data/league.json"
const DUNGEON_PATH := "res://data/dungeon.json"
const MARKET_PATH := "res://data/market.json"
const DLC_ID := "magna_germania"

## §2 七选帝侯顺序（三教会 + 四世俗）
const ELECTOR_IDS := ["bavaria", "brandenburg", "mainz", "cologne", "trier", "palatinate", "saxony"]
## §4.2 四层 DLC 显示名
const LEAGUE_ZH := {
	"village": "帝国骑士圈",
	"city": "自由市与修会",
	"capital": "帝国议会诸侯",
	"king": "七选帝侯角逐",
}

var dlc: Dictionary = {}
var league: Dictionary = {}
var dungeon: Dictionary = {}
var market: Dictionary = {}


func _initialize() -> void:
	dlc = _load(DLC_PATH)
	league = _load(LEAGUE_PATH)
	dungeon = _load(DUNGEON_PATH)
	market = _load(MARKET_PATH)
	assert(not dlc.is_empty(), "DLC 数据文件缺失：%s" % DLC_PATH)
	assert(not league.is_empty(), "league.json 缺失")
	assert(not dungeon.is_empty(), "dungeon.json 缺失")
	assert(not market.is_empty(), "market.json 缺失")
	_test_json_shape()
	_test_relics_match_dungeon()
	_test_hansa_match_market()
	_test_heroes()
	_test_overrides_values()
	_test_disabled_noop()
	# autoload 相关（存档键 / 加载开关 / 界面）走异步
	_run_async()


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ══════════════════════════════════════════════════════════════
# 1) JSON 结构
# ══════════════════════════════════════════════════════════════

func _test_json_shape() -> void:
	var meta: Dictionary = dlc.get("_meta", {})
	_eq(String(meta.get("dlc_id", "")), DLC_ID, "_meta.dlc_id")
	assert(not String(meta.get("title", "")).is_empty(), "_meta.title 不应为空")
	assert(not String(meta.get("version", "")).is_empty(), "_meta.version 不应为空")

	# ── world_state（§4.3 / §8.4） ──
	var ws: Dictionary = dlc.get("world_state", {})
	assert(not ws.is_empty(), "world_state 缺失")
	_eq(_num(ws.get("starting_year", 0)), "1617", "world_state.starting_year")
	_eq(_num(ws.get("imperial_tension_init", -1)), "0", "world_state.imperial_tension_init")
	var rng: Array = ws.get("imperial_tension_range", [])
	assert(rng.size() == 2, "imperial_tension_range 应为二元组")
	_eq(_num(rng[0]), "-100", "imperial_tension_range[0]")
	_eq(_num(rng[1]), "100", "imperial_tension_range[1]")
	_eq(String(ws.get("south_leader", "")), "bavaria", "world_state.south_leader")
	_eq(String(ws.get("north_leader", "")), "brandenburg", "world_state.north_leader")
	_eq(String(ws.get("climax", "")), "eve_of_civil_war", "world_state.climax")

	# ── electors：七席，字段齐全 ──
	var electors: Dictionary = dlc.get("electors", {})
	var ids: Array = []
	for key in electors.keys():
		if not String(key).begins_with("_"):
			ids.append(String(key))
	_eq(str(ids.size()), "7", "七选帝侯席位")
	for eid in ELECTOR_IDS:
		assert(ids.has(eid), "缺少选帝侯 %s" % eid)
	var seats: Array = []
	var slots: Array = []
	for eid in ELECTOR_IDS:
		var e: Dictionary = electors[eid]
		var tag := "electors.%s" % eid
		assert(not String(e.get("name_zh", "")).is_empty(), "%s.name_zh 不应为空" % tag)
		assert(not String(e.get("title", "")).is_empty(), "%s.title 不应为空" % tag)
		assert(e.has("capital_location_id"), "%s.capital_location_id 应存在（未定可为 null）" % tag)
		var rel := String(e.get("religion", ""))
		assert(rel in ["catholic", "protestant"], "%s.religion 应为 catholic/protestant，实际 %s" % [tag, rel])
		assert(not String(e.get("religion_zh", "")).is_empty(), "%s.religion_zh 不应为空" % tag)
		var bloc := String(e.get("bloc", ""))
		assert(bloc in ["south", "north"], "%s.bloc 应为 south/north，实际 %s" % [tag, bloc])
		var units: Array = e.get("signature_units", [])
		assert(units.size() >= 2, "%s.signature_units 应至少 2 个兵种倾向" % tag)
		assert(e.has("king_league_general_slot"), "%s.king_league_general_slot 应存在" % tag)
		assert(not String(e.get("champion_name", "")).is_empty(), "%s.champion_name 不应为空" % tag)
		var slot := int(e.get("king_league_general_slot", -1))
		assert(slot >= 0 and slot < 7, "%s.king_league_general_slot 应在 0..6，实际 %d" % [tag, slot])
		seats.append(int(e.get("seat", 0)))
		slots.append(slot)
	seats.sort()
	_eq(str(seats), str([1, 2, 3, 4, 5, 6, 7]), "七席 seat 应为 1..7")
	slots.sort()
	_eq(str(slots), str([0, 1, 2, 3, 4, 5, 6]), "七席 T3 出场序号应恰好 0..6（与 7 场一一对应）")
	# 南北票数：南 4（巴伐利亚 + 三教会）vs 北 3（勃兰登堡 + 普法尔茨 + 萨克森）（§2）
	var split: Dictionary = ws.get("elector_vote_split", {})
	_eq(_num(split.get("south", 0)), "4", "南票数")
	_eq(_num(split.get("north", 0)), "3", "北票数")
	var south := 0
	var north := 0
	for eid in ELECTOR_IDS:
		if String(electors[eid].get("bloc", "")) == "south":
			south += 1
		else:
			north += 1
	_eq(str(south), "4", "bloc=south 的选帝侯数")
	_eq(str(north), "3", "bloc=north 的选帝侯数")

	# ── factions_override：4 派系映射（§3） ──
	var fo: Dictionary = dlc.get("factions_override", {})
	for fid in ["royal", "golden", "blade", "shadow"]:
		assert(fo.has(fid), "factions_override 缺少 %s" % fid)
		var f: Dictionary = fo[fid]
		assert(not String(f.get("label", "")).is_empty(), "factions_override.%s.label" % fid)
		assert(not String(f.get("faction_name", "")).is_empty(), "factions_override.%s.faction_name" % fid)
		assert(String(f.get("bloc", "")) in ["south", "north"], "factions_override.%s.bloc" % fid)
		assert(f.has("tension_shift"), "factions_override.%s.tension_shift 应存在（未定可为 null）" % fid)
		assert(int(f.get("tension_direction", 0)) in [-1, 1], "factions_override.%s.tension_direction" % fid)
	_eq(String(fo["royal"].get("label", "")), "帝国国教", "royal → 帝国国教")
	_eq(String(fo["golden"].get("label", "")), "新教", "golden → 新教")
	_eq(String(fo["blade"].get("label", "")), "条顿", "blade → 条顿")
	_eq(String(fo["shadow"].get("label", "")), "医院", "shadow → 医院")
	_eq(String(fo["royal"].get("bloc", "")), "south", "国教在南方集团")
	_eq(String(fo["shadow"].get("bloc", "")), "south", "医院在南方集团")
	_eq(String(fo["golden"].get("bloc", "")), "north", "新教在北方集团")
	_eq(String(fo["blade"].get("bloc", "")), "north", "条顿在北方集团")

	# ── league_overrides：4 层显示名 + 对手（§4.2） ──
	var lo: Dictionary = dlc.get("league_overrides", {})
	for lid in ["village", "city", "capital", "king"]:
		assert(lo.has(lid), "league_overrides 缺少 %s" % lid)
		var o: Dictionary = lo[lid]
		_eq(String(o.get("display_name_zh", "")), String(LEAGUE_ZH[lid]), "league_overrides.%s.display_name_zh" % lid)
		assert(not String(o.get("display_name", "")).is_empty(), "league_overrides.%s.display_name" % lid)
		var opps: Array = o.get("opponents", [])
		_eq(str(opps.size()), str(int(league["leagues"][lid]["total_match"])),
			"%s 对手数应等于原版场次（每场一名对手）" % lid)
		for name in opps:
			assert(not String(name).is_empty(), "%s.opponents 不应有空名" % lid)

	# ── endgame_climax（§4.1 / §5.4） ──
	var ec: Dictionary = dlc.get("endgame_climax", {})
	assert(not ec.is_empty(), "endgame_climax 缺失")
	_eq(String(ec.get("final_dungeon_id", "")), "dungeon7", "endgame_climax.final_dungeon_id")
	_eq(String(ec.get("event", "")), "prague_defenestration", "endgame_climax.event")
	assert(not String(ec.get("title", "")).is_empty(), "endgame_climax.title 不应为空")
	_eq(String(ec.get("south_boss", "")), "bavaria", "endgame_climax.south_boss")
	_eq(String(ec.get("north_boss", "")), "brandenburg", "endgame_climax.north_boss")
	assert(ids.has(String(ec.get("south_boss", ""))), "最终 Boss 应是七选帝侯之一（南）")
	assert(ids.has(String(ec.get("north_boss", ""))), "最终 Boss 应是七选帝侯之一（北）")

	# ── hansa / relics / heroes 存在性 ──
	assert(not (dlc.get("hansa", {}) as Dictionary).is_empty(), "hansa 段缺失")
	_eq(str((dlc.get("relics", []) as Array).size()), "7", "七大遗迹")
	_eq(str((dlc.get("heroes", []) as Array).size()), "10", "帝国十杰")
	print("[TEST] dlc_overlay json_shape ok (_meta/world_state/electors 7/factions 4/league 4/endgame)")


## 七大遗迹必须能在 dungeon.json 找到对应层，且房间数 / 难度逐层一致。
func _test_relics_match_dungeon() -> void:
	var dg_ids: Array = dungeon.get("dungeon_ids", [])
	var dungeons: Dictionary = dungeon.get("dungeons", {})
	var relics: Array = dlc.get("relics", [])
	_eq(str(relics.size()), str(dg_ids.size()), "遗迹层数应等于 dungeon.json 层数")
	for i in dg_ids.size():
		var r: Dictionary = relics[i]
		var did := String(dg_ids[i])
		_eq(String(r.get("id", "")), did, "第 %d 层 id" % (i + 1))
		assert(dungeons.has(did), "dungeon.json 缺少 %s" % did)
		var dg: Dictionary = dungeons[did]
		_eq(str(int(r.get("rooms", 0))), str(int(dg.get("room_number", -1))),
			"%s rooms 应与 dungeon.json room_number 一致" % did)
		_eq(str(int(r.get("difficulty", 0))), str(int(dg.get("difficulty", -1))),
			"%s difficulty 应与 dungeon.json 一致" % did)
		assert(not String(r.get("guardian_zh", "")).is_empty(), "%s.guardian_zh 不应为空" % did)
		assert(not String(r.get("name_zh", "")).is_empty(), "%s.name_zh 不应为空" % did)
		assert(not String(r.get("era_zh", "")).is_empty(), "%s.era_zh 不应为空" % did)
		assert(r.has("gate_zh"), "%s.gate_zh 应存在" % did)
	_eq(String(relics[6].get("id", "")), String(ec_final_dungeon()), "终幕对应 D7")
	print("[TEST] dlc_overlay relics ok (7 层, 房间/难度与 dungeon.json 一致)")


func ec_final_dungeon() -> String:
	return String((dlc.get("endgame_climax", {}) as Dictionary).get("final_dungeon_id", ""))


## 汉萨 5 档必须与 market.json 真值表逐值一致（§5.5 声明 100% 对应）。
func _test_hansa_match_market() -> void:
	var hansa: Dictionary = dlc.get("hansa", {})
	var cities: Array = hansa.get("cities", [])
	_eq(str(cities.size()), "5", "五大自由市")
	_eq(_num(hansa.get("tier_count", 0)), "5", "hansa.tier_count")
	var tables: Dictionary = market.get("tables", {})
	var mfc: Array = tables.get("base_money_for_crystal", [])
	var cfm: Array = tables.get("base_crystal_for_money", [])
	assert(mfc.size() == 5 and cfm.size() == 5, "market.json 真值表应 5 档")
	var tiers: Array = []
	for i in 5:
		var c: Dictionary = cities[i]
		var tag := "hansa.cities[%d]" % i
		_eq(str(int(c.get("tier", -1))), str(i), "%s.tier" % tag)
		assert(not String(c.get("name_zh", "")).is_empty(), "%s.name_zh" % tag)
		assert(not String(c.get("goods_zh", "")).is_empty(), "%s.goods_zh" % tag)
		var g2c: Array = c.get("gold_for_crystal", [])
		var c2g: Array = c.get("crystal_for_gold", [])
		assert(g2c.size() == 2 and c2g.size() == 2, "%s 汇率应为二元组" % tag)
		var want_g2c: Array = mfc[i]
		var want_c2g: Array = cfm[i]
		_eq(str([int(g2c[0]), int(g2c[1])]), str([int(want_g2c[0]), int(want_g2c[1])]),
			"%s 金→圣晶 应与 market.json 真值表一致" % tag)
		_eq(str([int(c2g[0]), int(c2g[1])]), str([int(want_c2g[0]), int(want_c2g[1])]),
			"%s 圣晶→金 应与 market.json 真值表一致" % tag)
		tiers.append(int(c.get("tier", -1)))
	_eq(str(hansa.get("city_list", []).size()), "5", "hansa.city_list")
	var seasonal: Array = hansa.get("seasonal_markets", [])
	_eq(str(seasonal.size()), "4", "四季商站轮值市集")
	var cycle: Dictionary = hansa.get("seasonal_cycle", {})
	_eq(_num(cycle.get("cycle_days", 0)), "28", "市集周期 28 天")
	_eq(_num(cycle.get("open_days", 0)), "14", "市集开放 14 天")
	var rf: Dictionary = hansa.get("reputation_factions", {})
	assert(rf.has("GoldenScale") and rf.has("ShadowCorps"), "双阵营声望映射应存在")
	print("[TEST] dlc_overlay hansa ok (5 档与 market.json 真值表逐值一致)")


func _test_heroes() -> void:
	var heroes: Array = dlc.get("heroes", [])
	_eq(str(heroes.size()), "10", "帝国十杰")
	var ids: Array = []
	var track_a := 0
	var track_b := 0
	for h in heroes:
		var hero: Dictionary = h
		var hid := String(hero.get("id", ""))
		assert(not hid.is_empty(), "英雄 id 不应为空")
		assert(not ids.has(hid), "英雄 id 重复：%s" % hid)
		ids.append(hid)
		var tag := "heroes.%s" % hid
		assert(not String(hero.get("name_zh", "")).is_empty(), "%s.name_zh" % tag)
		assert(not String(hero.get("signature_class_zh", "")).is_empty(), "%s.signature_class_zh（独有职业）" % tag)
		var stats: Dictionary = hero.get("stats", {})
		for k in ["str", "agi", "int", "sta"]:
			assert(stats.has(k) and int(stats[k]) > 0, "%s.stats.%s 应为正数" % [tag, k])
		assert(not String(hero.get("passive_zh", "")).is_empty(), "%s.passive_zh（专属被动）" % tag)
		assert(not String(hero.get("recruit_zh", "")).is_empty(), "%s.recruit_zh（招募条件）" % tag)
		assert(int(hero.get("recruit_cost_gold", 0)) > 0, "%s.recruit_cost_gold" % tag)
		assert(not String(hero.get("faction_zh", "")).is_empty(), "%s.faction_zh" % tag)
		var track := String(hero.get("evolution_track", ""))
		assert(track in ["A", "B"], "%s.evolution_track 应为 A/B，实际 %s" % [tag, track])
		if track == "A":
			track_a += 1
		else:
			track_b += 1
	_eq(str(track_a), "5", "A 轨（T2 → 独有 T3）人数")
	_eq(str(track_b), "5", "B 轨（T3 → 独有 T3★）人数")
	# §5.7 的四维必须与设计稿逐个相符（抽查两名）
	var wallenstein: Dictionary = {}
	var jeanne: Dictionary = {}
	for h in heroes:
		if String(h.get("id", "")) == "wallenstein":
			wallenstein = h
		elif String(h.get("id", "")) == "jeanne":
			jeanne = h
	var ws_stats: Dictionary = wallenstein.get("stats", {})
	_eq(str([int(ws_stats.get("str", 0)), int(ws_stats.get("agi", 0)), int(ws_stats.get("int", 0)), int(ws_stats.get("sta", 0))]),
		str([34, 32, 56, 40]), "华伦斯坦四维")
	var j_stats: Dictionary = jeanne.get("stats", {})
	_eq(str([int(j_stats.get("str", 0)), int(j_stats.get("agi", 0)), int(j_stats.get("int", 0)), int(j_stats.get("sta", 0))]),
		str([57, 38, 40, 65]), "圣女让娜四维")
	print("[TEST] dlc_overlay heroes ok (10 杰 / A5+B5 轨 / 四维与 §5.7 一致)")


# ══════════════════════════════════════════════════════════════
# 3) 覆写生效（纯逻辑）
# ══════════════════════════════════════════════════════════════

func _test_overrides_values() -> void:
	var merged: Dictionary = LeagueSystem.apply_dlc_overrides(league, dlc)
	assert(not merged.is_empty(), "合并结果不应为空")
	assert(bool(merged.get("_dlc_overlay_applied", false)), "合并结果应带 _dlc_overlay_applied 标记")
	# 原版入参未被就地修改（只读合并）
	_eq(String(league["leagues"]["village"]["display_name_zh"]), "乡村", "原版 league.json 不应被就地修改")
	_eq(String(league["leagues"]["village"]["generals"][0]["name"]), "Osmon", "原版将军名不应被就地修改")
	assert(not league.has("_dlc_overlay_applied"), "原版数据不应被写入标记")

	for lid in ["village", "city", "capital", "king"]:
		var src: Dictionary = league["leagues"][lid]
		var dst: Dictionary = merged["leagues"][lid]
		_eq(String(dst["display_name_zh"]), String(LEAGUE_ZH[lid]), "%s 层 DLC 显示名" % lid)
		# 数值一律沿用原版（§4.1：3/5/5/7 场、晋级档位、奖励不变）
		_eq(str(int(dst["total_match"])), str(int(src["total_match"])), "%s total_match 不变" % lid)
		_eq(str(int(dst["min_ranking"])), str(int(src["min_ranking"])), "%s min_ranking 不变" % lid)
		_eq(JSON.stringify(dst["league_award"]), JSON.stringify(src["league_award"]), "%s league_award 不变" % lid)
		_eq(str(int(dst["days_to_first_match"])), str(int(src["days_to_first_match"])), "%s 首场间隔不变" % lid)
		# 对手名 = Overlay；standings.rivals 前 3 同步（排名表与对阵卡同源）
		var opps: Array = (dlc["league_overrides"][lid] as Dictionary).get("opponents", [])
		for i in opps.size():
			_eq(String(dst["generals"][i]["name"]), String(opps[i]), "%s 第 %d 场对手名" % [lid, i + 1])
		for j in mini(3, opps.size()):
			_eq(String(dst["standings"]["rivals"][j]["name"]), String(opps[j]), "%s 排名表第 %d 名对手名" % [lid, j + 1])
		# strength 等原字段保留（不编造数值）
		for i in opps.size():
			_eq(str(int(dst["generals"][i]["strength"])), str(int(src["generals"][i]["strength"])),
				"%s 第 %d 名对手 strength 沿用原版" % [lid, i + 1])

	# T3 = 七选帝侯代表，与 electors 的 champion_name / slot 一一对应
	var king: Dictionary = dlc["league_overrides"]["king"]
	var king_opps: Array = king["opponents"]
	_eq(str(king_opps.size()), "7", "T3 七选帝侯角逐应为 7 场")
	var slots: Dictionary = king.get("opponent_elector_slots", {})
	for eid in ELECTOR_IDS:
		var e: Dictionary = dlc["electors"][eid]
		var slot := int(e["king_league_general_slot"])
		_eq(String(king_opps[slot]), String(e["champion_name"]), "%s 的代表应落在 T3 第 %d 场" % [eid, slot + 1])
		_eq(String(slots.get(str(slot), "")), String(eid), "opponent_elector_slots[%d] 应为 %s" % [slot, eid])

	# league_names / general_name / opponent_names 的 DLC 参数（传原始 data + dlc 也能生效）
	var st: Dictionary = LeagueSystem.new_season(0, league)
	var names: Dictionary = LeagueSystem.league_names(st, league, dlc)
	_eq(String(names["name_zh"]), "帝国骑士圈", "league_names.name_zh（DLC）")
	_eq(String(names["name"]), "帝国骑士圈联赛", "league_names.name（DLC）")
	_eq(String(names["next_name"]), "自由市与修会联赛", "league_names.next_name（DLC）")
	_eq(LeagueSystem.general_name("village", 0, league, dlc), "铁手葛兹", "general_name（DLC）")
	_eq(str(LeagueSystem.opponent_names("village", league, dlc).size()), "3", "opponent_names 条数")
	# 关闭 DLC（不传 dlc）→ 原版名字
	var plain: Dictionary = LeagueSystem.league_names(st, league)
	_eq(String(plain["name_zh"]), "乡村", "league_names 不传 dlc 时应为原版")
	_eq(LeagueSystem.general_name("village", 0, league), "Osmon", "general_name 不传 dlc 时应为原版")

	# 合并后的排名表自洽：4 行，非玩家 3 行的名字都取自合并后的 generals（同一份名字源）
	var due := LeagueSystem.advance_day(st, merged, st.days_left)
	var st1: Dictionary = LeagueSystem.resolve_match(due, true, merged)["state"]
	assert(st1.current_match == 1)
	var rows: Array = LeagueSystem.standings(st1, merged)
	_eq(str(rows.size()), "4", "排名表 4 行")
	var expect_rivals: Array = []
	for i in 3:
		expect_rivals.append(String(merged["leagues"]["village"]["generals"][i]["name"]))
	var got_rivals: Array = []
	for row: Dictionary in rows:
		if not bool(row["is_player"]):
			got_rivals.append(String(row["name"]))
	got_rivals.sort()
	expect_rivals.sort()
	_eq(str(got_rivals), str(expect_rivals), "排名表对手名应与 generals 同源")
	print("[TEST] dlc_overlay overrides ok (层名/对手名/排名表同步, 场次与奖励不变)")


# ══════════════════════════════════════════════════════════════
# 4) 关闭不生效（纯逻辑）
# ══════════════════════════════════════════════════════════════

func _test_disabled_noop() -> void:
	# dlc 为空 → 原样返回同一份数据（引用相等，零拷贝零改动）
	var same: Dictionary = LeagueSystem.apply_dlc_overrides(league, {})
	assert(same == league, "DLC 关闭时 apply_dlc_overrides 应原样返回入参数据")
	assert(not same.has("_dlc_overlay_applied"), "关闭时不应加 Overlay 标记")
	# 没有 league_overrides 的 DLC 数据也不生效
	var empty_ov := {"_meta": {"dlc_id": DLC_ID}}
	var same2: Dictionary = LeagueSystem.apply_dlc_overrides(league, empty_ov)
	assert(same2 == league, "Overlay 无 league_overrides 时应原样返回")
	# 原版关键显示值仍是原版
	_eq(String(league["leagues"]["village"]["display_name_zh"]), "乡村", "village 原版层名")
	_eq(String(league["leagues"]["village"]["display_name"]), "Village League", "village 原版英文层名")
	_eq(String(league["leagues"]["king"]["display_name_zh"]), "国王", "king 原版层名")
	_eq(String(league["leagues"]["king"]["generals"][0]["name"]), "Hadrian", "king 原版将军名")
	_eq(str(LeagueSystem.opponent_names("king", league).size()), "7", "king 原版 7 名对手")
	print("[TEST] dlc_overlay disabled_noop ok (关闭时原样返回, 原版值不变)")


# ══════════════════════════════════════════════════════════════
# 5) 存档键 + 6) 加载开关 + 界面（异步，需 autoload）
# ══════════════════════════════════════════════════════════════

func _run_async() -> void:
	await process_frame
	await process_frame
	var ss = root.get_node_or_null("SaveSystem")
	var cdb = root.get_node_or_null("ContentDB")
	assert(ss != null, "SaveSystem autoload 缺失")
	assert(cdb != null, "ContentDB autoload 缺失")
	assert(cdb.has_method("load_dlc"), "ContentDB 应有 load_dlc()")
	assert(cdb.has_method("get_dlc"), "ContentDB 应有 get_dlc()")
	assert(cdb.has_method("get_dlc_raw"), "ContentDB 应有 get_dlc_raw()")
	assert(cdb.has_method("is_dlc_enabled"), "ContentDB 应有 is_dlc_enabled()")

	_test_save_key(ss)
	_test_loader_switch(ss, cdb)
	await _test_scene_overlay(ss, cdb)
	print("[TEST] dlc_overlay ALL PASS")
	quit()


func _test_save_key(ss: Node) -> void:
	var fresh: Dictionary = ss.new_game(0)
	assert(fresh.has("dlc_enabled"), "存档默认数据应带 dlc_enabled 键")
	_eq(String(fresh.get("dlc_enabled", "<missing>")), "", "dlc_enabled 默认应为空（原版）")
	assert(fresh.has("league") == false, "默认数据不应自带 league 状态（由联赛场景写入）")
	print("[TEST] dlc_overlay save_key ok (dlc_enabled=\"\" 默认原版)")


func _test_loader_switch(ss: Node, cdb: Node) -> void:
	# 原始文件无论是否启用都应可读（结构检查用）
	var raw: Dictionary = cdb.get_dlc_raw()
	_eq(String((raw.get("_meta", {}) as Dictionary).get("dlc_id", "")), DLC_ID, "get_dlc_raw()._meta.dlc_id")

	# 关闭：缺键 / 空串
	ss.data.erase("dlc_enabled")
	assert(not cdb.load_dlc(), "旧档缺 dlc_enabled 键时不应启用 DLC")
	assert(not cdb.is_dlc_enabled(), "is_dlc_enabled 应为 false")
	assert((cdb.get_dlc() as Dictionary).is_empty(), "关闭时 get_dlc() 应返回空字典")
	ss.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc(), "dlc_enabled 为空串时不应启用")

	# 开启
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc(), "dlc_enabled=magna_germania 时应启用")
	assert(cdb.is_dlc_enabled(), "is_dlc_enabled 应为 true")
	var view: Dictionary = cdb.get_dlc()
	assert(not view.is_empty(), "启用后 get_dlc() 不应为空")
	var lo: Dictionary = view.get("league_overrides", {})
	var lo_ids: Array = []
	for lid in lo.keys():
		if not String(lid).begins_with("_"):
			lo_ids.append(String(lid))
	_eq(str(lo_ids.size()), "4", "生效视图应有 4 层覆写")
	_eq(str(cdb.elector_ids()), str(ELECTOR_IDS), "生效视图的 elector_ids 应按 seat 排列")
	_eq(String(cdb.get_elector("bavaria").get("name_zh", "")), "马克西米利安一世", "get_elector(bavaria)")
	_eq(String(cdb.get_league_override("king").get("display_name_zh", "")), "七选帝侯角逐", "get_league_override(king)")
	_eq(String(cdb.get_faction_override("royal").get("label", "")), "帝国国教", "get_faction_override(royal)")
	assert((cdb.get_faction_override("royal") as Dictionary).has("id"), "生效视图的 factions 应带 id")
	assert((cdb.get_faction_override("nope") as Dictionary).is_empty(), "未知派系应返回空字典")
	assert((cdb.get_elector("nope") as Dictionary).is_empty(), "未知选帝侯应返回空字典")

	# 未知 DLC id 不生效（只认 _meta.dlc_id）
	ss.data["dlc_enabled"] = "unknown_dlc"
	assert(not cdb.load_dlc(), "未知 DLC id 不应启用")
	assert((cdb.get_dlc() as Dictionary).is_empty(), "未知 DLC id 时 get_dlc() 应为空")

	# 显式传参优先于存档（设置界面预览用）
	ss.data["dlc_enabled"] = ""
	assert(cdb.load_dlc(DLC_ID), "load_dlc(\"magna_germania\") 显式启用")
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc(), "回到按存档启用")
	print("[TEST] dlc_overlay loader_switch ok (开关/未知 id/显式传参)")


func _test_scene_overlay(ss: Node, cdb: Node) -> void:
	ss.data["league"] = {
		"league_id": "village", "league_index": 0, "current_match": 0, "total_match": 3,
		"win": 0, "loss": 0, "match_results": [], "days_left": 14, "finished": false,
	}
	# ── A. DLC 开启：层名 / 对手名都走 Overlay ──
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc())
	var inst: Node = await _spawn()
	_has(_label(inst, "WindowTitle"), "帝国骑士圈", "DLC 开启时窗口标题应显示 DLC 层名")
	_eq(_label(inst, "OpponentNameLabel"), "铁手葛兹", "DLC 开启时对手应为 T0 代表")
	var inst_data = inst.get("_data")
	assert(inst_data is Dictionary, "联赛场景应暴露 _data")
	assert(bool((inst_data as Dictionary).get("_dlc_overlay_applied", false)), "联赛场景数据应已合并 Overlay")
	inst.queue_free()
	await create_timer(0.15).timeout

	# ── B. DLC 关闭：层名 / 对手名回到原版 ──
	ss.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc())
	inst = await _spawn()
	_has(_label(inst, "WindowTitle"), "乡村联赛", "DLC 关闭时窗口标题应显示原版层名")
	_eq(_label(inst, "OpponentNameLabel"), "奥斯蒙", "DLC 关闭时对手应为原版奥斯蒙")
	var inst_data2 = inst.get("_data")
	assert(inst_data2 is Dictionary, "联赛场景应暴露 _data")
	assert(not (inst_data2 as Dictionary).has("_dlc_overlay_applied"), "DLC 关闭时不应合并 Overlay")
	inst.queue_free()
	await create_timer(0.15).timeout
	print("[TEST] dlc_overlay scene ok (开启显示 DLC 层名/代表, 关闭显示原版)")


func _spawn() -> Node:
	var packed = load("res://scenes/league.tscn")
	assert(packed != null, "league.tscn 加载失败")
	var inst = packed.instantiate()
	root.add_child(inst)
	await create_timer(0.3).timeout
	return inst


func _label(inst: Node, name: String) -> String:
	var n = inst.find_child(name, true, false)
	return String(n.text) if n != null else "<missing %s>" % name


func _eq(got: String, want: String, what: String) -> void:
	assert(got == want, "%s：期望 %s，实际 %s" % [what, want, got])


## JSON 解析出的数字在 Godot 里统一是 float（str(3.0) == "3.0"），数值断言统一走 int 化。
func _num(v: Variant) -> String:
	return str(int(v))


func _has(got: String, want: String, what: String) -> void:
	assert(got.contains(want), "%s：期望含 %s，实际 %s" % [what, want, got])
