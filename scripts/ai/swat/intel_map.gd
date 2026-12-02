class_name IntelMap
extends RefCounted
## Pure 2D grid heatmap of suspected/observed enemy density over the camp and approach zone.

var bounds := Rect2(-60.0, -50.0, 120.0, 100.0)
var cell_size := 6.0
var cols := 20
var rows := 17
var _grid: PackedFloat32Array = PackedFloat32Array()
var _snapshot: PackedFloat32Array = PackedFloat32Array()


func _init(p_bounds: Rect2 = Rect2(-60.0, -50.0, 120.0, 100.0), p_cell_size: float = 6.0) -> void:
	bounds = p_bounds
	cell_size = maxf(1.0, p_cell_size)
	cols = maxi(1, int(ceil(bounds.size.x / cell_size)))
	rows = maxi(1, int(ceil(bounds.size.y / cell_size)))
	_grid.resize(cols * rows)
	_grid.fill(0.0)
	_snapshot.resize(cols * rows)
	_snapshot.fill(0.0)


func clear() -> void:
	_grid.fill(0.0)


func _idx(pos: Vector3) -> int:
	var c := clampi(int(floor((pos.x - bounds.position.x) / cell_size)), 0, cols - 1)
	var r := clampi(int(floor((pos.z - bounds.position.y) / cell_size)), 0, rows - 1)
	return r * cols + c


func add_heat(pos: Vector3, amount: float) -> void:
	var i := _idx(pos)
	_grid[i] = maxf(0.0, _grid[i] + amount)


func set_heat(pos: Vector3, amount: float) -> void:
	_grid[_idx(pos)] = maxf(0.0, amount)


func sample(pos: Vector3) -> float:
	return _grid[_idx(pos)]


func decay(delta: float, rate: float = 0.05) -> void:
	var factor := maxf(0.0, 1.0 - rate * delta)
	for i in _grid.size():
		_grid[i] *= factor


func path_heat(points: PackedVector3Array) -> float:
	if points.is_empty():
		return 0.0
	if points.size() == 1:
		return sample(points[0])
	var total := 0.0
	var visited := {}
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var dist := Vector2(b.x - a.x, b.z - a.z).length()
		var steps := maxi(1, int(ceil(dist / (cell_size * 0.5))))
		for s in range(steps + 1):
			var t := float(s) / float(steps)
			var p := a.lerp(b, t)
			var ci := _idx(p)
			if not visited.has(ci):
				visited[ci] = true
				total += _grid[ci]
	return total


func least_dense_path(paths: Array[PackedVector3Array]) -> int:
	if paths.is_empty():
		return -1
	var best_idx := 0
	var best_heat := INF
	for i in paths.size():
		var h := path_heat(paths[i])
		if h < best_heat:
			best_heat = h
			best_idx = i
	return best_idx


func update_from_observations(swat_bots: Array, delta: float) -> void:
	decay(delta, 0.04)
	for b in swat_bots:
		if not is_instance_valid(b) or not b.has_method("is_alive") or not b.is_alive():
			continue
		if bool(b.get("_has_intel")):
			var epos: Vector3 = b.get("_last_known_enemy_pos")
			if epos != Vector3.ZERO:
				add_heat(epos, 1.2 * delta)


func total_heat() -> float:
	var s := 0.0
	for v in _grid:
		s += v
	return s


func take_snapshot() -> void:
	_snapshot = _grid.duplicate()


func change_since_snapshot() -> float:
	var diff := 0.0
	for i in _grid.size():
		diff += absf(_grid[i] - _snapshot[i])
	return diff
