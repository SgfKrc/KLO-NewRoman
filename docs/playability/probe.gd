extends SceneTree

const League = preload("res://scripts/systems/league_system.gd")
const Ending = preload("res://scripts/systems/end_game_system.gd")
const Days = preload("res://scripts/systems/day_loop_system.gd")
const Quests = preload("res://scripts/systems/quest_system.gd")
const Battle = preload("res://scripts/systems/battle_system.gd")
const Recruit = preload("res://scripts/systems/recruitment_system.gd")
const Dungeon = preload("res://scripts/systems/dungeon_system.gd")
const Siege = preload("res://scripts/systems/siege_system.gd")
const Ach = preload("res://scripts/systems/achievement_system.gd")
var saves
var game
var db
var leagues


func _initialize():
	_run()


func report(tag, value):
	print("PROBE ", tag, " ", JSON.stringify(value))


func data(name):
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/" + name + ".json"))


func _run():
	await process_frame
	saves = root.get_node("SaveSystem")
	game = root.get_node("GameState")
	db = root.get_node("ContentDB")
	var sandbox = OS.get_environment("KLO_AUDIT_DIR").replace("\\", "/").simplify_path()
	var directory = OS.get_user_data_dir().replace("\\", "/").simplify_path()
	var args = OS.get_cmdline_user_args()
	if sandbox.is_empty() or not sandbox.get_base_dir().get_file().begins_with("playability-") \
			or not directory.begins_with(sandbox + "/") or saves.has_save() \
			or args.size() != 1 or args[0] != sandbox.get_file() or not has_method(args[0]):
		push_error("Use docs/playability/run.py with an empty isolated directory")
		quit(1)
		return
	var mode = args[0]
	if mode not in ["opening", "actual", "actual_dlc", "actual_hard", "actual_hard_dlc", "actual_insane", "actual_insane_dlc",
			"league_back", "ranks", "growth", "plans",
			"quests", "arena", "economy", "territory", "bosses", "saved", "replay", "balance", "random_teams"]:
		quit(1)
		return
	if mode != "opening":
		db.load_all()
		saves.new_game(0)
	leagues = data("league")
	seed(1214)
	await call(mode)
	var audio = root.get_node("AudioBus")
	audio.stop_bgm()
	for player in audio.get_children():
		player.stop()
	if current_scene:
		current_scene.queue_free()
	await create_timer(0.25).timeout
	report("end", mode)
	quit()


func tap(key):
	await process_frame
	await process_frame
	var control = current_scene.find_child(key, true, false)
	if not control or not control.is_visible_in_tree() or control.disabled:
		report("not available", [key, current_scene.name])
		return
	var event = InputEventMouseButton.new()
	event.position = control.get_global_rect().get_center()
	if key == "BattleButton":
		report("button", [str(event.position), str(control.get_path()), control.text])
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	for frame in 4:
		await process_frame
	report("tap", [key, current_scene.name if current_scene else "..."])


func escape():
	var event = InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)
	for frame in 4:
		await process_frame


func scene(key):
	game.goto_scene("res://scenes/" + key + ".tscn")
	await scene_changed
	await process_frame


func status():
	return [saves.data.day, saves.data.gold, saves.data.kurestal, saves.data.get("tp"), saves.data.get("difficulty")]


func battle_return():
	await process_frame
	await process_frame
	for frame in 2100:
		if current_scene.has_node("ResultBoard"):
			break
		await process_frame
	report("combat", [game.last_battle_result.get("note"), status()])
	await tap("Continue")


