extends RefCounted
## Предметы интерьеров и пасхалки: граммофон и плакат в хижине, метеодоска радиостанции,
## портрет капитана и журнал экипажа в рубке катера, табличка у фермы.
const Geo = preload("res://scripts/geometry.gd")
const GRAMOPHONE = preload("res://assets/models/interiors/gramophone.glb")
const RECORD = preload("res://assets/audio/music/gramophone.wav")
const POSTER_TEX = preload("res://assets/easter/shutter_poster.png")
const CAPTAIN_TEX = preload("res://assets/easter/captain_painting.png")
const HAYDAY_TEX = preload("res://assets/easter/hayday_sign.png")
## v1.3.3 · Фотограмметрия: скан настоящей раковины морского ушка (Abby Crawford, CC BY 4.0,
## через Khronos glTF-Sample-Assets). Лежит на берегу у места рыбалки, поблёскивает;
## поднятая раковина встаёт на сундук в хижине — «приложить к уху», раз в день +рассудок.
const SHELL_SCENE = preload("res://assets/models/photogrammetry/abalone_shell.glb")
const SHELL_BEACH := Vector3(15.6, 1, 9.3)
const SHELL_SHELF := Vector3(-2.35, .44, .5)
const SHELL_CREDIT := "Фотограмметрия: скан раковины — Abby Crawford, CC BY 4.0 (Khronos glTF-Sample-Assets)."
## Чёткие версии для крупного осмотра.
const CLOSEUP := {
	"poster": ["res://assets/easter/shutter_poster_full.png", "ПЛАКАТ «ОСТРОВ ПРОКЛЯТЫХ»", "Тоже остров, тоже маяк. Прежний смотритель обвёл маяк красным: «не верь маяку!» На обороте: «Тедди, это всего лишь смена. Свет — настоящий. Ты — тоже»."],
	"captain": ["res://assets/easter/captain_painting_full.png", "ПОРТРЕТ КАПИТАНА", "Экипаж «Северного» начинал с этой картиной каждую вахту. Капитан ждёт ответа: «Да, капитан!»"],
	"hayday": ["res://assets/easter/hayday_sign.png", "ТАБЛИЧКА У ГРЯДОК", "Снизу нацарапано: «Заказ для грузовика: 3 моркови, 2 репы. Срок — до шторма. Монет не будет». Прежний смотритель явно скучал по большой земле."],
}
const GRAMOPHONE_AT := Vector3(-2.43,0,1.51)
## v1.3.3: плакат перевешен на северную стену над столом с рацией — на западной его закрывало зеркало.
const POSTER_AT := Vector3(-.5, 1.74, -2.195)
const CREW_LOG_AT := Vector3(1.52,.68,1.93)
## Точка у таблички фермы (снаружи, рядом с грядками).
const SIGN_AT := Vector3(15.1, 1, 2.75)
## Где стоять, чтобы взаимодействовать: комната → [id, локальная точка, радиус].
const SPOTS := {
	"cabin": [["gramophone", GRAMOPHONE_AT, .91], ["poster", Vector3(-.05, 0, -1.05), .42], ["shell_shelf", Vector3(-1.8, 0, .5), .5], ["samovar", Vector3(2.0, 0, -.05), .5]],
	"radio": [["forecast", Vector3(-1.75, 0, .62), .8]],
	"ship": [["crew_log", CREW_LOG_AT, .91], ["captain", Vector3(-1.62, 0, -1.05), .8]],
}
const KINDS := {
	"knocks":"стук в двери", "watcher":"наблюдатель у кромки леса", "static":"помехи в эфире",
	"storm":"шторм", "echo":"эхо шагов", "double":"двойник", "blackout":"обрыв питания",
	"silence":"мёртвый штиль", "siege":"осада", "false_call":"ложный вызов", "last":"последняя ночь", "free":"спокойная ночь",
}
const STORIES := {
	"poster": {"title":"Плакат «Остров проклятых»", "text":"Старый плакат: тоже остров, тоже маяк. Прежний смотритель обвёл маяк красным и подписал: «не верь маяку!»\n\nНа обороте карандашом: «Тедди, это всего лишь смена. Свет — настоящий. Ты — тоже».\n\nХорошо, что наш остров другой. Правда ведь?"},
	"captain": {"title":"Портрет капитана", "text":"Бородатый капитан в треуголке, повязка на глазу, попугай на плече. Табличку на раме стёрла соль.\n\nСудя по зарубкам на косяке, экипаж «Северного» начинал с этой картиной каждую вахту. Если громко ответить «Да, капитан!», почему-то становится легче.\n\nКаждый день: +10 к рассудку."},
	"forecast": {"title":"Метеодоска радиостанции", "text":"Мелом выведены даты, стрелки ветра и пометки на полях — прежний радист каждое утро записывал, чего ждать ночью.\n\nПоследняя строчка: «Сводку читать каждый день. Знать, что идёт, — уже половина обороны».\n\nПрочитанная сводка: +8 к рассудку, этой ночью фонарь заряжается быстрее."},
	"shell": {"title":"Раковина морского ушка", "text":"Перламутровая раковина морского ушка (галиотис) — их здесь не водится: течение принесло её издалека. Изнутри она переливается, как северное сияние.\n\nЕсли приложить её к уху, шумит море — то, которое никогда не кончится. Раковина стоит на сундуке в хижине: раз в день она успокаивает (+рассудок).\n\nЭто настоящий 3D-скан, сделанный фотограмметрией. Скан — Abby Crawford, материалы — Eric Chadwick, CC BY 4.0."},
	"npc_valya": {"title":"Валентина с «Чайки»", "text":"Рыбачка с сейнера «Чайка». Через день, днём, её лодка стоит у восточного причала (дни 2, 4, 6, 8, 10, 12).\n\nМеняет рыбу: две — на фляжку масла, три — на канистру солярки (раз в визит). Знала прежнего смотрителя и подскажет, как пережить ночь."},
	"samovar": {"title":"Самовар", "text":"Тульский самовар прежнего смотрителя — медный, с вмятиной на боку и заварочным чайником сверху. На донце выбито: «Тула. 1958».\n\nЧай с чабрецом греет лучше печки. Раз в день: +8 к рассудку."},
	"hayday": {"title":"Табличка у грядок", "text":"«HAY DAY · Ферма смотрителя». Петух на табличке улыбается так, будто знает про вас всё.\n\nСнизу нацарапано: «Заказ для грузовика: 3 моркови, 2 репы. Срок — до шторма. Монет не будет».\n\nКажется, прежний смотритель очень скучал по большой земле."},
}
var game: Node
var record_player: AudioStreamPlayer3D
var forecast_board: Label3D
var forecast_day := -1
var captain_day := -1
var captain_calls := 0
var visited: Array[String] = []
var tea_day := -1
var shell_found := false
var shell_day := -1
var shell_node: Node3D
var shell_glint: OmniLight3D
var shell_clock := 0.0

