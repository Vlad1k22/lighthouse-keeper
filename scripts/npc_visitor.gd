extends Node3D
## NPC «Валентина» — рыбачка с сейнера «Чайка». Через день (дни 2, 4, 6, 8, 10, 12) с 8:00 до 18:00
## её лодка стоит у восточного причала. Разговор — окно диалога с вариантами ответа (1–4 или мышь):
## подсказки по механикам, рассказ о прежнем смотрителе, обмен рыбы на масло или канистру топлива.
## Реплики озвучены нейросетью (Piper, через рупор — tools/voice/npc_lines.json).
const Geo = preload("res://scripts/geometry.gd")
const VISUAL = preload("res://scripts/character_visual.gd")
const MOTION = preload("res://scripts/character_motion.gd")

const NAME := "ВАЛЕНТИНА · РЫБАЧКА С «ЧАЙКИ»"
const VISIT_DAYS := [2, 4, 6, 8, 10, 12]
const OPEN_HOUR := 8.0
const CLOSE_HOUR := 18.0
## Лодка — у восточного причала рядом с местом рыбалки.
const BOAT_AT := Vector3(26.5, .38, 5.0)
const TALK_REACH := 3.4
const FISH_FOR_OIL := 2
const FISH_FOR_FUEL := 3
const OIL_GIFT := 50.0

const TIPS := {
	2: "Ворон на огороде видала? Подбеги или посвети фонарём — улетят. А то весь урожай склюют.",
	4: "Передатчик у вас в радиобудке. Почини — и материк тебя услышит. Только внутрь зайди, снаружи не достать.",
	6: "Масло для фонаря бери у бочки возле хижины. Погаснет ночью фонарь — беда.",
	8: "Большой ночью приходит. Прячься в шкаф и не дыши, когда он у дверцы. Отойдёт — дыши.",
	10: "Камень бери в каменоломне, каменная стена тени держит лучше деревянной.",
	12: "Скоро тебе уходить на «Северном». Три банки еды возьми в дорогу, море долгое.",
}

## Узлы диалога: text — реплика Валентины, voice — файл озвучки, choices — [узел, текст ответа].
const NODES := {
	"hello_first": {"voice":"npc_hello_first", "text":"Здорово, смотритель! Я Валентина, с сейнера «Чайка». Сорок лет у этих камней рыбачу. Не пугайся, я живая.",
		"choices":[["ask_shadows","Что за тени здесь по ночам?"], ["trade","Есть что на обмен?"], ["ask_keeper","Ты знала прежнего смотрителя?"], ["bye","Мне пора."]]},
	"hello": {"voice":"npc_hello", "text":"О, смотритель! Живой ещё? Вот и славно. Чего тебе?",
		"choices":[["tip","Что нового на море?"], ["trade","Есть что на обмен?"], ["ask_shadows","Расскажи ещё про тени."], ["bye","Мне пора."]]},
	"ask_shadows": {"voice":"npc_shadows", "text":"Тени света боятся. Держи фонарь и бей лучом, а маяк сам их выжигает. Главное, чтобы генератор не заглох.",
		"choices":[["ask_hunter","А тот, большой?"], ["menu","Понятно. Ещё вопрос."], ["bye","Спасибо, пора."]]},
	"ask_hunter": {"voice":"npc_hunter", "text":"Большого не гоняй. Спрячься в шкаф и не дыши, когда он у самой дверцы. Постоит, постучит и уйдёт.",
		"choices":[["menu","Ещё вопрос."], ["bye","Спасибо, пора."]]},
	"ask_keeper": {"voice":"npc_keeper", "text":"Хороший был мужик. Последний месяц всё в журнал писал да на маяк смотрел. Говорил: свет — он живой. Записки его поищи, по всему острову рассовал.",
		"choices":[["menu","Ещё вопрос."], ["bye","Спасибо, пора."]]},
	"trade": {"voice":"npc_trade", "text":"Рыба твоя мне в самый раз. Две рыбины — дам фляжку масла для фонаря. Три — канистру солярки.",
		"choices":[["trade_oil","Две рыбы — на фляжку масла"], ["trade_fuel","Три рыбы — на канистру"], ["menu","Не сейчас."]]},
	"trade_ok": {"voice":"npc_trade_ok", "text":"Держи. Честный обмен, как на большой земле.",
		"choices":[["menu","Ещё вопрос."], ["bye","Спасибо, пора."]]},
	"trade_no": {"voice":"npc_trade_no", "text":"Э, рыбы маловато. Сходи на причал, полови, потом приходи.",
		"choices":[["menu","Ладно. Ещё вопрос."], ["bye","Пойду ловить."]]},
	"tip": {"voice":"", "text":"",
		"choices":[["menu","Ещё вопрос."], ["bye","Спасибо, пора."]]},
	"menu": {"voice":"", "text":"Ну, спрашивай.",
		"choices":[["ask_shadows","Про тени."], ["trade","Про обмен."], ["ask_keeper","Про прежнего смотрителя."], ["bye","Мне пора."]]},
	"bye": {"voice":"npc_bye", "text":"Ну, бывай, смотритель. Свет не гаси.", "choices":[]},
}