func opening():
	change_scene_to_file("res://scenes/boot.tscn")
	for frame in 300:
		await process_frame
	for key in ["SplashStart", "StartButton", "Slot0", "BeginButton", "SkipButton"]:
		await tap(key)
	report("opened", [status(), current_scene.has_node("Guide"), game.ally_units()])
	await escape()
	await tap("Nav_quest")
	for frame in 5:
		await process_frame
	current_scene._on_accept("royal_02")
	for day in int(current_scene._state.active.royal_02.days_left):
		for frame in 4:
			await process_frame
		current_scene._on_advance("royal_02")
	for frame in 8:
		await process_frame
	await tap("BattleButton")
	if current_scene.name == "Quest":
		await tap("Dismiss")
		await tap("BattleButton")
	await battle_return()
	await scene("market")
	current_scene._on_direction(1)
	current_scene._on_option(0)
	current_scene._on_trade()
	report("trade", status())
	await scene("recruitment")
	current_scene._on_place("urban")
	current_scene._on_start()
	for day in 5:
		current_scene._on_day()
	report("candidate", [status(), current_scene._selected, current_scene._candidate_stats])
	current_scene._on_recruit()
	report("recruited", [status(), saves.data.recruitment_roster[0].salary, game.ally_units()[0].unit_id])
	var allies = game.ally_units()
	await scene("training")
	current_scene._on_select_type(1)
	current_scene._on_train()
	for day in 3:
		current_scene._on_day()
	report("training", [status(), saves.data.player_unit, allies == game.ally_units()])
	await scene("league")
	for bout in 3:
		report("league_before", [status(), current_scene._state.days_left])
		await next_fight()
	current_scene._on_primary()
	report("season", [status(), saves.data.league])


func record(source, meta, win):
	if source == "league":
		var league = game._league_state(leagues)
		saves.data.league = League.advance_day(league, leagues, league.days_left)
	game.battle_context = {"source": source, "meta": meta}
	return game.apply_battle_result(win)


func ranks():
	for level in 4:
		var fresh = League.new_season(level, leagues)
		var mismatches = [0, 0, 0]
		var examples = []
		for mask in (1 << fresh.total_match):
			var reference = fresh
			saves.data.league = fresh
			for index in fresh.total_match:
				var won = bool(mask & (1 << index))
				reference = League.resolve_match(League.advance_day(reference, leagues, reference.days_left), won, leagues).state
				saves.data.league = game._league_state(leagues)
				saves.data.league = League.resolve_match(League.advance_day(saves.data.league, leagues, saves.data.league.days_left), won, leagues).state
			var real = saves.data.league
			var expected_rank = League.player_rank(reference, leagues)
			var actual_rank = League.player_rank(real, leagues)
			if reference.match_results != real.match_results:
				mismatches[0] += 1
			if expected_rank != actual_rank:
				mismatches[1] += 1
				if League.finish_season(reference, expected_rank, leagues).promoted != League.finish_season(real, actual_rank, leagues).promoted:
					mismatches[2] += 1
					if examples.size() < 2:
						saves.data.league = fresh
						for mark in reference.match_results:
							record("league", {}, mark == "win")
						examples.append([reference.match_results, expected_rank, saves.data.league.match_results, League.player_rank(saves.data.league, leagues)])
		report(fresh.league_id, [mismatches, examples])


func trigger(dlc):
	var definitions = Ending.load_data()
	var snapshot = Ending.build_snapshot({"league": saves.data.league}, definitions)
	return Ending.should_trigger(snapshot, definitions, Ending.dlc_requirements(dlc)).ok


func plans():
	for qid in data("quests").quests:
		var ctx = game.build_battle_context("quest", {"qid": qid, "seed": 1214})
		if ctx.enemy_plan.size() < 3 or ctx.enemies.size() == 0:
			report("bad_plan", [qid, ctx.enemy_plan, ctx.enemies.size()])


func quests():
	var book = data("quests")
	var state = Quests.new_state()
	report("available", Quests.available_quests(state, book).size())
	saves.data.upgrade_facility = {"quest": 1}
	var effects = Days.facility_effects(saves.data)
	for stage in 5:
		var ready = Quests.available_quests(state, book, "", null, effects)
		if ready.is_empty():
			break
		for quest in ready:
			state = Quests.accept_quest(state, quest.id, book, 1, effects).state
		report("accepted", state.active.size())
		saves.data.quests = Quests.to_save(Quests.advance_day(state, 90))
		for quest in ready:
			var result = record("quest", {"qid": quest.id}, true)
			if "失败" in result.note:
				report("quest_failed", result.note)
		state = game._quest_state()
	await scene("quest")
	var quests_done = saves.data.quests
	report("completed", [quests_done.completed_quests.size(), quests_done.reputation, Ending.quest_rep_points(saves.data), quests_done.total_story, book.story_totals, Ending.achievement_counts(saves.data), status()])
	await scene("market")
	report("market", current_scene._state)
	saves.new_game(0)
	await scene("dungeon")
	for did in current_scene._data.dungeons:
		current_scene._select(did)
		current_scene._on_unlock()
		report(did, [Dungeon.reputation_ok(current_scene._data, did, {"royal": 0, "golden": 0, "shadow": 0, "blade": 0}), Dungeon.is_available(current_scene._state, did, current_scene._data)])