func setup_outdoor(world: Node3D) -> void:
	var sign := Node3D.new()
	sign.name = "HayDaySign"
	world.add_child(sign)
	sign.global_position = SIGN_AT
	sign.rotation.y = atan2(6.1, 8.8)
	for x in [-.72, .72]:
		Geo.box(sign, "Post", Vector3(x, .62, -.14), Vector3(.12, 1.24, .12), Color("5b4029"), true)
	Geo.box(sign, "Back", Vector3(0, 1.12, -.07), Vector3(1.86, .98, .06), Color("4a3220"))
	_picture(sign, HAYDAY_TEX, Vector3(0, 1.12, -.035), Vector2(1.78, .89), 0.0)
	_place_beach_shell(world)

func shell_beach_point() -> Vector3:
	if is_instance_valid(game) and is_instance_valid(game.night_raids):
		var g: Variant = game.night_raids.ground_at(SHELL_BEACH)
		if g != null:
			return (g as Vector3) - Vector3(0, .35, 0)
	return SHELL_BEACH

func _place_beach_shell(world: Node3D) -> void:
	if is_instance_valid(shell_node):
		shell_node.queue_free()
	shell_node = null
	if shell_found:
		return
	shell_node = Node3D.new()
	shell_node.name = "PhotogrammetryShell"
	world.add_child(shell_node)
	shell_node.global_position = shell_beach_point()
	var model := SHELL_SCENE.instantiate() as Node3D
	model.name = "AbaloneScan"
	model.scale = Vector3.ONE * 1.7
	model.rotation = Vector3(0, .8, .12)
	model.position.y = .1
	shell_node.add_child(model)
	shell_glint = OmniLight3D.new()
	shell_glint.name = "Glint"
	shell_glint.light_color = Color("cfe9ff")
	shell_glint.light_energy = 1.2
	shell_glint.omni_range = 1.6
	shell_glint.position.y = .45
	shell_node.add_child(shell_glint)
	var label := Label3D.new()
	label.text = "◇ что-то блестит в песке"
	label.font_size = 24
	label.modulate = Color(.85, .93, 1, .8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 1.05
	shell_node.add_child(label)

## Мерцание блика на берегу (вызывается из main каждый кадр).
func tick(delta: float) -> void:
	if not is_instance_valid(shell_glint):
		return
	shell_clock += delta
	shell_glint.light_energy = .7 + pow(maxf(0, sin(shell_clock * 2.3)), 6) * 2.6

func _picture(parent: Node3D, texture: Texture2D, at: Vector3, size: Vector2, yaw: float, glow := 0.0) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = size
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.roughness = .85
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if glow > 0:
		material.emission_enabled = true
		material.emission_texture = texture
		material.emission_energy_multiplier = glow
	var mesh := MeshInstance3D.new()
	mesh.name = "Picture"
	mesh.mesh = quad
	mesh.material_override = material
	mesh.position = at
	mesh.rotation.y = yaw
	parent.add_child(mesh)
	return mesh

## Вызывается при каждом входе в комнату: ставит реквизит один раз, обновляет доску.
func install_room(id: String, room: Node3D) -> void:
	if id not in visited and id in ["radio","ship"]:
		visited.append(id)
		if game.playing:
			game.alert("РАДИОСТАНЦИЯ" if id == "radio" else "РУБКА «СЕВЕРНОГО»", "На западной стене — метеодоска: сводка на ночь (+рассудок)." if id == "radio" else "На стене — портрет капитана. Поприветствуйте его (+рассудок).", 4.5)
	match id:
		"cabin":
			install_cabin(room)
			_place_shelf_shell(room)
			_place_samovar(room)
			if not room.has_node("Poster"):
				var poster := Node3D.new()
				poster.name = "Poster"
				room.add_child(poster)
				_picture(poster, POSTER_TEX, POSTER_AT, Vector2(.54, .83), 0.0, .12)
		"radio":
			if not room.has_node("ForecastBoard"):
				var board := Node3D.new()
				board.name = "ForecastBoard"
				room.add_child(board)
				board.position = Vector3(-2.39, 1.5, .62)
				board.rotation.y = PI*.5
				Geo.box(board, "Frame", Vector3(0, 0, -.015), Vector3(1.18, .82, .03), Color("6a4a2c"))
				Geo.box(board, "Slate", Vector3(0, 0, .002), Vector3(1.08, .72, .01), Color("1f2a26"))
				forecast_board = Label3D.new()
				forecast_board.name = "Chalk"
				forecast_board.font_size = 40
				forecast_board.pixel_size = .0022
				forecast_board.width = 440
				forecast_board.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				forecast_board.modulate = Color("e9efe4")
				forecast_board.outline_size = 0
				forecast_board.position.z = .012
				board.add_child(forecast_board)
			refresh_board()
		"ship":
			if not room.has_node("CaptainPortrait"):
				var frame := Node3D.new()
				frame.name = "CaptainPortrait"
				room.add_child(frame)
				Geo.box(frame, "Backing", Vector3(-2.265, 1.47, -1.05), Vector3(.03, .6, .7), Color("3b2a18"))
				_picture(frame, CAPTAIN_TEX, Vector3(-2.245, 1.47, -1.05), Vector2(.66, .56), PI*.5, .1)

## v1.3.3 · Самовар на чайном столике у печи: «заварить чай» — +8 рассудка раз в день.
func _place_samovar(room: Node3D) -> void:
	if room.has_node("Samovar"):
		return
	var root := Node3D.new()
	root.name = "Samovar"
	root.position = Vector3(2.72, 0, -.05)
	root.rotation.y = -PI / 2   # кран смотрит в комнату
	room.add_child(root)
	var wood := Color("6a4a2c")
	var brass := Color("c08a35")
	Geo.box(root, "TableTop", Vector3(0, .53, 0), Vector3(.62, .05, .56), wood, true)
	for x in [-.25, .25]:
		for z in [-.21, .21]:
			Geo.box(root, "Leg", Vector3(x, .26, z), Vector3(.05, .52, .05), wood.darkened(.2))
	Geo.box(root, "Cloth", Vector3(0, .558, 0), Vector3(.5, .006, .44), Color("b9473a"))
	Geo.cylinder(root, "Base", Vector3(0, .6, 0), .12, .07, brass.darkened(.15), .09)
	Geo.cylinder(root, "Neck", Vector3(0, .66, 0), .06, .06, brass.darkened(.1))
	Geo.cylinder(root, "Body", Vector3(0, .8, 0), .15, .24, brass, .13)
	Geo.cylinder(root, "Crown", Vector3(0, .935, 0), .1, .04, brass.darkened(.05), .07)
	Geo.cylinder(root, "Chimney", Vector3(0, 1.0, 0), .035, .1, Color("3b3b3b"))
	Geo.box(root, "Tap", Vector3(0, .72, .17), Vector3(.03, .03, .08), brass.darkened(.25))
	Geo.box(root, "TapKey", Vector3(0, .745, .2), Vector3(.06, .015, .015), Color("2a2a2a"))
	for side in [-1.0, 1.0]:
		Geo.box(root, "Handle", Vector3(side * .17, .86, 0), Vector3(.05, .025, .025), Color("2a2a2a"))
	var pot := Geo.sphere(root, "Teapot", Vector3(0, 1.08, 0), Vector3(.14, .1, .14), Color("eef0f3"))
	pot.name = "Teapot"
	Geo.box(root, "PotSpout", Vector3(.09, 1.09, 0), Vector3(.06, .02, .02), Color("eef0f3"))
	Geo.sphere(root, "PotPattern", Vector3(0, 1.08, .065), Vector3(.05, .04, .02), Color("2f5fb3"))
	for i in 2:
		Geo.cylinder(root, "Cup", Vector3(-.2 + i * .4, .6, .14), .035, .05, Color("eef0f3"), .03)
	var steam := CPUParticles3D.new()
	steam.name = "Steam"
	steam.emitting = false
	steam.one_shot = true
	steam.amount = 24
	steam.lifetime = 1.6
	steam.explosiveness = .2
	steam.direction = Vector3.UP
	steam.spread = 12
	steam.initial_velocity_min = .25
	steam.initial_velocity_max = .45
	steam.gravity = Vector3(0, .05, 0)
	steam.scale_amount_min = .5
	steam.scale_amount_max = 1.2
	var puff := SphereMesh.new()
	puff.radius = .04
	puff.height = .08
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1, .35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = mat
	steam.mesh = puff
	steam.position = Vector3(0, 1.12, 0)
	root.add_child(steam)

func brew_tea() -> void:
	var first: bool = tea_day != game.day
	if first:
		tea_day = game.day
		game.sanity = minf(100, game.sanity + 8)
	_story_once_quiet("samovar")
	var room: Node3D = game.building_interiors.instances.get("cabin")
	if is_instance_valid(room) and room.has_node("Samovar/Steam"):
		(room.get_node("Samovar/Steam") as CPUParticles3D).restart()
	game.sound.interact("cook")
	game.player.play_gesture("interact")
	game.alert("ЧАЙ ИЗ САМОВАРА", ("Горячий чай с чабрецом — как дома.  ·  +8 рассудок" if first else "Ещё чашку? Рассудок уже на месте."), 4.0)
	game.interaction_cooldown = .6

func _story_once_quiet(id: String) -> void:
	if id not in game.journal_entries:
		game.journal_entries.append(id)

func _place_shelf_shell(room: Node3D) -> void:
	if not shell_found or room.has_node("ShelfShell"):
		return
	var model := SHELL_SCENE.instantiate() as Node3D
	model.name = "ShelfShell"
	model.position = SHELL_SHELF + Vector3(0, .05, 0)
	model.rotation = Vector3(-.15, 1.2, 0)
	model.scale = Vector3.ONE * 1.25
	room.add_child(model)

func install_cabin(room: Node3D) -> void:
	if room.has_node("Gramophone"):
		return
	var prop := GRAMOPHONE.instantiate() as Node3D
	prop.name = "Gramophone"
	prop.position = GRAMOPHONE_AT
	room.add_child(prop)
	var body := StaticBody3D.new()
	prop.add_child(body)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.61,.78,.52)
	collision.shape = shape
	collision.position.y = .39
	body.add_child(collision)
	record_player = AudioStreamPlayer3D.new()
	record_player.stream = game.sound.repeat_track(RECORD)
	record_player.bus = "Music"
	record_player.volume_db = -10
	record_player.unit_size = 1.9
	record_player.max_distance = 6.8
	record_player.position.y = 1.06
	prop.add_child(record_player)

