extends Node
## v1.3.3 · «Режиссёр» геймплейного ролика для защиты.
## Запуск: положите рядом с exe файл record_video.cfg и запустите игру — она перезапустится в режиме
## Movie Maker (--write-movie, ровно 30 кадров/с, картинка и звук без потерь) и сама сыграет сценарий:
## настройки → день 1 (обучение, генератор, маяк, пасхалки, рыбалка, кухня) → ночь 1 → день 2
## (склад, фотоаппарат, каменоломня, Валентина) → ночь 2 (тени, охотник, шкаф) → день 3 (тюлени,
## радиобудка, рубка) → склейка → день 14 и финал.
## Управление идёт теми же нажатиями клавиш и мыши, что у живого игрока; курсор рисуется поверх кадра.
## Свои сохранения ролик пишет в отдельный файл и не трогает сохранения игрока.

const FLAG := "record_video.cfg"
const BI = preload("res://scripts/building_interiors.gd")
const LI = preload("res://scripts/lighthouse_interior.gd")
const NAV_STEP := 0.7
const NAV_MIN := Vector2(-48, -58)
const NAV_MAX := Vector2(38, 28)

var game: Node
var scenario := "full"
var fast := false                      ## headless-прогон для проверки логики
var cursor_layer: CanvasLayer
var cursor: Control
var cursor_pos := Vector2(720, 470)
var cursor_shown := false
var cursor_idle := 0.0
var held := {}
var log_lines: PackedStringArray = []
var frame := 0
var nav := {}                          ## Vector2i → высота земли
var fade: ColorRect
var caption: Label
var failures := 0
var handoff := false                   ## «последний день»: игра сразу отдаётся игроку, без автопилота
var slow_days := false                 ## день 13: светлое время длиннее, ночь — в обычном темпе

static func flag_path() -> String:
	return OS.get_executable_path().get_base_dir().path_join(FLAG)

static func requested() -> bool:
	return "--video-director" in OS.get_cmdline_user_args()

## Вызывается в начале main._ready: при наличии флага перезапускает игру в режиме записи.
static func relaunch_for_recording() -> bool:
	if requested() or OS.has_feature("editor") or "--write-movie" in OS.get_cmdline_args():
		return false
	var flag := flag_path()
	if not FileAccess.file_exists(flag):
		return false
	var cfg := ConfigFile.new()
	if cfg.load(flag) != OK:
		return false
	var base := OS.get_executable_path().get_base_dir()
	var out: String = cfg.get_value("video", "output", base.path_join("gameplay.avi"))
	if out.is_relative_path():
		out = base.path_join(out)
	var res: String = str(cfg.get_value("video", "resolution", "1920x1200"))
	# размер окна при старте записи берётся из настроек проекта — подменяем их через override.cfg
	var size := res.split("x")
	var override := FileAccess.open(base.path_join("override.cfg"), FileAccess.WRITE)
	if override != null:
		override.store_line("[display]")
		override.store_line("window/size/window_width_override=%s" % size[0])
		override.store_line("window/size/window_height_override=%s" % size[1])
		override.close()
	var args := PackedStringArray([
		"--write-movie", out,
		"--fixed-fps", str(cfg.get_value("video", "fps", 30)),
		"--resolution", res,
		"--", "--video-director", "--keep-window-size", "--scenario=" + str(cfg.get_value("video", "scenario", "full")),
	])
	OS.create_process(OS.get_executable_path(), args)
	(Engine.get_main_loop() as SceneTree).quit()
	return true