func arena():
	for won in [true, true, false]:
		report("arena", record("battlethon", {}, won).note)
	await scene("battlethon")
	report("lost", [status(), current_scene._state, current_scene._primary.text])
	await tap("BattleButton")
	report("reentered", [status(), current_scene._state])
	record("battlethon", {}, true)
	await scene("game_hub")
	Days.advance(30, {"save": saves.data})
	await scene("battlethon")
	report("month", [status(), current_scene._state])


func economy():
	saves.data.dlc_enabled = "magna_germania"
	await scene("world_map")
	current_scene._on_liberate("village_02")
	report("land", [status(), saves.data.locations, saves.data.get("imperial_tension")])
	Days.advance(30, {"save": saves.data})
	report("month", [status(), saves.data.calendar])
	await scene("training")
	current_scene._on_select_type(6)
	current_scene._on_train()
	report("advanced", [status(), current_scene._current_plan(), saves.data.player_unit])
	Days.advance(810, {"save": saves.data})
	report("later", [status(), saves.data.calendar])
	saves.data.gold = 5000
	await scene("recruitment")
	current_scene._on_place("urban")
	current_scene._on_start()
	for day in 5:
		current_scene._on_day()
	report("late recruits", [status(), current_scene._state.candidates.map(
		func(candidate): return [candidate.class_key, candidate.level]), Recruit.level_for(3, 1812, 7)])


func batch(team, source, params, count, maker):
	var wins = 0
	for number in count:
		params.seed = number + 1
		params.allies = team
		var ctx = game.build_battle_context(source, params)
		if run_fight(ctx, maker):
			wins += 1
	return wins


func run_fight(ctx, maker):
	var allies = []
	var enemies = []
	for index in ctx.allies.size():
		var entry = ctx.allies[index]
		allies.append(maker._make_unit(entry, 0, 480.0 - 90.0 * index, "ally_%s_%d" % [entry.unit_id, index]))
	for index in ctx.enemies.size():
		var entry = ctx.enemies[index]
		enemies.append(maker._make_unit(entry, 1, 800.0 + 90.0 * index, "enemy_%s_%d" % [entry.unit_id, index]))
	var engine = Battle.create(allies, enemies, ctx.seed)
	engine.bounds = Vector2(60.0, 1220.0)
	engine.projectile_speed = 900.0
	engine.max_time = ctx.max_time
	engine.run_to_end()
	return engine.winner == 0


func squad(classes):
	saves.data.player_unit = {}
	saves.data.party_slots = 5
	var rng = RandomNumberGenerator.new()
	rng.seed = 1214
	saves.data.recruitment_roster = []
	for code in classes:
		var state = Recruit.new_state()
		state.candidates = [Recruit._make_candidate(0, code, Recruit.level_for(code), rng)]
		saves.data.recruitment_roster.append(Recruit.recruit(state, 0, 0, 5, rng, 100000).unit)
	return game.ally_units()