func stop_record() -> void:
	if is_instance_valid(record_player):
		record_player.stop()

func forecast() -> Dictionary:
	var campaign: RefCounted = game.campaign
	if not campaign.enabled:
		return {"kind":"free", "seconds":0, "threat":"неизвестна"}
	var night: Dictionary = campaign.entry().night
	var kind := String(night.kind)
	var pressure: float = game.NIGHT_RAIDS.PRESSURE.get(kind, 1.0)
	var threat := "низкая" if pressure <= .8 else "средняя" if pressure <= 1.0 else "высокая" if pressure <= 1.2 else "критическая"
	return {"kind":kind, "seconds":int(night.seconds), "threat":threat}

func forecast_text() -> String:
	var info := forecast()
	var lines := "СВОДКА · ДЕНЬ %02d\n\nНочью: %s\nУгроза: %s" % [game.day, KINDS.get(info.kind, "неизвестно"), info.threat]
	if int(info.seconds) > 0:
		lines += "\nДержаться: %d сек" % int(info.seconds)
	return lines

func refresh_board() -> void:
	if is_instance_valid(forecast_board):
		forecast_board.text = forecast_text()

func nearby() -> String:
	var id: String = game.building_interiors.active
	if id.is_empty():
		if game.lighthouse_interior.active or not game.playing:
			return ""
		var at: Vector3 = game.player.global_position
		if is_instance_valid(game.npc) and game.npc.near():
			return "npc"
		if not shell_found and is_instance_valid(shell_node):
			var sp := shell_node.global_position
			if Vector2(at.x-sp.x, at.z-sp.z).length() < 1.3 and absf(at.y-sp.y) < 1.4:
				return "shell_beach"
		return "hayday" if Vector2(at.x-SIGN_AT.x, at.z-SIGN_AT.z).length() < 1.35 and absf(at.y-SIGN_AT.y) < 1.2 else ""
	if not SPOTS.has(id) or not game.building_interiors.instances.has(id):
		return ""
	var room := game.building_interiors.instances[id] as Node3D
	var local: Vector3 = room.to_local(game.player.global_position)
	var best := ""
	var best_distance := INF
	for spot in SPOTS[id]:
		var offset: Vector3 = local - spot[1]
		var distance := Vector2(offset.x, offset.z).length()
		if spot[0] == "shell_shelf" and not shell_found:
			continue
		if distance < float(spot[2]) and distance < best_distance:
			best = spot[0]
			best_distance = distance
	return best

