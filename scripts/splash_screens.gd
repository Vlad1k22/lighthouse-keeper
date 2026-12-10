extends CanvasLayer
## v1.3.3 · Стартовые экраны перед меню: движок → команда → название игры.
## Каждый экран плавно появляется и гаснет; любая клавиша или клик пропускает текущий,
## Esc — все сразу. В тестах (headless) не показываются.
const GODOT_LOGO = preload("res://assets/ui/godot_logo.png")
const MARK = preload("res://assets/ui/lighthouse_mark.svg")
const ART = preload("res://assets/ui/boot_lighthouse.png")
const CARD_SECONDS := [2.4, 2.8, 3.2]
const FADE := .55
const GOLD := Color("dfb976")
const PAPER := Color("efe6cf")

var canvas: Control
var card := 0
var clock := 0.0
var done := false
signal finished

func _ready() -> void:
	layer = 120
	canvas = Control.new()
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.draw.connect(_draw_card)
	add_child(canvas)

func _process(delta: float) -> void:
	if done:
		return
	clock += delta
	if clock >= float(CARD_SECONDS[card]):
		next()
	canvas.queue_redraw()

func _input(event: InputEvent) -> void:
	if done:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		if event.physical_keycode == KEY_ESCAPE:
			finish()
		elif clock > .25:
			next()
	elif event is InputEventMouseButton and event.pressed:
		get_viewport().set_input_as_handled()
		if clock > .25:
			next()

func next() -> void:
	card += 1
	clock = 0.0
	if card >= CARD_SECONDS.size():
		finish()

func finish() -> void:
	if done:
		return
	done = true
	finished.emit()
	queue_free()

func _alpha() -> float:
	var length: float = CARD_SECONDS[card]
	return clampf(minf(clock / FADE, (length - clock) / FADE), 0.0, 1.0)

func _draw_card() -> void:
	if done:
		return
	var view := canvas.size
	var a := _alpha()
	var font := ThemeDB.fallback_font
	canvas.draw_rect(Rect2(Vector2.ZERO, view), Color("05090b"))
	var mid := view * .5
	match card:
		0:
			var s := minf(view.y * .26, 220.0)
			canvas.draw_texture_rect(GODOT_LOGO, Rect2(mid - Vector2(s, s) * .5 - Vector2(0, 40), Vector2(s, s)), false, Color(1, 1, 1, a))
			canvas.draw_string(font, Vector2(0, mid.y + s * .5 + 10), "СДЕЛАНО НА GODOT ENGINE 4.7", HORIZONTAL_ALIGNMENT_CENTER, view.x, 26, Color(PAPER, a))
			canvas.draw_string(font, Vector2(0, mid.y + s * .5 + 44), "свободный движок с открытым кодом · godotengine.org", HORIZONTAL_ALIGNMENT_CENTER, view.x, 15, Color(.62, .66, .64, a))
		1:
			var s := minf(view.y * .22, 180.0)
			canvas.draw_texture_rect(MARK, Rect2(mid - Vector2(s, s) * .5 - Vector2(0, 70), Vector2(s, s)), false, Color(1, 1, 1, a))
			canvas.draw_string(font, Vector2(0, mid.y + s * .5 - 30), "КОМАНДА ИУК2-53Б", HORIZONTAL_ALIGNMENT_CENTER, view.x, 34, Color(GOLD, a))
			canvas.draw_string(font, Vector2(0, mid.y + s * .5 + 6), "МГТУ им. Н. Э. Баумана · Калужский филиал", HORIZONTAL_ALIGNMENT_CENTER, view.x, 18, Color(PAPER, a))
			canvas.draw_string(font, Vector2(0, mid.y + s * .5 + 40), "представляет", HORIZONTAL_ALIGNMENT_CENTER, view.x, 16, Color(.62, .66, .64, a))
		2:
			var art := Vector2(ART.get_width(), ART.get_height())
			var k := maxf(view.x / art.x, view.y / art.y) * (1.0 + clock * .015)
			var size := art * k
			canvas.draw_texture_rect(ART, Rect2(mid - size * .5, size), false, Color(1, 1, 1, a * .85))
			canvas.draw_rect(Rect2(Vector2(0, view.y * .62), Vector2(view.x, view.y * .38)), Color(0, 0, 0, .45 * a))
			canvas.draw_string(font, Vector2(0, view.y * .74), "СМОТРИТЕЛЬ МАЯКА", HORIZONTAL_ALIGNMENT_CENTER, view.x, 54, Color(PAPER, a))
			canvas.draw_string(font, Vector2(0, view.y * .74 + 44), "ПУТЬ С ОСТРОВА", HORIZONTAL_ALIGNMENT_CENTER, view.x, 22, Color(GOLD, a))
	canvas.draw_string(font, Vector2(0, view.y - 24), "любая клавиша — дальше · Esc — пропустить", HORIZONTAL_ALIGNMENT_CENTER, view.x, 13, Color(.5, .54, .52, .7 * a))
