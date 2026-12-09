extends Node3D
## Тюлень (пятнистый нерпа-ларга), собранный кодом: веретенообразное тело с приподнятой
## грудью, голова на шее (поворачивается отдельно), передние и задние ласты, глаза, нос,
## вибриссы. Пятнистая окраска — вершинными цветами. Покой: дыхание, голова оглядывается,
## задние ласты покачиваются; иногда тюлень «потягивается», поднимая голову и хвост.
## v1.3.3: заменил сферы-«камни» в фото-моменте и на восточном берегу.

const LENGTH := 1.55
const RINGS := 22
const SIDES := 18

var rng := RandomNumberGenerator.new()
var head: Node3D
var tail: Node3D
var body: MeshInstance3D
var clock := 0.0
var look_target := 0.0
var look_clock := 0.0
var stretch_clock := 0.0
var stretch := 0.0
var base_color := Color("6b6e70")

## t — от хвоста (0) к носу (1). Радиус сечения и подъём оси.
static func radius(t: float) -> float:
	var points := [[0.0, .05], [.08, .12], [.2, .21], [.42, .29], [.6, .27], [.72, .2], [.8, .15], [.88, .145], [.95, .1], [1.0, .035]]
	for i in points.size() - 1:
		var a: Array = points[i]
		var b: Array = points[i + 1]
		if t <= float(b[0]):
			var k := (t - float(a[0])) / (float(b[0]) - float(a[0]))
			k = k * k * (3.0 - 2.0 * k)
			return lerpf(float(a[1]), float(b[1]), k)
	return .035

static func spine(t: float) -> Vector3:
	# тело лежит, грудь и голова приподняты
	var z := (0.5 - t) * LENGTH
	var r := radius(t)
	var lift := 0.0
	if t > .55:
		var k := (t - .55) / .45
		lift = k * k * .34
	return Vector3(0, r * .82 + lift, z)

func build(seed: int, tint := Color("6b6e70")) -> void:
	rng.seed = seed
	base_color = tint.lerp(Color("8a8679"), rng.randf() * .35)
	name = "Seal"
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = .42
	mat.metallic_specular = .6
	mat.rim_enabled = true
	mat.rim = .25
	body = MeshInstance3D.new()
	body.name = "Body"
	body.mesh = _loft(0.0, .8, mat, Vector3.ZERO, true, false)
	add_child(body)
	# голова на шее: отдельный узел с центром вращения у шеи
	head = Node3D.new()
	head.name = "Head"
	head.position = spine(.78)
	add_child(head)
	var head_mesh := MeshInstance3D.new()
	head_mesh.name = "HeadMesh"
	head_mesh.mesh = _loft(.7, 1.0, mat, -spine(.78), false, true)
	head.add_child(head_mesh)
	_face(mat)
	# передние ласты
	for side in [-1.0, 1.0]:
		var flipper := _flipper(Vector3(.17, .035, .28), Color(base_color.darkened(.25)))
		flipper.position = spine(.6) + Vector3(side * .26, -.13, .02)
		flipper.rotation = Vector3(.15, side * .55, side * .5)
		add_child(flipper)
	# задние ласты — веером на хвосте
	tail = Node3D.new()
	tail.name = "Tail"
	tail.position = spine(.02)
	add_child(tail)
	for side in [-1.0, 1.0]:
		var hind := _flipper(Vector3(.12, .03, .3), Color(base_color.darkened(.3)))
		hind.position = Vector3(side * .07, 0, .17)
		hind.rotation = Vector3(0, side * .38, side * .2)
		tail.add_child(hind)
	stretch_clock = rng.randf_range(5, 14)
	look_clock = rng.randf_range(1, 4)