func prompt() -> String:
	match nearby():
		"gramophone":
			return "[E] Остановить пластинку" if is_instance_valid(record_player) and record_player.playing else "[E] Завести граммофон"
		"crew_log":
			return "[E] Листок под койкой"
		"poster":
			return "[E] Осмотреть плакат"
		"forecast":
			return "[E] Прочитать метеосводку на ночь"
		"captain":
			return "[E] Осмотреть картину · отдать честь капитану"
		"hayday":
			return "[E] Осмотреть табличку фермы"
		"npc":
			return game.npc.prompt()
		"samovar":
			return "[E] Заварить чай из самовара" + ("" if tea_day == game.day else " · +рассудок")
		"shell_beach":
			return "[E] Поднять раковину (3D-скан · фотограмметрия)"
		"shell_shelf":
			return "[E] Приложить раковину к уху" + ("" if shell_day == game.day else " · +рассудок") + " · осмотреть"
	return ""

func interact() -> bool:
	match nearby():
		"gramophone":
			if not is_instance_valid(record_player):
				return false
			if record_player.playing:
				stop_record()
			else:
				record_player.play()
			game.interaction_cooldown = .28
			return true
		"crew_log":
			game.unlock_story("crew_log")
			return true
		"poster":
			if game.is_night():
				game.sanity = maxf(0, game.sanity - 4)
			inspect("poster")
			return true
		"forecast":
			read_forecast()
			return true
		"captain":
			salute_captain()
			inspect("captain")
			return true
		"hayday":
			inspect("hayday")
			return true
		"npc":
			game.npc.talk()
			return true
		"samovar":
			brew_tea()
			return true
		"shell_beach":
			take_shell()
			return true
		"shell_shelf":
			listen_shell()
			return true
	return false

