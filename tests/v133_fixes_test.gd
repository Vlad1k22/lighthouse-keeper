extends SceneTree
## v1.3.3: регрессии по замечаниям после игры — рябь у причала, плакат за зеркалом,
## масло у бочки, тюлени, фотограмметрия, NPC Валентина, стартовые экраны.
const ZFIGHT = preload("res://scripts/zfight_fix.gd")
var game: Node
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, title: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", title)
	else:
		failures += 1
		push_error("FAIL: " + title)

func frames(n: int) -> void:
	for i in n:
		await process_frame

func run() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(2)
	game.checkpoints_enabled = false
	game.save_path = "user://v133_test.json"
	game.start_shift()
	game.tutorial.stop()
	game.hours_per_second = 0
	game.hunter.enabled = false
	await frames(2)

	# 1) причал у катера: плоские слои не совпадают по высоте
	var harbor := AABB(Vector3(-31, .6, -24), Vector3(14, .8, 8))
	var tops := []
	for m in game.world.find_children("*", "MeshInstance3D", true, false):
		var mesh := m as MeshInstance3D
		if mesh.mesh == null or not mesh.is_visible_in_tree():
			continue
		var b: AABB = mesh.global_transform * mesh.get_aabb()
		var slab := mesh.mesh is BoxMesh and b.size.x * b.size.z > 1.0 and b.size.y < 2.5
		if (b.size.y <= ZFIGHT.FLAT or slab) and b.intersects(harbor) and b.size.x * b.size.z > .3:
			tops.append(b)
	var clashes := 0
	for i in tops.size():
		for j in range(i + 1, tops.size()):
			var a: AABB = tops[i]
			var c: AABB = tops[j]
			var o := a.intersection(c)
			if o.size.x * o.size.z > .05 and absf(a.end.y - c.end.y) < ZFIGHT.GAP * .5:
				clashes += 1
	check(tops.size() > 10, "Harbor flat layers found (%d)" % tops.size())
	check(clashes == 0, "No coplanar overlapping layers at the harbor pier (z-fighting): %d" % clashes)

	# 2) плакат не закрыт зеркалом
	game.enter_building("cabin")
	await frames(2)
	var room: Node3D = game.building_interiors.instances["cabin"]
	var poster := room.get_node_or_null("Poster/Picture") as MeshInstance3D
	var mirror_at: Vector3 = game.small_scares.mirror_at() if game.small_scares.has_method("mirror_at") else Vector3(-2.98, 1.5, 1.0)
	check(poster != null, "Poster hangs in the cabin")
	if poster != null:
		var local: Vector3 = room.to_local(poster.global_position)
		check(absf(local.z - (-2.195)) < .05 and local.x > -1.0 and local.x < 0.0, "Poster is on the north wall between the lamp and the chart")
		check(local.distance_to(room.to_local(mirror_at)) > 2.0, "Poster is far from the mirror")
	game.exit_building()
	await frames(2)

	# 3) масло: E у бочки сразу заправляет фонарь
	game.day = 3
	game.campaign.state.day = 3
	game.campaign.state.night = true
	game.hour = 22
	game.lantern_oil = 0
	game.supplies.oil_reserve = 60.0
	game.inventory.fuel = 0
	var barrel: Dictionary = game.supplies.stations[0]
	game.player.global_position = barrel.at + Vector3(.5, .4, .3)
	await frames(3)
	check(game.supplies.prompt().contains("Заправить фонарь"), "Oil barrel shows a refuel prompt")
	check(game.supplies.interact(), "E at the barrel works without a fuel canister")
	check(game.lantern_oil >= 59.0 and game.supplies.oil_reserve < 1.0, "Lantern refilled from the reserve at the barrel (%.0f%%)" % game.lantern_oil)
	game.lantern_oil = 10
	game.supplies.oil_reserve = 40.0
	game.hud.overlay.current_target()
	check(game.hud.overlay.target_name.contains("масл"), "Objective arrow points to the oil barrel when the lantern runs low")
	game.campaign.state.night = false
	game.hour = 12

	# 4) тюлени — настоящие модели
	var spec: Dictionary = {}
	for m in game.photo.MOMENTS:
		if m.id == "seals":
			spec = m
	var moment: Node3D = game.photo._build_moment(spec)
	var seals := moment.get_children().filter(func(n): return n.get_script() != null and n.has_method("build"))
	check(seals.size() == 3, "Seal moment has three seal models")
	if seals.size() > 0:
		var seal: Node3D = seals[0]
		check(seal.get_node_or_null("Head") != null and seal.get_node_or_null("Tail") != null and seal.find_children("*", "MeshInstance3D", true, false).size() >= 12, "Seal has a body, head, tail, eyes, flippers and whiskers")
	moment.queue_free()

	# 5) фотограмметрия: раковина на берегу → 3D-осмотр → полка в хижине
	var shell: Node3D = game.extras.shell_node
	check(is_instance_valid(shell) and shell.get_node_or_null("AbaloneScan") != null, "Photogrammetry shell lies on the beach")
	game.player.global_position = shell.global_position + Vector3(.6, .35, .3)
	await frames(2)
	check(game.extras.nearby() == "shell_beach", "Shell can be picked up")
	game.extras.interact()
	check(game.extras.shell_found and "shell" in game.journal_entries, "Shell found and added to the journal")
	check(game.viewer.visible and game.viewer.model_mode, "Shell opens in the 3D inspection viewer")
	game.viewer.close()
	check(not game.paused, "Closing the 3D viewer resumes the game")
	game.enter_building("cabin")
	await frames(2)
	check(game.building_interiors.instances["cabin"].has_node("ShelfShell"), "Shell stands on the chest in the cabin")
	game.player.global_position = game.building_interiors.ROOMS.cabin.origin + Vector3(-1.8, .04, .5)
	game.sanity = 50
	check(game.extras.nearby() == "shell_shelf", "Shelf shell is interactive")
	game.extras.interact()
	check(game.sanity >= 56, "Listening to the shell calms the keeper")
	game.viewer.close()
	var saved: Dictionary = game.extras.save_data()
	check(bool(saved.shell_found), "Shell state is saved")
	game.exit_building()
	await frames(2)

	# 6) NPC Валентина: расписание, диалог, обмен
	game.day = 2
	game.campaign.state.day = 2
	game.hour = 11
	game.npc.advance(.1)
	check(game.npc.visible, "Valentina's boat is at the east dock on day 2 at 11:00")
	game.player.global_position = Vector3(24.4, 1.3, 5.0)
	await frames(2)
	check(game.npc.near() and game.extras.nearby() == "npc", "Player at the dock end can talk to her")
	game.extras.interact()
	check(game.npc.is_open() and game.paused, "Dialogue window opens and pauses the game")
	game.npc.typed = 999
	game.npc.choose(1)
	game.npc.typed = 999
	check(game.npc.node_id == "trade", "Choice 2 opens the trade branch")
	game.fish_items.clear()
	for i in 2:
		game.fish_items.append({"name":"Треска", "weight":700 + i, "species":"cod"})
	var reserve: float = game.supplies.oil_reserve
	game.npc.choose(0)
	check(game.fish_items.is_empty() and game.supplies.oil_reserve > reserve, "Two fish traded for a flask of oil")
	game.npc.typed = 999
	game.npc.choose(1)
	await create_timer(2.6).timeout
	check(not game.npc.is_open() and not game.paused, "Saying goodbye closes the dialogue")
	game.day = 3
	game.campaign.state.day = 3
	game.npc.advance(.1)
	check(not game.npc.visible, "She does not come on odd days")
	check("npc_valya" in game.journal_entries, "Meeting her is recorded in the journal")
	for id in ["npc_hello_first", "npc_trade", "npc_bye", "npc_tip_8"]:
		check(ResourceLoader.exists("res://assets/audio/voice/%s.ogg" % id), "Voice line exists: " + id)

	# 7) стартовые экраны (в headless не показываются)
	var splash = load("res://scripts/splash_screens.gd").new()
	root.add_child(splash)
	await frames(1)
	check(splash.card == 0, "Splash starts with the engine card")
	splash.next()
	splash.next()
	check(splash.card == 2, "Splash goes engine → team → title")
	splash.next()
	await frames(1)
	check(not is_instance_valid(splash), "Splash closes after the title card")
	check(not is_instance_valid(game.splash), "No splash in headless tests")

	print("V133_CHECKS ", checks, " failures ", failures)
	quit(1 if failures > 0 else 0)