var game: Node
var model: Node3D
var motion = MOTION.new()
var label: Label3D
var met := false
var traded_day := -1
var panel: Control
var speaker_label: Label
var text_label: Label
var choice_labels: Array[Label] = []
var node_id := ""
var choices: Array = []
var typed := 0.0
var full_text := ""
var voice: AudioStreamPlayer
var clock := 0.0

func setup(owner_game: Node) -> void:
	game = owner_game
	name = "NpcValentina"
	_build_boat()
	_build_person()
	_build_panel()
	voice = AudioStreamPlayer.new()
	voice.bus = "Dialogue"
	add_child(voice)
	hide()

func _build_boat() -> void:
	var boat := Node3D.new()
	boat.name = "Boat"
	add_child(boat)
	boat.rotation.y = 0.0
	Geo.box(boat, "Hull", Vector3(0, .12, 0), Vector3(1.5, .42, 3.4), Color("8a2f24"))
	Geo.box(boat, "Bow", Vector3(0, .2, -1.95), Vector3(1.0, .36, .6), Color("8a2f24"))
	for side in [-1.0, 1.0]:
		Geo.box(boat, "RailSide", Vector3(side * .75, .36, 0), Vector3(.08, .08, 3.46), Color("e7e0cf"))
	Geo.box(boat, "RailStern", Vector3(0, .36, 1.69), Vector3(1.56, .08, .08), Color("e7e0cf"))
	Geo.box(boat, "Deck", Vector3(0, .345, .2), Vector3(1.36, .03, 2.9), Color("6b5034"))
	Geo.box(boat, "Seat", Vector3(0, .48, .9), Vector3(1.3, .08, .35), Color("5b4029"))
	Geo.box(boat, "Motor", Vector3(0, .6, 1.85), Vector3(.35, .6, .35), Color("2b2f33"))
	Geo.box(boat, "Name", Vector3(.79, .2, -.6), Vector3(.02, .16, .9), Color("e7e0cf"))
	var lamp := OmniLight3D.new()
	lamp.name = "BoatLamp"
	lamp.light_color = Color("ffd39a")
	lamp.light_energy = .8
	lamp.omni_range = 4.0
	lamp.position = Vector3(0, 1.2, -1.4)
	boat.add_child(lamp)

func _build_person() -> void:
	var holder := Node3D.new()
	holder.name = "Person"
	holder.position = Vector3(0, .32, .15)
	holder.rotation.y = -PI * .5
	add_child(holder)
	model = VISUAL.install(holder, "keeper")
	if model != null:
		model.scale = Vector3.ONE * .94
		# жёлтая штормовка: свои копии материалов, чтобы не перекрасить смотрителя
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			var m := mesh as MeshInstance3D
			if m.material_override is BaseMaterial3D:
				var whole := m.material_override.duplicate() as BaseMaterial3D
				whole.albedo_color = whole.albedo_color * Color(1.0, .86, .42)
				m.material_override = whole
				continue
			for i in m.mesh.get_surface_count():
				var src := m.get_active_material(i) as BaseMaterial3D
				if src == null:
					continue
				var copy := src.duplicate() as BaseMaterial3D
				copy.albedo_color = src.albedo_color * Color(1.0, .86, .42)
				m.set_surface_override_material(i, copy)
		motion.bind(model)
		motion.play("watch" if motion.animator != null and motion.animator.has_animation("watch") else "idle")
	# жёлтая штормовка поверх куртки — видно издалека
	Geo.cylinder(holder, "Raincoat", Vector3(0, 1.08, 0), .25, .78, Color("e0b12a"), .19)
	# зюйдвестка
	var hat := Geo.sphere(holder, "SouWester", Vector3(0, 1.78, 0), Vector3(.42, .2, .46), Color("e3b62e"))
	hat.rotation.x = -.15
	Geo.cylinder(holder, "Brim", Vector3(0, 1.72, .04), .3, .025, Color("d9a923"))
	label = Label3D.new()
	label.text = "◆ Валентина · рыбачка"
	label.font_size = 26
	label.modulate = Color(1, .9, .6, .85)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 2.4, 0)
	holder.add_child(label)

