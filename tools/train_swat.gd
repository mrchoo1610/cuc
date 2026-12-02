extends SceneTree
## Multi-process (mu/mu, lambda)-Evolution Strategy trainer for SwatDoctrine.
##   Godot --headless --path . --script res://tools/train_swat.gd -- --generations=10 --jobs=4 --k=4 --curriculum=auto

var _generations := 10
var _jobs := 4
var _k_seeds := 4
var _lam := 8
var _mu := 3
var _cap := 180.0
var _speed := 4.0
var _curriculum := "auto"
var _preset := 0
var _base_seed := 5000


func _init() -> void:
	_parse_args()
	call_deferred("_run")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--generations="):
			_generations = maxi(1, int(a.substr(14)))
		elif a.begins_with("--jobs="):
			_jobs = maxi(1, int(a.substr(7)))
		elif a.begins_with("--k="):
			_k_seeds = maxi(1, int(a.substr(4)))
		elif a.begins_with("--lam="):
			_lam = maxi(2, int(a.substr(6)))
		elif a.begins_with("--mu="):
			_mu = maxi(1, int(a.substr(5)))
		elif a.begins_with("--cap="):
			_cap = float(a.substr(6))
		elif a.begins_with("--speed="):
			_speed = maxf(1.0, float(a.substr(8)))
		elif a.begins_with("--curriculum="):
			_curriculum = a.substr(13)
		elif a.begins_with("--preset="):
			_preset = int(a.substr(9))


func _run() -> void:
	var ts := Time.get_datetime_string_from_system().replace(":", "-")
	var run_dir := "res://training/runs/%s" % ts
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(run_dir))

	var es := ESOptimizer.new(SwatDoctrine.dim(), _lam, _mu, 0.15, true)
	var base_doc := ResourceLoader.load("res://training/baseline_doctrine.tres") as SwatDoctrine
	if base_doc != null:
		es.set_mean(base_doc.to_vector())

	var rng := RandomNumberGenerator.new()
	rng.seed = _base_seed

	var cur_preset := 0 if _curriculum == "auto" else clampi(_preset, 0, 3)
	var streak := 0
	var csv_lines: Array[String] = ["gen,preset,best_fitness,mean_fitness,sigma,win_rate"]

	print("TRAIN_SWAT: gens=%d lam=%d mu=%d k=%d jobs=%d curriculum=%s dir=%s" % [_generations, _lam, _mu, _k_seeds, _jobs, _curriculum, run_dir])

	for g in _generations:
		var pop := es.ask(rng)
		var seeds: Array[int] = []
		for si in _k_seeds:
			seeds.append(_base_seed + g * 100 + si)

		var eval_res := _eval_population(pop, seeds, cur_preset, run_dir, g)
		var fitnesses: PackedFloat32Array = eval_res["fitnesses"]
		var win_rate := float(eval_res["win_rate"])
		var mean_fit := float(eval_res["mean_fit"])
		es.tell(pop, fitnesses)

		var best_doc := SwatDoctrine.from_vector(es.best_vec)
		ResourceSaver.save(best_doc, "res://training/best_doctrine.tres")
		ResourceSaver.save(best_doc, "%s/best_gen_%03d.tres" % [run_dir, g])

		var gen_log := {
			"gen": g,
			"preset": cur_preset,
			"best_fitness": es.best_fitness,
			"mean_fitness": mean_fit,
			"sigma": es.sigma,
			"win_rate": win_rate,
			"best_vec": Array(es.best_vec),
		}
		var gf := FileAccess.open("%s/gen_%03d.json" % [run_dir, g], FileAccess.WRITE)
		if gf != null:
			gf.store_string(JSON.stringify(gen_log, "\t"))
			gf.close()

		csv_lines.append("%d,%d,%.2f,%.2f,%.4f,%.3f" % [g, cur_preset, es.best_fitness, mean_fit, es.sigma, win_rate])
		print("Gen %02d [L%d]: best=%.2f mean=%.2f win=%.1f%% sigma=%.4f" % [g, cur_preset + 1, es.best_fitness, mean_fit, win_rate * 100.0, es.sigma])

		# Curriculum advancement
		if _curriculum == "auto" and cur_preset < 2:
			if mean_fit > 45.0:
				streak += 1
				if streak >= 3:
					cur_preset += 1
					streak = 0
					print("Curriculum advanced to L%d!" % (cur_preset + 1))
			else:
				streak = 0

	var cf := FileAccess.open("%s/history.csv" % run_dir, FileAccess.WRITE)
	if cf != null:
		cf.store_string("\n".join(csv_lines))
		cf.close()
	print("TRAIN_SWAT: DONE -> res://training/best_doctrine.tres")
	quit(0)