func balance():
	var maker = load("res://scripts/scenes/battle.gd").new()
	var teams = [[], [3, 3, 10], [3, 3, 10, 10, 10], [3, 0, 8, 10, 15], [10, 10, 10, 10, 10], [8, 8, 8, 8, 8]]
	var count = 40
	for classes in teams:
		var team = squad(classes)
		if classes == [3, 3, 10]:
			for level in [1, 3]:
				if level == 3:
					for unit in saves.data.recruitment_roster:
						unit.merge({"training_type": 1, "is_in_training": true, "training_days_total": 6, "days_trained": 0, "xp": 0}, true)
						unit.stats = {"strength": unit.stats.str, "stamina": unit.stats.sta, "intelligence": unit.stats.int, "agility": unit.stats.agi}
					Days.advance(6, {"save": saves.data})
				var results = []
				for enemies in [3, 4, 5]:
					results.append(batch(game.ally_units(), "league", {"league_id": "village", "match_no": 1, "difficulty": 0, "enemy_units": enemies}, count, maker))
				report("first match", [level, results])
		report("squad", team.map(func(unit): return [unit.unit_id, unit.level, unit.four]))
		for difficulty in 3:
			var rates = [batch(team, "quest", {"qid": "royal_02", "difficulty": difficulty}, count, maker)]
			for lid in leagues.league_ids:
				rates.append(batch(team, "league", {"league_id": lid, "match_no": 1, "difficulty": difficulty}, count, maker))
			report("wins", [difficulty, rates])
	maker.free()


func actual():
	await play(false)


func actual_dlc():
	await play(true)


func actual_hard():
	await play(false, 1)


func actual_hard_dlc():
	await play(true, 1)


func actual_insane():
	await play(false, 2)


func actual_insane_dlc():
	await play(true, 2)


func next_fight():
	while not current_scene._state.finished and current_scene._state.days_left > 0:
		current_scene._on_primary()
		await tap("Accept")
	current_scene._on_primary()
	await scene_changed
	while not current_scene.has_node("ResultBoard"):
		await process_frame
	var won = game.last_battle_result.win
	current_scene.get_node("ResultBoard/Continue").pressed.emit()
	await scene_changed
	if current_scene._page == "result":
		current_scene._on_primary()
		current_scene._on_primary()
	return won


func prepare_rematch():
	var before = status()
	await scene("upgrade_facility")
	current_scene._open_facility_page()
	current_scene._on_upgrade("battle")
	current_scene._on_upgrade("battle")
	for position in [1, 2]:
		await scene("game_hub")
		current_scene.get_node("PartyBar/PartySlots/Slot%d/SlotAction" % position).pressed.emit()
		await tap("Promote%d" % (position - 1))
		var choices = "ABABA" if position == 1 else "ABBAB"
		for index in choices.length():
			current_scene._on_skill(index, choices[index])
	report("rematch", [before, status(), saves.data.get("classadv")])
	await scene("league")