# ---------------------------------------------------------------- расписание
func visiting() -> bool:
	if not is_instance_valid(game) or not game.playing or game.finished or not game.campaign.enabled:
		return false
	if game.first_shift_demo.active() or game.expedition.sailing:
		return false
	return int(game.day) in VISIT_DAYS and float(game.hour) >= OPEN_HOUR and float(game.hour) < CLOSE_HOUR

func advance(delta: float) -> void:
	var here := visiting()
	if here != visible:
		visible = here
		if here:
			global_position = BOAT_AT
			if is_instance_valid(game.hud) and game.has_method("alert"):
				game.alert("У ВОСТОЧНОГО ПРИЧАЛА ЛОДКА", "Приплыла рыбачка Валентина — поговорите с ней (E), у неё есть обмен.", 5.0)
	if not visible:
		return
	clock += delta
	motion.tick(delta)
	# лодка качается на волне
	var boat := get_node("Boat") as Node3D
	boat.position.y = sin(clock * 1.3) * .05
	boat.rotation.z = sin(clock * .9) * .04
	(get_node("Person") as Node3D).position.y = .32 + boat.position.y
	if is_instance_valid(panel) and panel.visible:
		_type(delta)

func near() -> bool:
	if not visible or not game.building_interiors.active.is_empty() or game.lighthouse_interior.active:
		return false
	var p: Vector3 = game.player.global_position
	return Vector2(p.x - global_position.x, p.z - global_position.z).length() < TALK_REACH

func prompt() -> String:
	return "[E] Поговорить с Валентиной" if near() else ""

# ---------------------------------------------------------------- диалог
func talk() -> void:
	open_node("hello_first" if not met else "hello")
	if not met:
		met = true
		if "npc_valya" not in game.journal_entries:
			game.journal_entries.append("npc_valya")
	game.paused = true
	game.player.enabled = false
	panel.show()

func is_open() -> bool:
	return is_instance_valid(panel) and panel.visible

func open_node(id: String) -> void:
	if id == "trade_oil" or id == "trade_fuel":
		_trade("oil" if id == "trade_oil" else "fuel")
		return
	var data: Dictionary = NODES[id]
	node_id = id
	var text := String(data.text)
	var voice_id := String(data.voice)
	match id:
		"tip":
			text = String(TIPS.get(int(game.day), "Море спокойное. Ночью держись света, смотритель."))
			voice_id = "npc_tip_%d" % int(game.day) if TIPS.has(int(game.day)) else ""
	full_text = text
	typed = 0.0
	choices = data.choices
	speaker_label.text = NAME
	_play(voice_id)
	_refresh()

func _trade(kind: String) -> void:
	var need := FISH_FOR_OIL if kind == "oil" else FISH_FOR_FUEL
	if traded_day == int(game.day):
		full_text = "Сегодня уже менялись, смотритель. Приходи в другой раз."
		typed = 0
		choices = NODES.trade_no.choices
		node_id = "trade_done"
		_play("")
		_refresh()
		return
	if game.fish_items.size() < need:
		open_node("trade_no")
		return
	# отдаём самую мелкую рыбу
	game.fish_items.sort_custom(func(a, b): return int(a.get("weight", 0)) < int(b.get("weight", 0)))
	for i in need:
		game.fish_items.remove_at(0)
	game.selected_fish = 0
	game.inventory.fish = game.fish_items.size()
	if kind == "oil":
		game.supplies.oil_reserve = minf(game.supplies.OIL_MAX, game.supplies.oil_reserve + OIL_GIFT)
	else:
		game.inventory.fuel = int(game.inventory.fuel) + 1
	traded_day = int(game.day)
	game.sound.interact("wood")
	open_node("trade_ok")
	full_text += "  (" + ("+%d масла в запас" % int(OIL_GIFT) if kind == "oil" else "+1 канистра топлива") + ")"

