extends RefCounted
## Убирает мерцание (z-fighting) плоских объектов, лежащих вплотную на одной высоте:
## доски и плиты причала, площадка гавани, листы песка, травы и почвы, сегменты тропинок.
## v1.3.3: раньше меньший объект поднимался на 9 мм — этого не хватало на 16/24-битном буфере
## глубины у части видеокарт (у причала возле катера рябило). Теперь каждый перекрывающийся
## плоский слой разводится минимум на GAP, а меньший (деталь) всегда ложится поверх большего.
const FLAT := 0.45
const GAP := 0.012
const MAX_RAISE := 0.1
const SHEET_AREA := 600.0      ## м² — листы рельефа
const WINDOW := 0.03          ## грани ближе этого считаются «одной высотой»
const CELL := 6.0

static func apply(world: Node) -> int:
	var items := []
	for node in world.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null:
			continue
		var box: AABB = mesh.global_transform * mesh.get_aabb()
		# толстые коробки (основание гавани, плиты) тоже: их верхняя грань плоская
		var slab := mesh.mesh is BoxMesh and box.size.x * box.size.z > 1.0 and box.size.y < 2.5
		if (box.size.y > FLAT and not slab) or box.size.x * box.size.z < .02:
			continue
		items.append({"node":mesh, "box":box, "top":box.end.y, "area":box.size.x * box.size.z})
	# Большие листы рельефа (песок, трава, почва) почти не двигаем: их поднимаем только друг
	# относительно друга. Всё остальное — снизу вверх по исходной высоте (при равной — сначала
	# больший): порядок слоёв сохраняется, а почти совпадающие грани раздвигаются минимум на GAP,
	# мелкая деталь у листа рельефа ложится поверх него.
	for item in items:
		item.orig = float(item.top)
		item.fixed = float(item.area) > SHEET_AREA
	var order := func(a, b): return a.orig < b.orig - .0001 or absf(a.orig - b.orig) <= .0001 and a.area > b.area
	var sheets := items.filter(func(i): return i.fixed)
	var details := items.filter(func(i): return not i.fixed)
	sheets.sort_custom(order)
	details.sort_custom(order)
	var grid := {}
	var lifted := 0
	for phase in [sheets, details]:
		for item in phase:
			var box: AABB = item.box
			var keys := _cells(box)
			var floor_top := -INF
			var seen := {}
			for key in keys:
				for other in grid.get(key, []):
					if seen.has(other.node):
						continue
					seen[other.node] = true
					var diff := float(item.orig) - float(other.orig)
					if diff > WINDOW or diff < -WINDOW and not (other.fixed and not item.fixed):
						continue
					if diff < -WINDOW:
						continue
					var other_box: AABB = other.box
					var overlap := other_box.intersection(box)
					if overlap.size.x * overlap.size.z > .01:
						floor_top = maxf(floor_top, float(other.top))
			var raise := clampf(floor_top + GAP - float(item.top), 0.0, MAX_RAISE) if floor_top > -INF else 0.0
			if raise > 0:
				item.node.global_position.y += raise
				item.top = float(item.top) + raise
				item.box = AABB(box.position + Vector3(0, raise, 0), box.size)
				lifted += 1
			for key in keys:
				if not grid.has(key):
					grid[key] = []
				grid[key].append(item)
	return lifted

static func _cells(box: AABB) -> Array:
	var keys := []
	for x in range(floori(box.position.x / CELL), floori(box.end.x / CELL) + 1):
		for z in range(floori(box.position.z / CELL), floori(box.end.z / CELL) + 1):
			keys.append(Vector2i(x, z))
	return keys