func play(dlc, difficulty = 0):
	game.goto_menu()
	await scene_changed
	await tap("StartButton")
	if dlc:
		await tap("DlcToggle")
	await tap("Slot0")
	if difficulty > 0:
		await tap("Difficulty%d" % difficulty)
	await tap("BeginButton")
	await tap("SkipButton")
	if game.difficulty_index() != difficulty or db.is_dlc_enabled() != dlc:
		report("blocked", "wrong starting mode")
		return
	await escape()
	current_scene.find_child("Nav_settings", true, false).pressed.emit()
	current_scene.get_node("DialogLayer/Dialog/Speed3").pressed.emit()
	await escape()
	report("start", [status(), saves.data.dlc_enabled])
	await scene("market")
	current_scene._on_direction(1)
	current_scene._on_option(4)
	current_scene._on_trade()
	await scene("game_hub")
	current_scene._unlock()
	current_scene._unlock()
	await scene("recruitment")
	current_scene._rng.seed = 1214
	for search in 2:
		current_scene._on_place("urban")
		current_scene._on_start()
		for day in 5:
			current_scene._on_day()
		for index in (3 if search == 0 else 1):
			current_scene._on_slot(0)
			current_scene._on_recruit()
	await scene("game_hub")
	await process_frame
	current_scene.get_node("PartyBar/PartySlots/Slot1/SlotAction").pressed.emit()
	await tap("Swap1")
	report("hired", [status(), game.ally_units().map(func(unit): return unit.unit_id)])
	for season in 12:
		for course in (3 if season == 0 else 1):
			for index in 5:
				await scene("game_hub")
				current_scene.get_node("PartyBar/PartySlots/Slot%d/SlotAction" % (index + 1)).pressed.emit()
				await tap("Train%d" % index)
				if not current_scene.has_method("_on_train"):
					report("training unavailable", current_scene.name)
					return
				current_scene._on_select_type(1)
				current_scene._on_train()
			await scene("game_hub")
			current_scene._advance(7)
			while saves.data.tp < 15:
				current_scene._advance(7)
		await scene("league")
		var results = ""
		for bout in current_scene._state.total_match:
			results += "W" if await next_fight() else "L"
		current_scene._on_primary()
		var league = current_scene._state
		report("season", [league.league_id, results, league.last_rank, league.next_league_id, status(), game.ally_units().map(func(unit):return unit.level)])
		if league.league_id == "king" and league.last_rank == 1:
			if dlc:
				for attempt in 6:
					if attempt == 1:
						await prepare_rematch()
					var won = await next_fight()
					report("climax", [won, current_scene._show_endgame_entry(), saves.data.get("climax")])
					if won:
						break
				if not current_scene._show_endgame_entry():
					report("blocked", "climax not won after six attempts")
					return
			await tap("EndGameButton")
			if current_scene.name != "EndGame":
				report("blocked", current_scene.name)
				return
			report("displayed", [current_scene._labels.rank.text, current_scene._labels.score.text, current_scene._labels.duration.text])
			if dlc:
				await tap("DlcBtn_continue")
			else:
				current_scene._on_finish()
				await scene_changed
			await tap("ContinueButton")
			await scene("league")
			report("resume", [current_scene._show_endgame_entry(), saves.data.end_game.score, saves.data.end_game.rating])
			await tap("BattleButton")
			report("endless", [current_scene.name, saves.data.league.current_match, saves.data.league.finished])
			return
		current_scene._on_primary()
	report("blocked", "season limit")


func saved():
	saves.data.day = 6
	saves.save_game()
	saves.data.day = 7
	saves.save_game()
	OS.delay_msec(20)
	saves.new_game(1)
	saves.data.day = 42
	saves.save_game()
	saves.current_slot = 0
	saves.load_game()
	await scene("main_menu")
	report("before audio", [saves.current_slot, saves.latest_slot()])
	await tap("BgmButton")
	report("after audio", [saves.current_slot, saves.latest_slot()])
	await tap("ContinueButton")
	report("continue", [saves.current_slot, saves.data.day])
	var path = saves.slot_path(0)
	report("backup", [FileAccess.file_exists(path + ".bak"), saves.slot_summary(0)])
	var stream = FileAccess.open(path, FileAccess.WRITE)
	stream.store_string("{}")
	stream.close()
	report("bad slot", [saves.has_slot(0), saves.slot_summary(0), saves.load_game(0), saves.data.day, FileAccess.file_exists(path + ".bak")])
	report("restored", [saves.restore_backup(0), saves.load_game(0), saves.data.day])


func growth():
	await scene("market")
	current_scene._on_direction(1)
	current_scene._on_option(4)
	current_scene._on_trade()
	await scene("training")
	current_scene._on_select_type(1)
	current_scene._on_train()
	for day in 6:
		current_scene._on_day()
	var before = game.ally_units()
	report("trainer", [status(), saves.data.player_unit, before[0].four])
	await scene("classadv")
	current_scene._on_skill(0, "A")
	report("skill locked", [status(), before == game.ally_units()])
	await scene("upgrade_facility")
	current_scene._open_facility_page()
	current_scene._on_upgrade("battle")
	current_scene._on_upgrade("battle")
	await scene("classadv")
	current_scene._on_skill(0, "A")
	report("skill", [status(), saves.data.get("classadv"), before == game.ally_units(), Ending.upgraded_class_count(saves.data)])
	await scene("recruitment")
	current_scene._rng.seed = 1214
	current_scene._on_place("urban")
	current_scene._on_start()
	for day in 5:
		current_scene._on_day()
	current_scene._on_recruit()
	report("after hire", [status(), game.ally_units()[0].unit_id, game.ally_units()[0].level, saves.data.player_unit.level])
	var roster = game.ally_units()
	await scene("training")
	current_scene._on_select_type(1)
	current_scene._on_train()
	for day in 6:
		current_scene._on_day()
	report("after training", [status(), saves.data.player_unit, roster == game.ally_units()])
	await scene("classdb")
	report("classdb", current_scene._unlocked.keys().filter(func(key): return current_scene._unlocked[key]))
	await full_party()