func choose(index: int) -> void:
	if index < 0 or index >= choices.size():
		return
	if typed < full_text.length():
		typed = full_text.length()
		_refresh()
		return
	var next := String(choices[index][0])
	open_node(next)
	if next == "bye":
		var t := get_tree().create_timer(2.4)
		t.timeout.connect(close)

func close() -> void:
	if not is_open():
		return
	panel.hide()
	voice.stop()
	game.paused = false
	game.player.enabled = not game.fishing.is_open()
	game.interaction_cooldown = .4

func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode
		if key in [KEY_1, KEY_2, KEY_3, KEY_4]:
			choose(key - KEY_1)
		elif key in [KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4]:
			choose(key - KEY_KP_1)
		elif key == KEY_ESCAPE:
			close()
		elif key in [KEY_E, KEY_ENTER, KEY_SPACE]:
			if typed < full_text.length():
				typed = full_text.length()
				_refresh()
			elif choices.is_empty():
				close()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for i in choice_labels.size():
			if choice_labels[i].visible and choice_labels[i].get_global_rect().has_point(event.position):
				choose(i)
				return

func _play(voice_id: String) -> void:
	voice.stop()
	if voice_id.is_empty():
		return
	var path := "res://assets/audio/voice/%s.ogg" % voice_id
	if ResourceLoader.exists(path):
		voice.stream = load(path)
		voice.play()

func _type(delta: float) -> void:
	if typed < full_text.length():
		typed = minf(full_text.length(), typed + delta * 46.0)
		_refresh()

func _refresh() -> void:
	text_label.text = full_text.substr(0, int(typed))
	var ready := typed >= full_text.length()
	for i in choice_labels.size():
		var l := choice_labels[i]
		l.visible = ready and i < choices.size()
		if l.visible:
			l.text = "%d.  %s" % [i + 1, String(choices[i][1])]
	if ready and choices.is_empty():
		choice_labels[0].visible = true
		choice_labels[0].text = "E — закрыть"

func _build_panel() -> void:
	panel = Control.new()
	panel.name = "NpcDialogue"
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, .35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(dim)
	var box := PanelContainer.new()
	box.anchor_left = .5
	box.anchor_right = .5
	box.anchor_top = 1
	box.anchor_bottom = 1
	box.offset_left = -430
	box.offset_right = 430
	box.offset_top = -330
	box.offset_bottom = -60
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.custom_minimum_size = Vector2(860, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(.07, .09, .1, .94)
	style.border_color = Color("dfb976")
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	box.add_theme_stylebox_override("panel", style)
	panel.add_child(box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	box.add_child(column)
	speaker_label = Label.new()
	speaker_label.add_theme_color_override("font_color", Color("dfb976"))
	speaker_label.add_theme_font_size_override("font_size", 17)
	column.add_child(speaker_label)
	text_label = Label.new()
	text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_label.custom_minimum_size = Vector2(800, 84)
	text_label.add_theme_color_override("font_color", Color("efe6cf"))
	text_label.add_theme_font_size_override("font_size", 20)
	column.add_child(text_label)
	for i in 4:
		var c := Label.new()
		c.mouse_filter = Control.MOUSE_FILTER_STOP
		c.add_theme_color_override("font_color", Color("a9d6cf"))
		c.add_theme_font_size_override("font_size", 18)
		column.add_child(c)
		choice_labels.append(c)
	panel.hide()

func attach_ui(root: Control) -> void:
	root.add_child(panel)

func save_data() -> Dictionary:
	return {"met": met, "traded_day": traded_day}

func restore(data: Dictionary) -> void:
	met = bool(data.get("met", false))
	traded_day = int(data.get("traded_day", -1))