func take_shell() -> void:
	if shell_found:
		return
	shell_found = true
	if is_instance_valid(shell_node):
		shell_node.queue_free()
	shell_node = null
	shell_glint = null
	game.sound.interact("wood")
	if "shell" not in game.journal_entries:
		game.journal_entries.append("shell")
	game.alert("НАХОДКА · ФОТОГРАММЕТРИЯ", "Раковина морского ушка. Она встанет на сундук в хижине · J — журнал", 4.5)
	if is_instance_valid(game.achievements) and game.achievements.has_method("note"):
		game.achievements.note("shell")
	_open_shell("РАКОВИНА МОРСКОГО УШКА", "Её принесло течением издалека — здесь такие не водятся. Перламутр внутри переливается, как северное сияние.\n" + SHELL_CREDIT)

func listen_shell() -> void:
	var first: bool = shell_day != game.day
	if first:
		shell_day = game.day
		game.sanity = minf(100, game.sanity + 6)
	game.sound.cue("chime")
	_play_sea()
	game.alert("ШУМ МОРЯ", ("Вы прикладываете раковину к уху. Шумит море, которое никогда не кончится.  ·  +6 рассудок" if first else "Шумит море. Сегодня вы его уже слушали."), 4.0)
	_open_shell("РАКОВИНА МОРСКОГО УШКА", SHELL_CREDIT)