func full_party():
	saves.new_game(1)
	await scene("market")
	current_scene._on_direction(1)
	current_scene._on_option(4)
	current_scene._on_trade()
	await scene("game_hub")
	current_scene._unlock()
	current_scene._unlock()
	await scene("recruitment")
	current_scene._rng.seed = 1214
	for search in 2:
		current_scene._on_place("urban")
		current_scene._on_start()
		for day in 5:
			current_scene._on_day()
		for candidate in 3:
			current_scene._on_slot(0)
			current_scene._on_recruit()
		if search == 0:
			for day in 7:
				current_scene._on_day()
	var before = game.ally_units()
	report("sixth hire", [status(), current_scene._labels.status.text, before.map(func(unit): return unit.unit_id)])
	await scene("training")
	for course in 3:
		current_scene._on_select_type(1)
		current_scene._on_train()
		for day in 6:
			current_scene._on_day()
	for frame in 3:
		await process_frame
	var branches = current_scene._info.get("advClasses", [])
	report("can promote", [status(), saves.data.player_unit.level, branches])
	for button in current_scene._promote_box.get_children():
		if button.is_visible_in_tree() and not button.disabled:
			await tap(button.name)
			break
	report("promotion", [status(), saves.data.player_unit.unit_id, saves.data.player_unit.tier, before == game.ally_units()])
	await scene("league")
	var results = []
	for bout in 3:
		results.append(await next_fight())
	current_scene._on_primary()
	report("first season with full party", [status(), results, saves.data.league.last_rank])


func territory():
	saves.data.dlc_enabled = "magna_germania"
	saves.data.gold = 100000
	saves.data.upgrade_facility = {"admin": 3, "training": 3, "quest": 3, "battle": 3}
	var base = int(data("quests").quests.royal_02.rep_points)
	var points = Days.apply_quest_reputation(base, saves.data)
	var state = Quests.accept_quest(Quests.new_state(), "royal_02", data("quests"), 1).state
	saves.data.quests = Quests.to_save(Quests.advance_day(state, 10))
	var result = record("quest", {"qid": "royal_02"}, true)
	report("quest bonus", [base, points, result.rewards, db.tension()])
	var team = squad([3, 3, 10])
	var pid = "village_02"
	var geo = data("locations")
	var siege = data("siege")
	var rates = Siege.monthly_yield(pid, siege, geo)
	var point = Siege.new_point_state()
	point.state = "AVAILABLE"
	saves.data.siege_points = {pid:point}
	var snapshot = saves.data.duplicate(true)
	await scene("siege")
	var cost = Siege.siege_cost(team, 0, siege)
	var wallet = saves.data.gold
	current_scene._on_siege(pid, true)
	report("siege", [cost, Days.apply_siege_cost(cost, saves.data), wallet - saves.data.gold, current_scene._player_units(), saves.data.siege_points[pid]])
	for day in 3:
		current_scene._on_day()
	var capture = record("siege", {"pid": pid}, true)
	await scene("game_hub")
	await scene("siege")
	report("capture", [rates, capture.note, status(), db.tension(), Ending.achievement_counts(saves.data), saves.data.locations.get(pid)])
	Days.advance(28, {"save": saves.data})
	report("month", status())
	saves.data = snapshot
	await scene("world_map")
	current_scene._on_liberate(pid)
	report("map", [status(), db.tension(), saves.data.locations.get(pid)])


