class_name ESOptimizer
extends RefCounted
## Pure (mu/mu, lambda)-Evolution Strategy optimizer.
## Supports unit-testing on unconstrained functions (e.g., 10D sphere) and [0,1]-clamped SwatDoctrine genomes.

var dim := 17
var lam := 16
var mu := 4
var sigma := 0.15
var sigma_min := 0.0005
var sigma_max := 0.45
var sigma_decay := 0.97
var clamp_unit := true

var mean := PackedFloat32Array()
var weights := PackedFloat32Array()
var best_vec := PackedFloat32Array()
var best_fitness := -INF
var generation := 0


func _init(p_dim: int = 17, p_lam: int = 16, p_mu: int = 4, p_sigma: float = 0.15, p_clamp_unit: bool = true) -> void:
	dim = maxi(1, p_dim)
	lam = maxi(2, p_lam)
	mu = clampi(p_mu, 1, lam)
	sigma = p_sigma
	clamp_unit = p_clamp_unit

	mean.resize(dim)
	mean.fill(0.5 if clamp_unit else 0.0)
	best_vec = mean.duplicate()

	weights.resize(mu)
	var w_sum := 0.0
	for i in mu:
		var w := log(float(mu) + 0.5) - log(float(i + 1))
		weights[i] = w
		w_sum += w
	for i in mu:
		weights[i] /= w_sum


func set_mean(v: PackedFloat32Array) -> void:
	var n := mini(v.size(), dim)
	for i in n:
		mean[i] = clampf(v[i], 0.0, 1.0) if clamp_unit else v[i]
	best_vec = mean.duplicate()


func ask(rng: RandomNumberGenerator) -> Array[PackedFloat32Array]:
	var pop: Array[PackedFloat32Array] = []
	for _k in lam:
		var v := PackedFloat32Array()
		v.resize(dim)
		for i in dim:
			var x := mean[i] + sigma * rng.randfn(0.0, 1.0)
			v[i] = clampf(x, 0.0, 1.0) if clamp_unit else x
		pop.append(v)
	return pop


func tell(candidates: Array[PackedFloat32Array], fitnesses: PackedFloat32Array) -> void:
	var n := mini(candidates.size(), fitnesses.size())
	if n == 0:
		return
	var order: Array[int] = []
	for i in n:
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		return fitnesses[a] > fitnesses[b]
	)

	var improved := fitnesses[order[0]] > best_fitness
	if improved:
		best_fitness = fitnesses[order[0]]
		best_vec = candidates[order[0]].duplicate()

	var new_mean := PackedFloat32Array()
	new_mean.resize(dim)
	new_mean.fill(0.0)
	var top_k := mini(mu, n)
	for k in top_k:
		var c := candidates[order[k]]
		var w := weights[k]
		for i in dim:
			new_mean[i] += w * c[i]
	for i in dim:
		mean[i] = clampf(new_mean[i], 0.0, 1.0) if clamp_unit else new_mean[i]

	# Adaptive step-size: gentle decay + slight boost if improving
	if improved:
		sigma = clampf(sigma * 0.985, sigma_min, sigma_max)
	else:
		sigma = clampf(sigma * sigma_decay, sigma_min, sigma_max)
	generation += 1
