extends Control
## Крупный осмотр пасхалок: картинка во весь экран поверх игры (табличка фермы, портрет капитана, плакат).
## Открывается кнопкой E рядом с предметом, закрывается E / Esc / кликом.
## v1.3.3: open_model — объёмный осмотр 3D-модели (фотограмметрия): вращается сама,
## мышью (зажать ЛКМ и вести) можно повернуть, колесо — приблизить.
const PAPER := Color("e8d9b5")
const GOLD := Color("dfb976")
var game: Node
var texture: Texture2D
var title := ""
var caption := ""
var appear := 0.0
var on_close: Callable
var stage: SubViewport
var pivot: Node3D
var stage_camera: Camera3D
var spin := 0.0
var tilt := -.35
var zoom := 1.0
var dragging := false
var model_mode := false

func setup(owner_game: Node) -> void:
	game = owner_game
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()

func open(image: Texture2D, heading: String, text: String, closed: Callable = Callable()) -> void:
	texture = image
	title = heading
	caption = text
	on_close = closed
	appear = 0.0
	show()
	game.paused = true
	game.player.enabled = false
	queue_redraw()

## Объёмный осмотр: модель в отдельном мире со своим светом.
func open_model(scene: PackedScene, heading: String, text: String, model_scale := 1.0, closed: Callable = Callable()) -> void:
	_free_stage()
	stage = SubViewport.new()
	stage.name = "ModelStage"
	stage.size = Vector2i(1024, 720)
	stage.own_world_3d = true
	stage.transparent_bg = true
	stage.msaa_3d = Viewport.MSAA_4X
	add_child(stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8fa3b0")
	env.ambient_light_energy = .55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	stage.add_child(world_env)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.6
	key.light_color = Color("fff1dc")
	key.rotation = Vector3(-.75, .6, 0)
	stage.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_energy = .9
	rim.light_color = Color("9ec9ff")
	rim.rotation = Vector3(-.2, PI + .4, 0)
	stage.add_child(rim)
	pivot = Node3D.new()
	stage.add_child(pivot)
	var model := scene.instantiate() as Node3D
	pivot.add_child(model)
	# центрировать модель и вписать в кадр
	var box := AABB()
	var first := true
	for m in model.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (m as MeshInstance3D).global_transform * (m as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	var radius := maxf(box.size.length() * .5, .01)
	model.scale = Vector3.ONE * model_scale / radius
	model.position = -box.get_center() * model.scale
	stage_camera = Camera3D.new()
	stage_camera.fov = 32
	stage_camera.position = Vector3(0, 0, 3.6)
	stage.add_child(stage_camera)
	stage_camera.current = true
	spin = 0.0
	tilt = -.35
	zoom = 1.0
	model_mode = true
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	open(stage.get_texture(), heading, text, closed)

func _free_stage() -> void:
	model_mode = false
	if is_instance_valid(stage):
		stage.queue_free()
	stage = null
	pivot = null

func close() -> void:
	if not visible:
		return
	hide()
	_free_stage()
	game.paused = false
	game.player.enabled = not game.fishing.is_open()
	game.interaction_cooldown = .35
	if on_close.is_valid():
		on_close.call()

func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode in [KEY_E, KEY_ESCAPE, KEY_SPACE, KEY_ENTER]:
			close()
	elif model_mode and event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			zoom = clampf(zoom * 1.12, .7, 2.6)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			zoom = clampf(zoom / 1.12, .7, 2.6)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			close()
	elif model_mode and event is InputEventMouseMotion and dragging:
		spin += event.relative.x * .01
		tilt = clampf(tilt + event.relative.y * .008, -1.3, 1.3)
	elif event is InputEventMouseButton and event.pressed:
		close()

func _process(delta: float) -> void:
	if visible and appear < 1.0:
		appear = minf(1.0, appear + delta * 4.5)
		queue_redraw()
	if visible and model_mode and is_instance_valid(pivot):
		if not dragging:
			spin += delta * .45
		pivot.rotation = Vector3(tilt, spin, 0)
		stage_camera.position = Vector3(0, 0, 3.6 / zoom)
		queue_redraw()

func _draw() -> void:
	if texture == null:
		return
	var view := size
	var ease := 1.0 - pow(1.0 - appear, 3.0)
	draw_rect(Rect2(Vector2.ZERO, view), Color(0.02, 0.04, 0.05, .9 * ease))
	var font := ThemeDB.fallback_font
	var room := Vector2(view.x * .78, view.y * .66)
	var image := Vector2(texture.get_width(), texture.get_height())
	var scale := minf(room.x / image.x, room.y / image.y)
	var shown := image * scale * lerpf(.92, 1.0, ease)
	var top := view.y * .07 + 44
	var at := Vector2((view.x - shown.x) * .5, top + (room.y - shown.y) * .5)
	draw_string(font, Vector2(0, view.y * .07 + 18), title, HORIZONTAL_ALIGNMENT_CENTER, view.x, 30, Color(GOLD, ease))
	draw_rect(Rect2(at - Vector2(10, 10), shown + Vector2(20, 20)), Color(0.07, 0.05, 0.03, ease) if not model_mode else Color(0.05, 0.08, 0.1, ease))
	draw_rect(Rect2(at - Vector2(10, 10), shown + Vector2(20, 20)), Color(GOLD, .55 * ease), false, 2.0)
	draw_texture_rect(texture, Rect2(at, shown), false, Color(1, 1, 1, ease))
	var text_top := top + room.y + 46
	var width := minf(980.0, view.x * .8)
	draw_multiline_string(font, Vector2((view.x - width) * .5, text_top), caption, HORIZONTAL_ALIGNMENT_CENTER, width, 19, 4, Color(PAPER, ease))
	var help := "ЛКМ + мышь — повернуть · колесо — приблизить · E / Esc / ПКМ — закрыть" if model_mode else "E / Esc / клик — закрыть"
	draw_string(font, Vector2(0, view.y - 26), help, HORIZONTAL_ALIGNMENT_CENTER, view.x, 15, Color(.7, .72, .68, .8 * ease))