func bosses():
	saves.data.dlc_enabled = "magna_germania"
	saves.data.league = League.new_season(3, leagues)
	var last = []
	for bloc in ["south", "north"]:
		db.record_bloc_tension(null, bloc, 20 if last.is_empty() else 40)
		for bout in 7:
			record("league", {}, true)
		game.last_battle_result = {}
		await scene("league")
		current_scene._on_primary()
		var ctx = current_scene._build_climax_context(current_scene.climax_boss())
		report("boss", [db.tension(), ctx.label, ctx.meta.climax_boss, last == ctx.enemies, ctx.enemies.map(func(enemy): return enemy.unit_id)])
		last = ctx.enemies
		saves.data.league = League.new_season(3, leagues)
		saves.data.erase("climax")
		await scene("game_hub")
	await scene("dungeon")
	current_scene._select("dungeon7")
	current_scene._on_unlock()
	report("d7 lock", [current_scene._status.text, Dungeon.is_available(current_scene._state, "dungeon7", current_scene._data)])
	saves.data.climax_won = true
	current_scene._on_unlock()
	var rooms = current_scene._data.dungeons.dungeon7.room_number
	report("d7 unlocked", [rooms, current_scene._status.text])
	for room in rooms:
		var result = record("dungeon", {"dungeon_id": "dungeon7"}, true)
		report("progress", result.note)
	await scene("game_hub")
	await scene("dungeon")
	report("d7 done", [Dungeon.is_completed(current_scene._state, "dungeon7", current_scene._data), Ending.achievement_counts(saves.data), saves.data.get("achievements_state", {}).get("M9")])
	var merged = Ach.apply_dlc_achievements(data("achievements"), db.get_dlc())
	var income = Ach.monthly_income(Ach.load_state(merged, saves.data))
	var before = saves.data.achievements_state.duplicate(true)
	report("d7 income", [income, status(), before.size(), before.keys().filter(func(code):return before[code].is_achieved)])
	Days.advance(28, {"save": saves.data})
	report("d7 next month", status())
	saves.data.gold = 5000
	await scene("recruitment")
	current_scene._on_place("urban")
	current_scene._on_start()
	for day in 5:
		current_scene._on_day()
	current_scene._on_recruit()
	current_scene._on_back()
	await scene_changed
	saves.load_game(0)
	report("d7 after hiring", [saves.data.achievements_state.size(), saves.data.achievements_state.get("M9"), saves.data.achievements_state.get("D7")])
	saves.data.achievements_state = before
	saves.data.gold = 100000
	await scene("upgrade_facility")
	current_scene._open_facility_page()
	for upgrade in 4:
		current_scene._on_upgrade("admin")
	saves.load_game(0)
	report("d7 after upgrading", [saves.data.achievements_state.size(), saves.data.achievements_state.get("M9"), saves.data.achievements_state.get("D7")])


func replay():
	saves.data.dlc_enabled = "magna_germania"
	var merged = Ach.apply_dlc_achievements(data("achievements"), db.get_dlc())
	var events = {}
	for code in merged.achievements:
		var achievement = merged.achievements[code]
		var event_name = achievement.get("trigger", {}).get("event", "")
		events.get_or_add(event_name, []).append(code)
	report("events", events)
	report("heroes", [Recruit.hero_instance_ids(db.get_dlc()).size(), Recruit.unique_activation_days(), Recruit.advance_unique_days(Recruit.new_state(), 10000).activated])
	var dataset = data("dungeon")
	var dungeon_state = Dungeon.new_state()
	var rooms = 0
	var count = 0
	for did in dataset.dungeons:
		dungeon_state = Dungeon.unlock(dungeon_state, did, dataset).state
		for room in int(dataset.dungeons[did].room_number):
			var ctx = game.build_battle_context("dungeon", {"dungeon_id": did, "room": room + 1})
			if ctx.enemies.size() > 0:
				rooms += 1
			dungeon_state = Dungeon.resolve_room(dungeon_state, did, true, dataset).state
			var reread = Dungeon.from_save(Dungeon.to_save(dungeon_state, dataset), dataset)
			if Dungeon.progress_of(dungeon_state, did) != Dungeon.progress_of(reread, did):
				report("dungeon mismatch", [did, room])
	for pid in data("siege").siege_points:
		var ctx = game.build_battle_context("siege", {"pid": pid})
		if ctx.enemies.size() > 0:
			count += 1
	report("content", [rooms, count])
	for difficulty in 3:
		var ideal = {
			"territories_pct": 100, "upgrades_pct": 100, "quest_rep_pct": 0, "uni_char": 0,
			"achieved_achievements": merged.achievements.size(), "total_achievements": merged.achievements.size(),
			"gold": 500000, "kurestal": 500, "start_year": 1, "start_month": 1, "finish_year": 1, "finish_month": 1,
			"difficulty_index": difficulty, "difficulty_mode": game.difficulty_name(difficulty),
		}
		var score = Ending.compute(ideal, Ending.load_data())
		report("hypothetical all achievements without heroes or reputation", [difficulty, score.score, score.rating.rank])
		ideal.achieved_achievements -= events.unique_recruited.size() + events.faction_honoured.size()
		score = Ending.compute(ideal, Ending.load_data())
		report("hypothetical score excluding hero and reputation achievements", [difficulty, ideal.achieved_achievements, score.score, score.rating.rank])