func setup(owner_game: Node) -> void:
	game = owner_game
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):
			scenario = arg.trim_prefix("--scenario=")
	fast = DisplayServer.get_name() == "headless"
	var base := OS.get_executable_path().get_base_dir()
	for path in [flag_path(), base.path_join("override.cfg")]:
		if FileAccess.file_exists(path) and not OS.has_feature("editor"):
			if path.ends_with(FLAG):
				DirAccess.rename_absolute(path, path.get_basename() + ".done")
			else:
				DirAccess.remove_absolute(path)
	# свои сохранения, чтобы не перезаписать сохранения игрока
	game.save_path = "user://video_director_save.json"
	game.checkpoint_path = "user://video_director_checkpoint.json"
	# каждая запись — с чистого листа: старое сохранение режиссёра не должно «продолжиться»
	for p in [game.save_path, game.checkpoint_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	game.minigames.enabled = true
	game.tutorial.enabled = true
	game.preferences.tutorial_done = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_seed_everything(game)
	_build_overlay()
	_run.call_deferred()

## Одинаковый «случай» в проверочном прогоне и на записи: фиксируем все генераторы.
func _seed_everything(node: Node) -> void:
	seed(20261210)
	var stack: Array = [node]
	var n := 0
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		var r: Variant = cur.get("rng")
		if r is RandomNumberGenerator:
			(r as RandomNumberGenerator).seed = 20261210 + n * 7919
			n += 1
		stack.append_array(cur.get_children())

func note(text: String) -> void:
	var line := "[%7.1f s] %s" % [frame / 30.0, text]
	log_lines.append(line)
	print(line)

func _process(delta: float) -> void:
	frame += 1
	cursor_idle += delta
	if cursor_shown and cursor_idle > 2.5:
		cursor_shown = false
	cursor.queue_redraw()
	# страховка: ролик не должен закончиться смертью смотрителя
	if not handoff and game.playing and game.health < 38.0:
		game.health = 38.0
	# запуск с 13-го дня для записи: смотритель может упасть до 20 здоровья, но не погибнуть
	if handoff and game.playing and not game.finished and game.health < 20.0:
		game.health = 20.0
	if slow_days and game.playing:
		# днём ~5 минут на задачи, ночью — обычная скорость
		game.hours_per_second = 0.055 if bool(game.campaign.state.night) else 0.055 * 75.0 / 300.0

# ================================================================ ввод
func _key_event(code: int, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)

func down(code: int) -> void:
	if held.has(code):
		return
	held[code] = true
	_key_event(code, true)

func up(code: int) -> void:
	if not held.has(code):
		return
	held.erase(code)
	_key_event(code, false)

func release_all() -> void:
	for code in held.keys():
		up(code)
	_mouse_button(MOUSE_BUTTON_RIGHT, false)

func tap(code: int, hold := 0.09) -> void:
	down(code)
	await wait(hold)
	up(code)
	await frames(2)

func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func until(check: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if check.call():
			return true
		await get_tree().process_frame
		t += get_process_delta_time()
	return check.call()

# ---------------------------------------------------------------- мышь (рисованный курсор)
func _window_pos(canvas: Vector2) -> Vector2:
	return get_tree().root.get_final_transform() * canvas

func _motion(to: Vector2, relative: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = _window_pos(to)
	e.global_position = e.position
	e.relative = relative
	e.button_mask = (MOUSE_BUTTON_MASK_LEFT if held.has(-1) else 0) | (MOUSE_BUTTON_MASK_RIGHT if held.has(-2) else 0)
	Input.parse_input_event(e)

func _mouse_button(button: int, pressed: bool) -> void:
	var key := -button
	if pressed:
		held[key] = true
	else:
		if not held.has(key) and button == MOUSE_BUTTON_RIGHT:
			return
		held.erase(key)
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = _window_pos(cursor_pos)
	e.global_position = e.position
	Input.parse_input_event(e)

func move_cursor(to: Vector2, seconds := 0.45) -> void:
	cursor_shown = true
	var from := cursor_pos
	var t := 0.0
	var steps := maxi(2, int(seconds * 30))
	for i in steps:
		t = float(i + 1) / steps
		var k := t * t * (3.0 - 2.0 * t)
		var p := from.lerp(to, k) + Vector2(sin(t * PI) * 10.0, -sin(t * PI) * 6.0)
		var rel := p - cursor_pos
		cursor_pos = p
		cursor_idle = 0
		_motion(p, rel)
		await get_tree().process_frame
	cursor_pos = to

func click(at: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	await move_cursor(at)
	await wait(0.12)
	_mouse_button(button, true)
	await wait(0.08)
	_mouse_button(button, false)
	cursor_idle = 0
	await wait(0.15)

func click_control(control: Control) -> void:
	if not is_instance_valid(control):
		note("нет элемента для клика")
		return
	await click(control.get_global_rect().get_center())

func wheel(up_dir: bool, times := 1) -> void:
	for i in times:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_UP if up_dir else MOUSE_BUTTON_WHEEL_DOWN
		e.pressed = true
		e.position = _window_pos(cursor_pos)
		Input.parse_input_event(e)
		var r := e.duplicate() as InputEventMouseButton
		r.pressed = false
		Input.parse_input_event(r)
		await wait(0.12)

func _build_overlay() -> void:
	cursor_layer = CanvasLayer.new()
	cursor_layer.layer = 128
	add_child(cursor_layer)
	fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cursor_layer.add_child(fade)
	caption = Label.new()
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 40)
	caption.add_theme_color_override("font_color", Color("efe6cf"))
	caption.modulate.a = 0
	cursor_layer.add_child(caption)
	cursor = Control.new()
	cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cursor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cursor.draw.connect(_draw_cursor)
	cursor_layer.add_child(cursor)

func _draw_cursor() -> void:
	if not cursor_shown:
		return
	var p := cursor_pos
	var arrow := PackedVector2Array([p, p + Vector2(0, 21), p + Vector2(5, 16), p + Vector2(9, 25), p + Vector2(12, 23), p + Vector2(8, 15), p + Vector2(15, 15)])
	cursor.draw_colored_polygon(arrow, Color.WHITE)
	var outline := arrow.duplicate()
	outline.append(p)
	cursor.draw_polyline(outline, Color.BLACK, 1.4, true)

func fade_to(alpha: float, seconds := 0.8) -> void:
	var tween := create_tween()
	tween.tween_property(fade, "color:a", alpha, seconds)
	await tween.finished

func show_caption(text: String, seconds: float) -> void:
	caption.text = text
	var tween := create_tween()
	tween.tween_property(caption, "modulate:a", 1.0, .6)
	tween.tween_interval(seconds)
	tween.tween_property(caption, "modulate:a", 0.0, .6)
	await tween.finished

# ================================================================ навигация
func build_nav() -> void:
	nav.clear()
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = .34
	capsule.height = 1.0
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = capsule
	params.collision_mask = 1
	params.exclude = [game.player.get_rid()]
	var nx := int((NAV_MAX.x - NAV_MIN.x) / NAV_STEP)
	var nz := int((NAV_MAX.y - NAV_MIN.y) / NAV_STEP)
	for ix in nx:
		for iz in nz:
			var p := Vector3(NAV_MIN.x + ix * NAV_STEP, 1, NAV_MIN.y + iz * NAV_STEP)
			var g: Variant = game.night_raids.ground_at(p)
			if g == null:
				continue
			var ground: float = (g as Vector3).y - .35
			params.transform = Transform3D(Basis(), Vector3(p.x, ground + .62, p.z))
			if space.intersect_shape(params, 1).is_empty():
				nav[Vector2i(ix, iz)] = ground
	note("навигация: %d проходимых клеток" % nav.size())

func _cell(p: Vector3) -> Vector2i:
	return Vector2i(roundi((p.x - NAV_MIN.x) / NAV_STEP), roundi((p.z - NAV_MIN.y) / NAV_STEP))

func _cell_pos(c: Vector2i) -> Vector3:
	return Vector3(NAV_MIN.x + c.x * NAV_STEP, float(nav.get(c, 1.0)), NAV_MIN.y + c.y * NAV_STEP)

func _nearest_free(c: Vector2i) -> Vector2i:
	if nav.has(c):
		return c
	for r in range(1, 6):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var n := c + Vector2i(dx, dz)
				if nav.has(n):
					return n
	return c

func find_path(from: Vector3, to: Vector3) -> Array:
	var start := _nearest_free(_cell(from))
	var goal := _nearest_free(_cell(to))
	if not nav.has(start) or not nav.has(goal):
		return [to]
	var open := {start: 0.0}
	var came := {}
	var g := {start: 0.0}
	var closed := {}
	var guard := 0
	while not open.is_empty() and guard < 40000:
		guard += 1
		var current: Vector2i
		var best := INF
		for c in open:
			var f: float = open[c]
			if f < best:
				best = f
				current = c
		if current == goal:
			break
		open.erase(current)
		closed[current] = true
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				if dx == 0 and dz == 0:
					continue
				var n := current + Vector2i(dx, dz)
				if closed.has(n) or not nav.has(n):
					continue
				if absf(float(nav[n]) - float(nav[current])) > .26:
					continue
				if dx != 0 and dz != 0 and (not nav.has(current + Vector2i(dx, 0)) or not nav.has(current + Vector2i(0, dz))):
					continue
				var cost: float = g[current] + (1.414 if dx != 0 and dz != 0 else 1.0)
				if cost < float(g.get(n, INF)):
					g[n] = cost
					came[n] = current
					open[n] = cost + Vector2(n - goal).length()
	if not came.has(goal):
		return [to]
	var cells := [goal]
	while cells.back() != start:
		cells.append(came[cells.back()])
	cells.reverse()
	# сглаживание: оставляем точки, между которыми прямая проходима
	var points := [_cell_pos(cells[0])]
	var anchor := 0
	var i := 2
	while i < cells.size():
		if not _clear_line(cells[anchor], cells[i]):
			anchor = i - 1
			points.append(_cell_pos(cells[anchor]))
		i += 1
	points.append(to)
	return points

func _clear_line(a: Vector2i, b: Vector2i) -> bool:
	var d := Vector2(b - a)
	var steps := int(d.length() * 2.5) + 1
	for s in steps + 1:
		var p := Vector2(a) + d * (float(s) / steps)
		for o in [Vector2(.35, .35), Vector2(-.35, .35), Vector2(.35, -.35), Vector2(-.35, -.35)]:
			if not nav.has(Vector2i(roundi(p.x + o.x), roundi(p.y + o.y))) and not nav.has(Vector2i(roundi(p.x), roundi(p.y))):
				return false
		if not nav.has(Vector2i(roundi(p.x), roundi(p.y))):
			return false
	return true

# ---------------------------------------------------------------- ходьба
func steer(direction: Vector3, run: bool) -> void:
	var local := Vector3(direction.x, 0, direction.z).normalized().rotated(Vector3.UP, -float(game.player.movement_yaw))
	for pair in [[KEY_D, local.x > .38], [KEY_A, local.x < -.38], [KEY_S, local.z > .38], [KEY_W, local.z < -.38]]:
		if pair[1]:
			down(pair[0])
		else:
			up(pair[0])
	if run and game.player.stamina > 18:
		down(KEY_SHIFT)
	elif not run or game.player.stamina < 4:
		up(KEY_SHIFT)

func stop_moving() -> void:
	for code in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SHIFT]:
		up(code)

func pos() -> Vector3:
	return game.player.global_position

func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## Дойти до точки острова по найденному пути. run — бегом (Shift), пока есть выносливость.
func go(target: Vector3, run := true, tolerance := 0.8, label := "") -> bool:
	if not label.is_empty():
		note("идём: " + label)
	var outdoors: bool = game.building_interiors.active.is_empty() and not game.lighthouse_interior.active
	var path: Array = find_path(pos(), target) if outdoors and not nav.is_empty() else [target]
	var index := 0
	var stuck_t := 0.0
	var last := pos()
	var replans := 0
	var time := 0.0
	while index < path.size():
		if game.paused or not game.player.enabled:
			stop_moving()
			await get_tree().process_frame
			continue
		var wp: Vector3 = path[index]
		var last_point := index == path.size() - 1
		var d := flat(pos(), wp)
		if d < (tolerance if last_point else .55):
			index += 1
			continue
		steer(wp - pos(), run and flat(pos(), target) > 3.0)
		await get_tree().process_frame
		var dt := get_process_delta_time()
		time += dt
		stuck_t += dt
		if stuck_t > 1.2:
			if flat(pos(), last) < .3:
				replans += 1
				if replans > 4:
					break
				# обойти препятствие: шаг вбок и новый путь
				var side := (wp - pos()).cross(Vector3.UP).normalized() * (1 if replans % 2 == 0 else -1)
				steer(side, false)
				await wait(.35)
				path = find_path(pos(), target) if outdoors else [target]
				index = 0
			last = pos()
			stuck_t = 0
		if time > 90:
			break
		if fast and int(time * 30) % 60 == 0:
			note("  путь %d/%d, до точки %.1f м, поз %s, ключи %s" % [index, path.size(), flat(pos(), wp), str(pos().snapped(Vector3.ONE * .1)), str(held.keys())])
	stop_moving()
	await frames(2)
	var ok := flat(pos(), target) < tolerance + .6
	if not ok:
		note("не дошли до %s (%.1f м) — склейка" % [label, flat(pos(), target)])
		failures += 1
		await jump_cut(target)
	return ok

## Запасной вариант: короткая склейка (затемнение) и перенос к цели.
func jump_cut(target: Vector3) -> void:
	await fade_to(1.0, .25)
	var g: Variant = game.night_raids.ground_at(target)
	game.player.global_position = (g as Vector3) if g != null else target + Vector3(0, .4, 0)
	game.player.velocity = Vector3.ZERO
	game.camera_focus = game.player.global_position
	await frames(3)
	await fade_to(0.0, .25)

## Внутри помещения: идти по прямой к точке комнаты (координаты относительно комнаты).
func go_room(room: String, local: Vector3, tolerance := .35) -> void:
	var origin: Vector3 = BI.ROOMS[room].origin
	var target := origin + local
	var t := 0.0
	var last := pos()
	var still := 0.0
	while flat(pos(), target) > tolerance and t < 12:
		steer(target - pos(), false)
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		still += dt
		if still > 1.0:
			if flat(pos(), last) < .15:
				# упёрлись в мебель: немного в сторону
				steer((target - pos()).cross(Vector3.UP), false)
				await wait(.3)
			last = pos()
			still = 0
	stop_moving()
	if flat(pos(), target) > tolerance + .4:
		game.player.global_position = Vector3(target.x, pos().y, target.z)
	await frames(2)

func face(point: Vector3) -> void:
	# короткий шаг в сторону цели, чтобы смотритель развернулся
	steer(point - pos(), false)
	await wait(.12)
	stop_moving()

func press_e() -> void:
	await until(func(): return game.interaction_cooldown <= 0, 2.0)
	await tap(KEY_E)

## Подойти к станции и нажать E.
func use_station(id: String, run := true) -> bool:
	var st := station(id)
	if st == null:
		note("нет станции " + id)
		return false
	await go(st.global_position, run, 1.0, id)
	await face(st.global_position)
	await press_e()
	if id == "fuel":
		for attempt in 3:
			if game.fuel_found:
				break
			await wait(.5)
			await face(st.global_position)
			await press_e()
	if fast:
		var ns: Variant = game.nearest_station
		note("  E у %s: ближайшая %s, кд %.2f, вкл %s, пауза %s, до станции %.2f" % [id, (ns.station_id if is_instance_valid(ns) else "нет"), game.interaction_cooldown, str(game.player.enabled), str(game.paused), flat(pos(), st.global_position)])
		note("    подсказка «%s», сообщение «%s»" % [game.hud.prompt_label.text, game.message])
	return true

func station(id: String) -> Area3D:
	for st in game.stations:
		if st.station_id == id:
			return st
	return null

## Подходы к дверям: сначала к началу трапа/крыльца, затем прямо к двери.
const DOOR_APPROACH := {"cabin": Vector3(5.0, 1, 4.4)}

func walk_straight(target: Vector3, tolerance := .45, timeout := 4.0) -> void:
	var t := 0.0
	while flat(pos(), target) > tolerance and t < timeout:
		steer(target - pos(), false)
		await get_tree().process_frame
		t += get_process_delta_time()
	stop_moving()
	await frames(2)

func enter_building(id: String) -> void:
	var door: Vector3 = game.building_interiors.exit_at(id)
	if DOOR_APPROACH.has(id):
		await go(DOOR_APPROACH[id], true, .35, "крыльцо " + id)
		await walk_straight(door, .4)
	else:
		await go(door, true, .6, "дверь " + id)
	await press_e()
	await until(func(): return game.building_interiors.active == id, 3.0)
	await wait(.6)

func exit_building() -> void:
	var id: String = game.building_interiors.active
	if id.is_empty():
		return
	if game.viewer.visible:
		await tap(KEY_ESCAPE)
		await wait(.5)
	await go_room(id, game.building_interiors.spawn_at(id) - BI.ROOMS[id].origin, .3)
	for attempt in 3:
		await press_e()
		if await until(func(): return game.building_interiors.active.is_empty(), 2.0):
			break
		note("выход из %s не сработал: подсказка «%s», осмотр %s" % [id, game.hud.prompt_label.text, str(game.viewer.visible)])
		if game.viewer.visible:
			await tap(KEY_ESCAPE)
		await go_room(id, game.building_interiors.spawn_at(id) - BI.ROOMS[id].origin, .2)
	await wait(.5)

# ================================================================ мини-игры
func play_minigame(timeout := 30.0) -> void:
	var mg = game.minigames
	if not await until(func(): return mg.visible, 2.5):
		return
	note("мини-игра: " + str(mg.kind))
	await wait(1.4)   # прочитать подсказку
	var t := 0.0
	var missed_once := false
	while mg.visible and t < timeout:
		if mg.result_time > 0:
			await get_tree().process_frame
			t += get_process_delta_time()
			continue
		match mg.mode:
			mg.Mode.REPAIR:
				var diff: float = absf(angle_difference(mg.needle, mg.sector))
				# один «человеческий» промах в начале — потом точно
				if not missed_once and mg.hits == 0 and diff > mg.sector_width * 1.2 and diff < mg.sector_width * 1.5 and t > 2.0:
					missed_once = true
					await tap(KEY_SPACE)
				elif diff <= mg.sector_width * .28:
					await tap(KEY_SPACE)
					await wait(.25)
			mg.Mode.COOK:
				if mg.doneness >= .68 and mg.doneness <= .8:
					await tap(KEY_SPACE)
					await wait(.3)
			mg.Mode.FIRE:
				if mg.stage == 0:
					if absf(mg.striker - .5) < .06:
						await tap(KEY_SPACE)
						await wait(.25)
				else:
					if mg.flame < .56:
						down(KEY_SPACE)
					elif mg.flame > .68:
						up(KEY_SPACE)
			mg.Mode.GAME:
				await _sub_game(mg)
		await get_tree().process_frame
		t += get_process_delta_time()
	up(KEY_SPACE)
	await until(func(): return not mg.visible, 4.0)
	await wait(.5)

## Каменоломня: ведём прицел клавишами к трещине и бьём, когда он рядом.
func _sub_game(mg) -> void:
	var sub = mg.sub
	if sub == null:
		return
	if mg.kind == "quarry":
		if sub.hits >= 3:
			stop_moving()
			return
		var target: Vector2 = sub.cracks[sub.hits]
		var cross: Vector2 = sub.crosshair()
		var to: Vector2 = target - sub.sway() - sub.aim
		for pair in [[KEY_D, to.x > 12], [KEY_A, to.x < -12], [KEY_S, to.y > 12], [KEY_W, to.y < -12]]:
			if pair[1]:
				down(pair[0])
			else:
				up(pair[0])
		if cross.distance_to(target) < 16 and sub.cooldown <= 0:
			stop_moving()
			await tap(KEY_SPACE)
	else:
		# прочие механизмы: стрелка/сектор — жмём по готовности
		if sub.has_method("ready_to_act") and sub.ready_to_act():
			await tap(KEY_SPACE)

func fish_once() -> bool:
	var fishing = game.fishing
	await press_e()
	if not await until(func(): return fishing.is_open(), 3.0):
		return false
	await until(func(): return fishing.phase == fishing.Phase.BITE, 12.0)
	await wait(randf_range(.25, .45))
	await tap(KEY_SPACE)
	var t := 0.0
	while fishing.phase == fishing.Phase.REELING and t < 25:
		var want: bool = float(fishing.fish_position) > float(fishing.bar_position) + float(fishing.bar_velocity) * .45
		if want:
			down(KEY_SPACE)
		else:
			up(KEY_SPACE)
		await get_tree().process_frame
		t += get_process_delta_time()
	up(KEY_SPACE)
	var caught: bool = fishing.caught
	note("рыба: прогресс %.2f, фаза %s, в зоне %s" % [fishing.progress, str(fishing.phase), str(fishing.in_zone)])
	await wait(1.6)
	if fishing.is_open():
		await tap(KEY_SPACE)
	await until(func(): return not fishing.is_open(), 3.0)
	await wait(.4)
	note("рыбалка: " + ("поймали" if caught else "сорвалась"))
	return caught

# ================================================================ сценарий
func _run() -> void:
	await frames(2)
	if scenario == "lastday":
		await _handoff_last_day()
		return
	if scenario == "day13":
		await _handoff_day13()
		return
	if scenario == "memtest":
		game.start_or_resume()
		await frames(5)
		game.photo.has_camera = true
		await _make_memories()
		get_tree().quit()
		return
	if scenario == "day13test":
		await _handoff_day13()
		var c = game.campaign
		c.open_code()
		note("код 314: %s" % str(c.submit_code("314")))
		note("путевой лист: %s" % str(c.intercept("ship_helm")))
		status()
		await wait(2.0)
		note("ночь: %s, %s" % [str(c.state.night), game.campaign.entry().night.kind])
		c.state.day_clock = 74.0
		await until(func(): return bool(c.state.night), 30.0)
		note("ночь началась: %s, обрыв %s, маяк %s" % [str(c.state.night), str(c.state.blackout), str(game.lighthouse_on)])
		note("генератор: %s, выбор открыт %s" % [str(c.intercept("beacon")), str(game.lore.choice_open())])
		game.lore.choose("light")
		await wait(1.0)
		note("после выбора: маяк %s, финал %s" % [str(game.lighthouse_on), str(game.finished)])
		c.confirm_night_radio()
		note("радио: событие %s" % str(c.state.event_done))
		for k in 8:
			await wait(10.0)
			note("ночь: часы %.1f, здоровье %d, завершено %s, фонарь %s, масло %d, событие %s, «%s», день %d" % [float(c.state.night_clock), int(game.health), str(game.finished), str(game.player.lantern_on), int(game.lantern_oil), str(c.state.event_done), c.prep_missing(), game.day])
		status()
		get_tree().quit()
		return
	build_nav()
	match scenario:
		"probe":
			await wait(6.0)
		"fish":
			await _debug_start()
			await go(station("fish").global_position + Vector3(-.3, 0, 0), true, .7, "причал")
			for i in 3:
				await fish_once()
		"pier":
			await _debug_start()
			game.day = 2
			game.hour = 10.0
			await frames(5)
			note("рыбалка у %s" % str(station("fish").global_position))
			await go(Vector3(20.8, 1, 5.35), true, .4, "к причалу")
			await walk_straight(Vector3(24.3, 1, 5.35), .3, 6.0)
			note("на причале: поз %s, рядом с Валентиной %s, видна %s" % [str(pos().snapped(Vector3.ONE * .1)), str(game.npc.near()), str(game.npc.visible)])
		"navdump":
			await _debug_start()
			var r: PackedStringArray = OS.get_environment("NAVBOX").split(",")
			var x0 := float(r[0]); var x1 := float(r[1]); var z0 := float(r[2]); var z1 := float(r[3])
			for iz in range(int((z0 - NAV_MIN.y) / NAV_STEP), int((z1 - NAV_MIN.y) / NAV_STEP)):
				var line := ""
				for ix in range(int((x0 - NAV_MIN.x) / NAV_STEP), int((x1 - NAV_MIN.x) / NAV_STEP)):
					var c := Vector2i(ix, iz)
					line += ("%d" % clampi(int((float(nav[c]) - .6) * 10), 0, 9)) if nav.has(c) else ("~" if game.night_raids.ground_at(_cell_pos(c)) == null else "#")
				note("z=%5.1f %s" % [NAV_MIN.y + iz * NAV_STEP, line])
			note("x от %.1f шаг %.1f" % [NAV_MIN.x + int((x0 - NAV_MIN.x) / NAV_STEP) * NAV_STEP, NAV_STEP])
		"door":
			await _debug_start()
			game.barricade_built = true
			game.build_barricade()
			await frames(5)
			build_nav()
			var rows := []
			for iz in range(int((0.0 - NAV_MIN.y) / NAV_STEP), int((8.0 - NAV_MIN.y) / NAV_STEP)):
				var line := ""
				for ix in range(int((1.0 - NAV_MIN.x) / NAV_STEP), int((11.0 - NAV_MIN.x) / NAV_STEP)):
					var c := Vector2i(ix, iz)
					var w := _cell_pos(c)
					if flat(w, game.building_interiors.exit_at("cabin")) < .4:
						line += "D"
					else:
						line += ("%d" % clampi(int((float(nav[c]) - .6) * 10), 0, 9)) if nav.has(c) else "#"
				rows.append("z=%5.1f %s" % [NAV_MIN.y + iz * NAV_STEP, line])
			for r in rows:
				note(r)
			note("x от %.1f шаг %.1f" % [NAV_MIN.x + int((1.0 - NAV_MIN.x) / NAV_STEP) * NAV_STEP, NAV_STEP])
			await enter_building("cabin")
			note("внутри: %s" % game.building_interiors.active)
		"samovar":
			await _debug_start()
			await enter_building("cabin")
			await go_room("cabin", Vector3(2.0, 0, -.05))
			await face(BI.ROOMS.cabin.origin + Vector3(2.72, .8, -.05))
			await press_e()
			note("самовар: чай в день %d, подсказка %s" % [game.extras.tea_day, game.hud.prompt_label.text])
			await wait(1.0)
			get_viewport().get_texture().get_image().save_png("/tmp/samovar.png")
			await go_room("cabin", Vector3(2.15, 0, .55))
			await wait(.5)
			note("у журнала: подсказка %s" % game.hud.prompt_label.text)
		"day1":
			await scene_menu_and_settings()
			await scene_day1()
			await scene_night1()
			status()
		"walk":
			await _debug_start()
			await go(Vector3(9.5, 1, 4.6), false, .9, "от хижины")
			await use_station("fuel")
			note("позиция %s" % pos())
			await enter_building("cabin")
			note("внутри: %s" % game.building_interiors.active)
		_:
			await scene_menu_and_settings()
			await scene_day1()
			await scene_night1()
			await scene_day2()
			await scene_night2()
			await scene_day3()
			await scene_final_day()
	release_all()
	note("сценарий завершён, склеек: %d" % failures)
	_write_report("done")
	await wait(1.0)
	get_tree().quit()

func _debug_start() -> void:
	game.tutorial.enabled = false
	game.start_or_resume()
	game.tutorial.stop()
	await wait(1.0)

func status() -> void:
	var exp: Dictionary = game.expedition.state
	note("  состояние: день %d %02d:%02d, топливо %d, дерево %d, камень %d, детали %d, рыба %d, еда %d, генератор %s, укрепление %s, инструменты %s, камера %s, цели %s" % [
		game.day, int(game.hour), int(fmod(game.hour, 1.0) * 60), int(game.inventory.fuel), int(game.inventory.wood), int(game.inventory.get("stone", 0)),
		int(exp.scrap), game.fish_items.size(), game.food_items.size(), str(game.lighthouse_on), str(game.barricade_built), str(exp.tools),
		str(game.photo.has_camera), str(game.campaign.entry().goals.map(func(g): return g.id + ("✓" if game.campaign.goal_done(game.campaign.entry().goals.find(g)) else "")))])

func set_day_length(seconds: float) -> void:
	# сколько реальных секунд займёт светлое время (07:00 → 19:30)
	game.hours_per_second = 0.055 * 75.0 / maxf(30.0, seconds)

# ---------------------------------------------------------------- 1. меню и настройки
func scene_menu_and_settings() -> void:
	note("заставки и меню")
	if is_instance_valid(game.splash):
		await until(func(): return not is_instance_valid(game.splash), 15.0)
	await wait(2.2)
	var hud = game.hud
	await move_cursor(Vector2(300, 560), .8)
	await wait(.6)
	await click_control(hud.settings_button)
	await until(func(): return hud.settings_panel.visible, 2.0)
	await wait(1.2)
	var panel = hud.settings_panel
	# Изображение: разрешение, качество, яркость
	await click_control(panel.resolution)
	await wait(1.4)
	var popup: PopupMenu = panel.resolution.get_popup()
	if popup.visible:
		var r := Rect2(Vector2(popup.position), Vector2(popup.size))
		await move_cursor(r.position + Vector2(r.size.x * .5, r.size.y * .62), .6)
		await wait(.7)
		await move_cursor(r.position + Vector2(r.size.x * .5, r.size.y * .3), .5)
		await wait(.5)
		popup.hide()
	await wait(.5)
	await click_control(panel.quality)
	await wait(1.3)
	var qp: PopupMenu = panel.quality.get_popup()
	if qp.visible:
		var qr := Rect2(Vector2(qp.position), Vector2(qp.size))
		await move_cursor(qr.position + Vector2(qr.size.x * .5, qr.size.y * .8), .6)
		await wait(.8)
		qp.hide()
	await wait(.4)
	await move_cursor(panel.brightness.get_global_rect().get_center(), .5)
	await wait(.6)
	await move_cursor(panel.fov.get_global_rect().get_center(), .4)
	await wait(.8)
	# Звук
	var bar: TabBar = panel.tabs.get_tab_bar()
	await click(bar.get_global_rect().position + bar.get_tab_rect(1).get_center())
	await wait(1.0)
	for s in panel.sliders:
		await move_cursor(s.get_global_rect().get_center() + Vector2(s.size.x * .2, 0), .35)
		await wait(.35)
	await click_control(panel.subtitles)
	await wait(.6)
	await click_control(panel.subtitles)
	await wait(.8)
	# Управление
	await click(bar.get_global_rect().position + bar.get_tab_rect(2).get_center())
	await wait(2.4)
	await move_cursor(Vector2(720, 420), .6)
	await wait(1.4)
	await click(bar.get_global_rect().position + bar.get_tab_rect(0).get_center())
	await wait(1.0)
	panel.close()
	await wait(1.2)
	await move_cursor(hud.difficulty_button.get_global_rect().get_center(), .5)
	await wait(1.2)
	await click_control(hud.start_button)
	await until(func(): return game.playing, 4.0)
	note("смена началась")
	set_day_length(430)
	game.target_zoom = 22.0
	await wait(1.0)
	cursor_shown = false

# ---------------------------------------------------------------- 2. день 1
func scene_day1() -> void:
	note("день 1")
	await wait(6.5)   # титр дня и радиосводка
	# обучение: пройтись и пробежаться, фонарь
	await go(Vector3(9.5, 1, 4.6), false, .9, "от хижины")
	await tap(KEY_F)
	await wait(.8)
	await tap(KEY_F)
	await wait(.6)
	await use_station("fuel")
	status()
	await wait(1.2)
	# генератор
	await use_station("beacon")
	await play_minigame()
	await wait(1.5)
	# маяк и линза
	await go(LI.OUTSIDE_DOOR, true, .7, "дверь маяка")
	await press_e()
	await until(func(): return game.lighthouse_interior.active, 3.0)
	await wait(1.6)
	await tap(KEY_SPACE)
	await wait(2.6)
	await press_e()
	await wait(4.5)
	await tap(KEY_SPACE)
	await wait(2.6)
	await press_e()
	await until(func(): return not game.lighthouse_interior.active, 3.0)
	await wait(1.0)
	# дрова и укрепление
	for i in 3:
		await use_station("wood", true)
		await wait(.9)
	await use_station("workbench")
	await wait(2.0)
	build_nav()   # баррикада у крыльца меняет проходы
	status()
	# хозяйство: табличка Hay Day, огород
	await go(game.extras.SIGN_AT + Vector3(.8, 0, .9), true, .6, "табличка фермы")
	await press_e()
	await wait(4.5)
	await tap(KEY_E)
	await wait(.8)
	await use_station("rain_barrel", false)
	await wait(1.0)
	await use_station("bed_1", false)
	await wait(1.0)
	await press_e()
	await wait(1.2)
	# фотограмметрия на берегу
	await go(game.extras.shell_beach_point() + Vector3(-.6, 0, -.4), true, .6, "раковина")
	await press_e()
	await wait(1.5)
	if game.viewer.visible:
		var c: Vector2 = Vector2(720, 380)
		await move_cursor(c, .5)
		_mouse_button(MOUSE_BUTTON_LEFT, true)
		await move_cursor(c + Vector2(220, 40), 1.2)
		await move_cursor(c + Vector2(-140, -30), 1.4)
		_mouse_button(MOUSE_BUTTON_LEFT, false)
		await wheel(true, 3)
		await wait(2.5)
		await tap(KEY_ESCAPE)
		cursor_shown = false
	await wait(.8)
	# рыбалка: три рыбы (одну пожарим, две — на обмен Валентине)
	await go(station("fish").global_position + Vector3(-.3, 0, 0), true, .7, "причал")
	var caught := 0
	for attempt in 6:
		if caught >= 4:
			break
		if await fish_once():
			caught += 1
		await wait(.6)
	# кухня: костёр/печь, жарка, еда
	await use_station("cook")
	await play_minigame()
	await wait(1.0)
	await tap(KEY_R)
	await wait(1.5)
	status()
	# хижина: журнал смены, журнал, плакат, граммофон, шкаф
	await enter_building("cabin")
	await go_room("cabin", Vector3(1.75, 0, 1.0))
	await press_e()
	await wait(1.6)
	await tap(KEY_J)
	await wait(2.2)
	await tap(KEY_RIGHT)
	await wait(1.6)
	await tap(KEY_J)
	await wait(.8)
	await go_room("cabin", Vector3(-.05, 0, -1.05))
	await press_e()
	await wait(5.0)
	await tap(KEY_E)
	await wait(.8)
	await go_room("cabin", Vector3(-1.85, 0, 1.4))
	await press_e()
	note("граммофон: играет %s" % str(is_instance_valid(game.extras.record_player) and game.extras.record_player.playing))
	await wait(3.0)
	# самовар у печи — «скрепа»: чай +рассудок
	await go_room("cabin", Vector3(2.0, 0, -.05))
	await face(BI.ROOMS.cabin.origin + Vector3(2.72, .8, -.05))
	await press_e()
	note("самовар: чай в день %d" % game.extras.tea_day)
	await wait(3.5)
	await go_room("cabin", Vector3(-1.8, 0, .5))
	await press_e()
	await wait(3.5)
	if game.viewer.visible:
		await tap(KEY_ESCAPE)
	await wait(.6)
	# обучение: шаги снаружи → шкаф → задержать дыхание
	await go_room("cabin", Vector3(.7, 0, -1.35))
	await until(func(): return game.tutorial.current() == "hide", 6.0)
	note("обучение: шаг %s, фаза %s" % [game.tutorial.current(), game.tutorial.phase])
	await wait(2.0)
	await press_e()
	await until(func(): return game.hunter.hiding(), 2.0)
	await wait(2.5)
	await until(func(): return game.tutorial.phase == "hold", 6.0)
	down(KEY_SPACE)
	await until(func(): return game.tutorial.phase == "leave", 6.0)
	note("шкаф: прятался %s, фаза %s" % [str(game.hunter.hiding()), game.tutorial.phase])
	await wait(.8)
	up(KEY_SPACE)
	await wait(1.5)
	await press_e()
	await wait(1.0)
	# обучение: сигнальная ракета снаружи
	await exit_building()
	await until(func(): return is_instance_valid(game.tutorial.flare_shadow), 4.0)
	await wait(1.5)
	if is_instance_valid(game.tutorial.flare_shadow):
		await face(game.tutorial.flare_shadow.global_position)
	await tap(KEY_X)
	note("ракета: шаг обучения %s" % game.tutorial.current())
	await wait(4.0)
	# к ночи: снова в хижину, к койке
	await enter_building("cabin")
	await go_room("cabin", game.building_interiors.actions["shelter"] - BI.ROOMS.cabin.origin)
	if not game.player.lantern_on:
		await tap(KEY_F)
	await press_e()
	await until(func(): return game.campaign.state.night, 4.0)
	note("ночь началась: %s" % str(game.campaign.state.night))
	status()

# ---------------------------------------------------------------- 3. ночь 1
func scene_night1() -> void:
	note("ночь 1")
	set_day_length(75)   # ночные часы идут в обычном темпе
	await wait(2.5)
	await go_room("cabin", game.building_interiors.actions["radio"] - BI.ROOMS.cabin.origin)
	await until(func(): return float(game.campaign.state.night_clock) >= 2.2, 4.0)
	await press_e()
	await wait(.2)
	note("радио: поз %s, прячется %s, часы %.1f, сообщение «%s»" % [str((pos() - BI.ROOMS.cabin.origin).snapped(Vector3.ONE * .01)), str(game.hunter.hiding()), float(game.campaign.state.night_clock), game.message])
	await wait(7.5)
	if not game.player.lantern_on:
		await tap(KEY_F)
	await go_room("cabin", Vector3(-1.3, 0, -1.3))
	await wait(6.0)
	note("у окна: часы %.1f, фонарь %s, событие %s, прячется %s" % [float(game.campaign.state.night_clock), str(game.player.lantern_on), str(game.campaign.state.event_done), str(game.hunter.hiding())])
	await until(func(): return float(game.campaign.state.night_clock) >= float(game.campaign.entry().night.seconds), 20.0)
	await go_room("cabin", game.building_interiors.actions["shelter"] - BI.ROOMS.cabin.origin)
	await press_e()
	await wait(.3)
	note("ночь 1: часы %.1f/%s, событие %s, маршрут %s, сообщение «%s»" % [float(game.campaign.state.night_clock), str(game.campaign.entry().night.seconds), str(game.campaign.state.event_done), str(game.campaign.state.first_route), game.message])
	await until(func(): return game.day == 2, 8.0)
	await wait(1.0)

# ---------------------------------------------------------------- 4. день 2
func scene_day2() -> void:
	note("день 2")
	set_day_length(300)
	await wait(6.0)
	await exit_building()
	# рюкзак и карта острова: интерфейс
	await tap(KEY_B)
	await wait(3.0)
	await tap(KEY_B)
	await wait(.8)
	await tap(KEY_M)
	await wait(3.5)
	await tap(KEY_M)
	await wait(.8)
	# склад на севере: инструменты, детали, фотоаппарат
	await use_station("tools")
	await wait(2.0)
	await use_station("scrap")
	await wait(1.0)
	if game.hud.salvage.visible:
		await _salvage()
	await use_station("scrap")
	await wait(1.0)
	if game.hud.salvage.visible:
		await _salvage()
	await use_station("camera", false)
	await wait(2.5)
	status()
	# радуга над морем (фото-момент) — снимок и селфи
	await until(func(): return not game.photo.moment.is_empty(), 25.0)
	await take_photo_of(game.photo.moment, true)
	# каменоломня
	await use_station("quarry")
	await play_minigame(40.0)
	await wait(1.0)
	# укрепление камнем/деревом: ещё дрова и стена у хижины
	for i in 3:
		await use_station("wood", true)
		await wait(.8)
	await use_station("fort_nw", false)
	await wait(1.5)
	build_nav()
	status()
	# Валентина у восточного причала
	await go(Vector3(20.8, 1, 5.35), true, .4, "к причалу Валентины")
	await walk_straight(Vector3(24.0, 1, 5.35), .3, 6.0)
	await until(func(): return game.npc.visible, 5.0)
	await press_e()
	await until(func(): return game.npc.is_open(), 3.0)
	await _dialogue([2, 0, 1, 1, 1])   # про прежнего смотрителя → обмен: три рыбы на канистру
	await wait(1.0)
	status()
	# канистра от Валентины — в генератор маяка
	await use_station("beacon")
	await play_minigame()
	await wait(1.0)
	note("маяк к ночи: %s" % str(game.lighthouse_on))
	# к вечеру — к хижине, генератор и фонарь
	await go(Vector3(6.5, 1, 4.3), true, .8, "к хижине на ночь")
	if not game.player.lantern_on:
		await tap(KEY_F)
	set_day_length(40)
	await until(func(): return game.campaign.state.night, 60.0)

## Диалог: ждём, пока реплика допечатается, и выбираем ответы по номерам (1..4 → индекс 0..3).
func _dialogue(picks: Array) -> void:
	var npc = game.npc
	for pick in picks:
		if not npc.is_open():
			return
		await until(func(): return npc.typed >= npc.full_text.length(), 12.0)
		await wait(1.6 if npc.voice.playing else 1.0)
		await until(func(): return not npc.voice.playing, 9.0)
		await wait(.4)
		var label: Label = npc.choice_labels[int(pick)]
		if label.visible:
			await click_control(label)
		else:
			await tap(KEY_1 + int(pick))
	await until(func(): return not npc.is_open(), 6.0)
	cursor_shown = false

func _salvage() -> void:
	var s = game.hud.salvage
	var t := 0.0
	while s.visible and t < 15:
		if s.has_method("ready") and s.ready():
			await tap(KEY_SPACE)
		else:
			await tap(KEY_SPACE)
			await wait(.5)
		t += .6
	await wait(.5)

## Фото-режим: навести видоискатель на момент, снять, затем селфи.
func take_photo_of(spec: Dictionary, selfie: bool) -> void:
	if spec.is_empty():
		return
	note("фото: " + str(spec.get("title", "")))
	await tap(KEY_P)
	await until(func(): return game.photo.active, 2.0)
	await wait(1.0)
	var photo = game.photo
	var target: Vector3 = spec.at
	var head: Vector3 = pos() + Vector3(0, 1.55, 0)
	var d := target - head
	var want_yaw := atan2(d.x, d.z)
	var want_pitch := atan2(d.y, Vector2(d.x, d.z).length())
	for i in 50:
		var dy := angle_difference(photo.yaw, want_yaw)
		var dp: float = want_pitch - photo.pitch
		if absf(dy) < .01 and absf(dp) < .01:
			break
		var rel := Vector2(-dy, -dp) / (.0035 * float(game.preferences.mouse_sensitivity)) * .18
		var e := InputEventMouseMotion.new()
		e.relative = rel
		e.position = _window_pos(Vector2(720, 450))
		Input.parse_input_event(e)
		await get_tree().process_frame
	await wait(.8)
	await wheel(true, 2)
	await wait(.8)
	await tap(KEY_SPACE)
	await wait(2.2)
	if selfie:
		await tap(KEY_TAB)
		await wait(1.5)
		await tap(KEY_SPACE)
		await wait(2.2)
	await tap(KEY_P)
	await wait(.8)

# ---------------------------------------------------------------- 5. ночь 2
func scene_night2() -> void:
	note("ночь 2")
	set_day_length(75)
	var t := 0.0
	var hid_once := false
	var h = game.hunter
	while game.day == 2 and t < 110:
		var hunter_d: float = flat(h.body.global_position, pos()) if h.active and is_instance_valid(h.body) else 99.0
		var threat: bool = h.active and h.space.is_empty() and h.state in ["patrol", "chase", "search", "investigate"] and hunter_d < 14
		if not hid_once and (threat and t > 12 or t > 26):
			hid_once = true
			note("охотник %s в %.0f м — прячемся в шкаф" % [str(h.state), hunter_d])
			_mouse_button(MOUSE_BUTTON_RIGHT, false)
			game.lantern_beam.aim_override = Vector3.ZERO
			cursor_shown = false
			if game.building_interiors.active != "cabin":
				await enter_building("cabin")
			await go_room("cabin", Vector3(.7, 0, -1.35))
			await press_e()
			var hid: bool = await until(func(): return h.hiding(), 2.0)
			note("в шкафу: %s, охотник %s %s" % [str(hid), str(h.state), str(h.space)])
			var inside := 0.0
			while h.hiding() and game.day == 2:
				var shadow: Vector2 = h.door_shadow()
				var close: bool = h.space == "cabin" and flat(h.body.global_position, h.spots[0].at) < h.FOUND_DIST + .6
				if (shadow.x > .4 or close) and h.breath > .3:
					down(KEY_SPACE)
				else:
					up(KEY_SPACE)
				var calm: bool = not h.active or (h.space.is_empty() and h.state in ["flee", "patrol", "idle"] and flat(h.body.global_position, pos()) > 9)
				if inside > 14 and calm or inside > 30:
					break
				await get_tree().process_frame
				var dt := get_process_delta_time()
				inside += dt
				t += dt
			up(KEY_SPACE)
			note("выходим из шкафа через %.0f с: охотник %s, здоровье %d" % [inside, str(h.state), int(game.health)])
			await wait(1.0)
			if h.hiding():
				await press_e()
			await wait(.8)
			if not game.player.lantern_on:
				await tap(KEY_F)
			# снова наружу — держать свет у хижины до рассвета
			await exit_building()
			continue
		if game.building_interiors.active.is_empty():
			# выжигаем ближайшую тень лучом фонаря
			var target: Node3D = null
			var best := 13.0
			for e in game.enemies:
				if is_instance_valid(e) and not (e.has_method("is_dissolving") and e.is_dissolving()):
					var dist := flat(e.global_position, pos())
					if dist < best:
						best = dist
						target = e
			if target != null and game.player.lantern_on:
				if not cursor_shown:
					note("луч на тень в %.1f м" % best)
				var dir: Vector3 = target.global_position - pos()
				game.lantern_beam.aim_override = Vector3(dir.x, 0, dir.z)
				cursor_pos = game.camera.unproject_position(target.global_position + Vector3.UP * .8) / get_tree().root.get_final_transform().get_scale()
				cursor_shown = true
				cursor_idle = 0
				_mouse_button(MOUSE_BUTTON_RIGHT, true)
				if best > 6.5:
					steer(dir, false)
				else:
					stop_moving()
			else:
				_mouse_button(MOUSE_BUTTON_RIGHT, false)
				game.lantern_beam.aim_override = Vector3.ZERO
				if flat(pos(), Vector3(6.5, 1, 4.3)) > 2.5:
					steer(Vector3(6.5, 1, 4.3) - pos(), false)
				else:
					stop_moving()
			if not game.player.lantern_on and game.lantern_oil > 5:
				await tap(KEY_F)
		else:
			stop_moving()
		await get_tree().process_frame
		t += get_process_delta_time()
	_mouse_button(MOUSE_BUTTON_RIGHT, false)
	game.lantern_beam.aim_override = Vector3.ZERO
	stop_moving()
	note("ночь 2 итог: день %d, t %.0f, часы %.1f, событие %s, не хватает «%s»" % [game.day, t, float(game.campaign.state.night_clock), str(game.campaign.state.event_done), game.campaign.prep_missing()])
	if game.day == 2:
		if game.building_interiors.active != "cabin":
			await enter_building("cabin")
		await go_room("cabin", game.building_interiors.actions["shelter"] - BI.ROOMS.cabin.origin)
		await press_e()
	await until(func(): return game.day == 3, 20.0)
	cursor_shown = false
	await wait(1.0)

# ---------------------------------------------------------------- 6. день 3
func scene_day3() -> void:
	note("день 3")
	set_day_length(260)
	await wait(5.5)
	if not game.building_interiors.active.is_empty():
		await exit_building()
	# тюлени на восточном берегу
	await go(Vector3(16.5, 1, -9.5), true, .9, "тюлени")
	await until(func(): return String(game.photo.moment.get("id", "")) == "seals", 25.0)
	await wait(2.0)
	await take_photo_of(game.photo.moment, false)
	# радиобудка: метеосводка
	await go(game.building_interiors.exit_at("radio"), true, .6, "радиобудка")
	await press_e()
	await until(func(): return game.building_interiors.active == "radio", 3.0)
	await wait(1.2)
	await go_room("radio", Vector3(-1.75, 0, .62))
	await press_e()
	await wait(.5)
	note("сводка: осмотр %s, сообщение «%s»" % [str(game.viewer.visible), game.message])
	await wait(4.5)
	await exit_building()
	# рубка катера: портрет капитана
	await go(game.building_interiors.exit_at("ship"), true, .6, "рубка катера")
	await press_e()
	await until(func(): return game.building_interiors.active == "ship", 3.0)
	await wait(1.2)
	await go_room("ship", Vector3(-1.6, 0, -1.05))
	await press_e()
	await wait(.5)
	note("капитан: осмотр %s" % str(game.viewer.visible))
	await wait(4.0)
	if game.viewer.visible:
		await tap(KEY_ESCAPE)
	await wait(1.0)
	await exit_building()
	await wait(1.0)

# ---------------------------------------------------------------- 7. склейка → день 14 и финал
func scene_final_day() -> void:
	note("склейка: последний день")
	await fade_to(1.0, 1.2)
	release_all()
	_prepare_last_day()
	await show_caption("Прошло одиннадцать дней…", 2.2)
	await fade_to(0.0, 1.2)
	set_day_length(200)
	await wait(6.5)
	await use_station("ship_fuel")
	await wait(2.0)
	await use_station("ship_stores")
	await wait(2.0)
	# прощальное селфи у катера
	if not game.photo.moment.is_empty():
		await take_photo_of(game.photo.moment, true)
	await go(game.building_interiors.exit_at("ship"), true, .6, "к штурвалу")
	await press_e()
	await until(func(): return game.building_interiors.active == "ship" or game.expedition.sailing, 3.0)
	await wait(.8)
	if game.building_interiors.active == "ship":
		await go_room("ship", game.building_interiors.actions.get("ship_helm", BI.ROOMS.ship.origin + Vector3(0, 0, -.97)) - BI.ROOMS.ship.origin)
		await press_e()
	await until(func(): return game.expedition.sailing, 4.0)
	note("отплытие")
	await until(func(): return game.finished, 40.0)
	note("финал: завершено %s, альбом %s" % [str(game.finished), str(is_instance_valid(game.album) and game.album.visible)])
	# финальное слайд-шоу из снимков и меню концовки
	await wait(4.0)
	await until(func(): return not (is_instance_valid(game.album) and game.album.visible), 60.0)
	await wait(6.0)

## Запуск «сразу последний день» (Play_Last_Day.bat): готовим день 14 и отдаём управление игроку.
func _handoff_last_day() -> void:
	handoff = true
	cursor_shown = false
	fade.color.a = 1.0
	if is_instance_valid(game.splash):
		game.splash.queue_free()
	game.tutorial.enabled = false
	game.start_or_resume()
	game.tutorial.stop()
	await frames(3)
	game.photo.has_camera = true
	_prepare_last_day()
	game.hours_per_second = 0.055
	await frames(2)
	await fade_to(0.0, 1.0)
	note("последний день: управление у игрока")
	status()

## Запуск с 13-го (предпоследнего) дня (Play_Day13.bat): дни 1–12 считаются пройденными,
## журнал с цифрами кода заполнен. Игрок проходит день 13, последнюю ночь с выбором концовки и день 14.
func _handoff_day13() -> void:
	handoff = true
	cursor_shown = false
	fade.color.a = 1.0
	if is_instance_valid(game.splash):
		game.splash.queue_free()
	game.tutorial.enabled = false
	game.start_or_resume()
	game.tutorial.stop()
	await frames(3)
	var c = game.campaign
	var exp: Dictionary = game.expedition.state
	for flag in ["tools", "battery", "pump", "signal", "hull", "engine", "cache"]:
		exp[flag] = true
	exp.scrap = 4
	game.photo.has_camera = true
	game.inventory.fuel = 1          # +2 канистры за путевой лист = 3 для бака катера
	game.inventory.wood = 4
	game.inventory.stone = 2
	for i in 4:
		var fish: Dictionary = game.PROVISIONS.catch_for("cod", 900) if game.PROVISIONS.has_method("catch_for") else {"kind":"fish", "species":"cod", "name":"Треска", "rarity":"common", "weight":900}
		game.food_items.append(game.PROVISIONS.crafted(fish, "smoked", true))
	game.sync_provisions()
	game.clear_enemies()
	# журнал: записи прошлых смен, в том числе три цифры кода (дни 5, 8, 11)
	for d in range(1, 13):
		var shift: Dictionary = c.shifts[d - 1]
		for i in shift.goals.size():
			var id := "c:%d:%d" % [d, i]
			if not str(shift.goals[i].story).is_empty() and id not in game.journal_entries:
				game.journal_entries.append(id)
		if "n:%d" % d not in game.journal_entries:
			game.journal_entries.append("n:%d" % d)
	if "c:code" not in game.journal_entries:
		game.journal_entries.append("c:code")
	c.state.completed_days = range(1, 13)
	game.day = 13
	c.ensure_day()
	c.state.night = false
	c.state.beacon_charge = 2
	game.hour = 8.0
	game.lighthouse_on = true
	game.beacon.set_powered(true)
	game.barricade_built = true
	game.fuel_found = true
	game.health = 100
	game.hunger = 90
	game.sanity = 90
	game.player.global_position = Vector3(6.5, 1.2, 4.3)
	game.player.velocity = Vector3.ZERO
	game.camera_focus = game.player.global_position
	game.expedition.dawn()
	game.expedition.update_visuals()
	game.lighthouse_on = true
	game.beacon.set_powered(true)
	await _make_memories()
	slow_days = true
	game.min_health = 20.0
	await frames(2)
	await fade_to(0.0, 1.0)
	game.notify("День 13 · %s. %s" % [c.entry().title, c.entry().brief], 11)
	note("день 13: управление у игрока")
	status()

## Снимки «прошлых» смен для финального слайд-шоу: фото-моменты дней 2–12 и селфи у маяка.
## Снимаются за чёрной шторкой отдельной камерой (в кадр не попадает интерфейс).
const MEMORY_SHOTS := [
	{"id":"rainbow", "day":2, "hour":10.0, "stand":Vector3(19.8, 1, 5.3), "title":"Радуга над морем"},
	{"id":"seals", "day":3, "hour":11.5, "stand":Vector3(15.8, 1, -8.6), "title":"Тюлени на камнях"},
	{"id":"whale", "day":5, "hour":15.0, "stand":Vector3(18.5, 1, -17.5), "title":"Кит у горизонта", "cam":Vector3(35.0, 2.2, -27.5), "look":Vector3(48, 1.2, -34)},
	{"id":"lighthouse", "day":6, "hour":18.6, "stand":Vector3(-7.2, 1, -1.8), "title":"селфи у маяка", "selfie":true, "look":Vector3(-9, 6, -4.4)},
	{"id":"cranes", "day":9, "hour":13.0, "stand":Vector3(6.5, 1, 4.3), "title":"Журавлиный клин", "cam":Vector3(2.0, 14.0, -6.0)},
	{"id":"aurora", "day":12, "hour":19.4, "stand":Vector3(2.0, 1, -26.0), "title":"Северное сияние", "cam":Vector3(10.0, 3.0, -46.0), "look":Vector3(-6, 13, -90)},
]

func _make_memories() -> void:
	var ph = game.photo
	if fast:
		return   # без видеокарты снимать нечего
	var c = game.campaign
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 800)
	vp.world_3d = get_viewport().world_3d
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	add_child(vp)
	var cam := Camera3D.new()
	cam.fov = 55
	cam.near = .08
	cam.far = 600
	vp.add_child(cam)
	cam.current = true
	var keep_clock: float = float(c.state.day_clock)
	var STATION_SCRIPT = load("res://scripts/interactable.gd")
	STATION_SCRIPT.hide_markers = true
	c.state.dusk_warned = true
	var dir := "user://photos/%s" % ph.run_id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	for shot in MEMORY_SHOTS:
		var spec: Dictionary = {}
		for m in ph.MOMENTS:
			if m.id == shot.id:
				spec = m
		var node: Node3D = ph._build_moment(spec) if not spec.is_empty() else null
		c.state.day_clock = (float(shot.hour) - 7.0) / 12.5 * 75.0
		var g: Variant = game.night_raids.ground_at(shot.stand)
		var stand: Vector3 = (g as Vector3) if g != null else shot.stand
		game.player.global_position = stand + Vector3(0, .05, 0)
		game.player.velocity = Vector3.ZERO
		var head := stand + Vector3(0, 1.55, 0)
		var target: Vector3 = shot.get("look", spec.get("at", head + Vector3.FORWARD))
		if bool(shot.get("selfie", false)):
			var away := (target - head)
			away.y = 0
			away = away.normalized()
			game.player.get_node("Visual").rotation.y = atan2(-away.x, -away.z)
			# камера перед лицом, маяк за спиной; смотритель в нижней трети кадра
			cam.fov = 64
			cam.global_position = head - away * 1.8 + Vector3(0, .15, 0)
			cam.look_at(head + away * 1.0 + Vector3(0, .25, 0), Vector3.UP)
		else:
			cam.fov = 55
			cam.global_position = shot.get("cam", head + Vector3(0, .1, 0))
			cam.look_at(target, Vector3.UP)
		await frames(10)
		await RenderingServer.frame_post_draw
		var tex := vp.get_texture()
		var image: Image = tex.get_image() if tex != null else null
		if image != null and not image.is_empty():
			var path := "%s/photo_%02d.png" % [dir, ph.photos.size() + 1]
			image.save_png(path)
			ph.photos.append({"path":path, "caption":"День %02d · %s · %s" % [int(shot.day), ("вечер" if float(shot.hour) > 18.0 else "день"), String(shot.title)],
				"day":int(shot.day), "selfie":bool(shot.get("selfie", false)), "moment":(String(shot.id) if not spec.is_empty() else "")})
		if not spec.is_empty():
			ph.moments_done[spec.id] = "taken"
		if is_instance_valid(node):
			node.queue_free()
	STATION_SCRIPT.hide_markers = false
	ph.moment_clock = 0.0
	c.state.day_clock = keep_clock
	c.state.dusk_warned = false
	vp.queue_free()
	note("снимков в альбоме: %d" % ph.photos.size())

func _prepare_last_day() -> void:
	var c = game.campaign
	var exp: Dictionary = game.expedition.state
	for flag in ["tools", "battery", "pump", "signal", "hull", "engine", "cache"]:
		exp[flag] = true
	exp.scrap = 3
	game.inventory.fuel = 3
	game.inventory.wood = 4
	for i in 3:
		var fish: Dictionary = game.PROVISIONS.catch_for("cod", 900) if game.PROVISIONS.has_method("catch_for") else {"kind":"fish", "species":"cod", "name":"Треска", "rarity":"common", "weight":900}
		game.food_items.append(game.PROVISIONS.crafted(fish, "smoked", true))
	game.sync_provisions()
	game.hunter.clear() if game.hunter.has_method("clear") else null
	game.clear_enemies()
	if game.building_interiors.active != "":
		game.set_building_interior("")
	c.state.completed_days = range(1, c.final_night() + 1)
	c.state.clearance = true
	game.day = c.calendar_days()
	c.ensure_day()
	c.state.night = false
	game.hour = 8.0
	game.lighthouse_on = true
	game.barricade_built = true
	game.health = 100
	game.hunger = 90
	game.sanity = 85
	game.player.global_position = Vector3(-26.0, 1.4, -21.0)
	game.player.velocity = Vector3.ZERO
	game.camera_focus = game.player.global_position
	game.expedition.dawn()
	game.expedition.update_visuals()
	if game.photo.has_camera:
		game.photo.moment_clock = 30.0

# ================================================================ отчёт
func _write_report(status: String) -> void:
	var base := OS.get_executable_path().get_base_dir()
	var path := base.path_join("record_video_log.txt") if not OS.has_feature("editor") else "user://record_video_log.txt"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		f = FileAccess.open("user://record_video_log.txt", FileAccess.WRITE)
	if f != null:
		f.store_line(status)
		for line in log_lines:
			f.store_line(line)