func _eval_population(pop: Array[PackedFloat32Array], seeds: Array[int], preset: int, run_dir: String, gen: int) -> Dictionary:
	var godot_exe := OS.get_executable_path()
	var tasks: Array[Dictionary] = []
	for ci in pop.size():
		var doc_path := "%s/tmp_gen%d_c%d.tres" % [run_dir, gen, ci]
		ResourceSaver.save(SwatDoctrine.from_vector(pop[ci]), doc_path)
		for si in seeds.size():
			var out_path := "%s/tmp_gen%d_c%d_s%d.json" % [run_dir, gen, ci, si]
			tasks.append({
				"ci": ci,
				"si": si,
				"doc_path": ProjectSettings.globalize_path(doc_path),
				"out_path": ProjectSettings.globalize_path(out_path),
				"seed": seeds[si],
				"pid": -1,
				"done": false,
			})

	var next_idx := 0
	var active: Array[Dictionary] = []
	while next_idx < tasks.size() or not active.is_empty():
		while active.size() < _jobs and next_idx < tasks.size():
			var t := tasks[next_idx]
			next_idx += 1
			var args := PackedStringArray([
				"--headless", "--path", ".", "--fixed-fps", "30",
				"-s", "res://tools/run_scenario.gd", "--",
				"--doctrine=%s" % t["doc_path"],
				"--preset=%d" % preset,
				"--seed=%d" % int(t["seed"]),
				"--cap=%.1f" % _cap,
				"--speed=%.1f" % _speed,
				"--out=%s" % t["out_path"],
			])
			t["pid"] = OS.create_process(godot_exe, args, false)
			active.append(t)

		OS.delay_msec(120)
		for i in range(active.size() - 1, -1, -1):
			var t := active[i]
			var pid := int(t["pid"])
			if pid <= 0 or not OS.is_process_running(pid):
				t["done"] = true
				active.remove_at(i)

	var sums := PackedFloat32Array()
	sums.resize(pop.size())
	sums.fill(0.0)
	var counts := PackedInt32Array()
	counts.resize(pop.size())
	counts.fill(0)
	var wins := 0
	var total := 0

	for t in tasks:
		var f := FileAccess.open(t["out_path"], FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				var d := parsed as Dictionary
				var ci := int(t["ci"])
				sums[ci] += float(d.get("fitness", -100.0))
				counts[ci] += 1
				if bool(d.get("win", false)):
					wins += 1
				total += 1
		DirAccess.remove_absolute(t["out_path"])

	for ci in pop.size():
		var dp := ProjectSettings.globalize_path("%s/tmp_gen%d_c%d.tres" % [run_dir, gen, ci])
		if FileAccess.file_exists(dp):
			DirAccess.remove_absolute(dp)

	var fitnesses := PackedFloat32Array()
	fitnesses.resize(pop.size())
	var fit_sum := 0.0
	for ci in pop.size():
		fitnesses[ci] = sums[ci] / float(maxi(1, counts[ci]))
		fit_sum += fitnesses[ci]

	return {
		"fitnesses": fitnesses,
		"mean_fit": fit_sum / float(maxi(1, pop.size())),
		"win_rate": float(wins) / float(maxi(1, total)),
	}