func _open_shell(heading: String, text: String) -> void:
	if is_instance_valid(game.viewer) and game.viewer.has_method("open_model"):
		game.viewer.open_model(SHELL_SCENE, heading, text, 1.15)
	game.interaction_cooldown = .4

func _play_sea() -> void:
	var stream := load("res://assets/audio/ambience/sea_loop.wav") as AudioStream
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = -6
	player.bus = "Master"
	game.add_child(player)
	player.play()
	var timer := game.get_tree().create_timer(4.5)
	timer.timeout.connect(func(): if is_instance_valid(player): player.queue_free())

## Открыть крупное изображение; находка тихо попадает в журнал (J).
func inspect(id: String) -> void:
	var info: Array = CLOSEUP[id]
	if id not in game.journal_entries:
		game.journal_entries.append(id)
		game.alert("НАХОДКА", "Пасхалка добавлена в журнал · J", 3.0)
	if is_instance_valid(game.viewer) and game.viewer.has_method("open"):
		game.viewer.open(load(info[0]), info[1], info[2])
	game.interaction_cooldown = .4

func _story_once(id: String) -> void:
	if id not in game.journal_entries:
		game.unlock_story(id)

func read_forecast() -> void:
	refresh_board()
	var info := forecast()
	var first: bool = forecast_day != game.day
	if first:
		forecast_day = game.day
		game.sanity = minf(100, game.sanity + 8)
	_story_once("forecast")
	var text := "Ночью: %s · угроза %s" % [KINDS.get(info.kind, "неизвестно"), info.threat]
	if int(info.seconds) > 0:
		text += " · %d сек" % int(info.seconds)
	game.alert("МЕТЕОСВОДКА", text + ("  ·  +8 рассудок, фонарь заряжается быстрее" if first else ""), 5.0)
	game.sound.interact("paper")
	game.interaction_cooldown = .4

func forecast_bonus() -> float:
	return 1.3 if forecast_day == game.day else 1.0

func salute_captain() -> void:
	var first_today: bool = captain_day != game.day
	if first_today:
		captain_day = game.day
		captain_calls = 0
		game.sanity = minf(100, game.sanity + 10)
	captain_calls += 1
	if captain_calls % 2 == 1:
		game.radio.say("captain_ready", false, true)
		game.alert("КАПИТАН НА КАРТИНЕ", "«Да, капитан!»" + ("  ·  +10 рассудок" if first_today else ""), 3.6)
	else:
		game.radio.say("captain_louder", false, true)
		game.alert("КАПИТАН НА КАРТИНЕ", "«ТАК ТОЧНО, КАПИТАН!!!»", 3.2)
	game.camera_shake = maxf(game.camera_shake, .08)
	game.interaction_cooldown = .5

func save_data() -> Dictionary:
	return {"forecast_day":forecast_day, "captain_day":captain_day, "shell_found":shell_found, "shell_day":shell_day, "tea_day":tea_day}

func restore(data: Dictionary) -> void:
	forecast_day = int(data.get("forecast_day", -1))
	captain_day = int(data.get("captain_day", -1))
	captain_calls = 0
	shell_found = bool(data.get("shell_found", false))
	shell_day = int(data.get("shell_day", -1))
	tea_day = int(data.get("tea_day", -1))
	if is_instance_valid(game) and is_instance_valid(game.world):
		_place_beach_shell(game.world)
		if game.building_interiors.instances.has("cabin"):
			_place_shelf_shell(game.building_interiors.instances["cabin"])