## Боковая поверхность тела между t0 и t1 (кольца по оси, эллиптические сечения).
func _loft(t0: float, t1: float, mat: Material, offset := Vector3.ZERO, cap_start := true, cap_end := true) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var rings := int(RINGS * (t1 - t0)) + 4
	var grid := []
	for i in rings + 1:
		var t := lerpf(t0, t1, float(i) / rings)
		var c := spine(t) + offset
		var r := radius(t)
		var row := []
		for j in SIDES + 1:
			var a := TAU * j / SIDES
			# эллипс: шире, чем выше; брюхо плоское
			var x := cos(a) * r * 1.12
			var y := sin(a) * r * .86
			if y < 0:
				y *= .72
			var p := c + Vector3(x, y, 0)
			row.append([p, a, t])
		grid.append(row)
	for i in rings:
		for j in SIDES:
			var quad := [grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]]
			for k in [0, 1, 2, 0, 2, 3]:
				var v: Array = quad[k]
				st.set_color(_coat(v[0], float(v[1]), float(v[2])))
				st.add_vertex(v[0])
	# торцы закрываются конусами к оси
	for end in [0, rings]:
		if end == 0 and not cap_start or end == rings and not cap_end:
			continue
		var t := lerpf(t0, t1, float(end) / rings)
		var tip := spine(t) + offset + Vector3(0, 0, (-.02 if end == rings else .02))
		for j in SIDES:
			var a: Array = grid[end][j]
			var b: Array = grid[end][j + 1]
			var tri := [tip, b[0], a[0]] if end == 0 else [tip, a[0], b[0]]
			for p in tri:
				st.set_color(_coat(p, 0.0, t))
				st.add_vertex(p)
	st.generate_normals()
	return st.commit()

## Окраска ларги: тёмная спина, светлое брюхо, тёмные пятна-кольца.
func _coat(p: Vector3, angle: float, t: float) -> Color:
	var up := sin(angle)
	var c := base_color.lerp(Color("b9b3a3"), clampf(-up * .9 + .1, 0, 1) * .55)
	c = c.darkened(clampf(up, 0, 1) * .18)
	var n := sin(p.x * 23.0 + seed_offset()) * sin(p.z * 19.0 + p.y * 7.0) + sin(p.z * 41.0 - p.x * 13.0) * .5
	if n > .82 and up > -.4:
		c = c.darkened(.42)
	if t > .9:
		c = c.darkened(.12)
	return c

func seed_offset() -> float:
	return float(rng.seed % 97) * .37

func _face(mat: Material) -> void:
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color("07090a")
	eye_mat.roughness = .08
	eye_mat.metallic_specular = 1.0
	var tip := spine(.93) - spine(.78)
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		eye.name = "Eye"
		var s := SphereMesh.new()
		s.radius = .032
		s.height = .064
		eye.mesh = s
		eye.material_override = eye_mat
		eye.position = tip + Vector3(side * .085, .06, .01)
		head.add_child(eye)
	var nose := MeshInstance3D.new()
	nose.name = "Nose"
	var ns := SphereMesh.new()
	ns.radius = .035
	ns.height = .05
	nose.mesh = ns
	nose.material_override = eye_mat
	nose.position = spine(1.0) - spine(.78) + Vector3(0, .02, -.005)
	head.add_child(nose)
	var whisker_mat := StandardMaterial3D.new()
	whisker_mat.albedo_color = Color("d8d2c2")
	whisker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for side in [-1.0, 1.0]:
		for k in 3:
			var w := MeshInstance3D.new()
			w.name = "Whisker"
			var b := BoxMesh.new()
			b.size = Vector3(.16, .004, .004)
			w.mesh = b
			w.material_override = whisker_mat
			w.position = spine(.985) - spine(.78) + Vector3(side * .09, -.005 + k * .012, .015)
			w.rotation = Vector3(0, side * (.25 + k * .12), side * (-.12 + k * .1))
			head.add_child(w)

func _flipper(size: Vector3, color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = "Flipper"
	var s := SphereMesh.new()
	s.radius = .5
	s.height = 1.0
	s.radial_segments = 12
	s.rings = 6
	m.mesh = s
	m.scale = size * 2.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = .45
	m.material_override = mat
	return m

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	clock += delta
	# дыхание
	body.scale = Vector3(1.0 + sin(clock * 1.7) * .012, 1.0 + sin(clock * 1.7) * .025, 1.0)
	# голова оглядывается
	look_clock -= delta
	if look_clock <= 0:
		look_clock = rng.randf_range(2.0, 5.5)
		look_target = rng.randf_range(-.55, .55)
	head.rotation.y = lerpf(head.rotation.y, look_target, delta * 1.6)
	# потягивание: голова и хвост вверх («банан»)
	stretch_clock -= delta
	if stretch_clock <= 0:
		stretch_clock = rng.randf_range(9, 18)
		stretch = 2.2
	stretch = maxf(0, stretch - delta)
	var arch := sin(clampf(stretch / 2.2, 0, 1) * PI) * .35
	head.rotation.x = arch + sin(clock * .6) * .04
	tail.rotation.x = -arch * .8 + sin(clock * 2.3) * .06