func league_back():
	for reload in ["instant", "hub", "disk", "calendar"]:
		saves.new_game(0)
		for bout in 3:
			record("league", {}, true)
		game.last_battle_result = {}
		await scene("league")
		await tap("BattleButton")
		if reload != "instant":
			await escape()
			if reload == "calendar":
				current_scene._advance(1)
			if reload == "disk":
				saves.load_game(0)
			await tap("Nav_nextmatch")
			if current_scene.name != "League":
				await scene("league")
		await tap("BattleButton")
		report("target", [reload, saves.data.league.league_id, saves.data.league.total_league_passed, saves.data.league.finished])
		await scene("game_hub")


func random_teams():
	saves.data.player_unit = {}
	saves.data.party_slots = 5
	var maker = load("res://scripts/scenes/battle.gd").new()
	for place in ["urban", "city"]:
		var rng = RandomNumberGenerator.new()
		var total = [0, 0, 0, 0]
		var by_thieves = {}
		var group_counts = {}
		var season_wins = [0, 0, 0, 0]
		var season_correct = [0, 0, 0, 0]
		for sample in 40:
			rng.seed = 21001 + sample
			saves.data.recruitment_roster = []
			while saves.data.recruitment_roster.size() < 5:
				var state = Recruit.new_state()
				state.candidates = Recruit.generate_candidates(place, rng)
				while not state.candidates.is_empty() and saves.data.recruitment_roster.size() < 5:
					var hired = Recruit.recruit(state, 0, 0, 5, rng, 100000)
					if not hired.ok:
						push_error(hired.reason)
						maker.free()
						quit(1)
						return
					state = hired.state
					saves.data.recruitment_roster.append(hired.unit)
			var team = game.ally_units()
			var thief_count = team.filter(func(unit): return unit.unit_id == "thief").size()
			var subgroup = by_thieves.get_or_add(str(thief_count), [0, 0, 0, 0])
			group_counts[str(thief_count)] = group_counts.get(str(thief_count), 0) + 1
			for level in 4:
				var league = League.new_season(level, leagues)
				var reference = league
				saves.data.league = league
				for bout in league.total_match:
					var params = {"league_id": league.league_id, "match_no": bout + 1, "seed": 5001 + sample * 20 + bout, "allies": team, "difficulty": 0}
					var won = run_fight(game.build_battle_context("league", params), maker)
					if won:
						total[level] += 1
						subgroup[level] += 1
					saves.data.league = League.resolve_match(League.advance_day(game._league_state(leagues), leagues, saves.data.league.days_left), won, leagues).state
					reference = League.resolve_match(League.advance_day(reference, leagues, reference.days_left), won, leagues).state
				if League.finish_season(saves.data.league, League.player_rank(saves.data.league, leagues), leagues).promoted:
					season_wins[level] += 1
				if League.finish_season(reference, League.player_rank(reference, leagues), leagues).promoted:
					season_correct[level] += 1
		report(place, [total, by_thieves, group_counts, season_wins, season_correct])
	maker.free()
