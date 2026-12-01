class_name EnemyMorale
extends RefCounted
## Phase 2: pure enemy morale model (no scene access). Values are [Unverified] starting points, tuned in Phase 5.
## Events are instantaneous deltas, tick() applies the continuous terms. state() applies the surrender / rout rules.

const BASE := {"conscript": 40.0, "guard": 60.0, "veteran": 85.0, "officer": 90.0, "": 60.0}
const ROUT_BELOW := 25.0
const RALLY_ABOVE := 35.0
const SURRENDER_BELOW := 10.0
const SURRENDER_RANGE := 6.0
const SHAKEN_BELOW := 50.0
const EVENT_DELTA := {
	"ally_died_near": -15.0,
	"officer_died": -20.0,
	"wounded": -10.0,
	"flanked": -10.0,
	"camp_combat": -5.0,
}
const SUPPRESSION_DRAIN := 6.0 # per second while suppression >= SUPPRESSION_DRAIN_AT
const SUPPRESSION_DRAIN_AT := 0.6
const OFFICER_REGEN := 3.0 # per second near a living officer, up to base
const SUPERIORITY_REGEN := 1.0 # per second when allies_near >= enemies_visible and suppression < 0.3

enum State { STEADY, SHAKEN, ROUT, SURRENDER }

var value := 60.0
var base := 60.0
var routing := false # hysteresis: stays true until value >= RALLY_ABOVE


func _init(profile := "") -> void:
	base = float(BASE.get(profile, BASE[""]))
	value = base


func on_event(kind: String) -> void:
	if EVENT_DELTA.has(kind):
		value = clampf(value + float(EVENT_DELTA[kind]), 0.0, 100.0)


## ctx: suppression (0..1), near_officer (bool), allies_near (int, <= 15 m), enemies_visible (int)
func tick(delta: float, ctx: Dictionary) -> void:
	var supp := float(ctx.get("suppression", 0.0))
	var v := value
	if supp >= SUPPRESSION_DRAIN_AT:
		v -= SUPPRESSION_DRAIN * delta
	if bool(ctx.get("near_officer", false)) and v < base:
		v = minf(base, v + OFFICER_REGEN * delta)
	if supp < 0.3 and int(ctx.get("allies_near", 0)) >= int(ctx.get("enemies_visible", 0)) and v < base:
		v = minf(base, v + SUPERIORITY_REGEN * delta)
	value = clampf(v, 0.0, 100.0)


## enemy_dist_with_los: distance to the nearest enemy with line of sight (INF when none is seen).
func state(enemy_dist_with_los: float = INF) -> State:
	if value < SURRENDER_BELOW and enemy_dist_with_los <= SURRENDER_RANGE:
		return State.SURRENDER
	if routing:
		if value >= RALLY_ABOVE:
			routing = false
		else:
			return State.ROUT
	elif value < ROUT_BELOW:
		routing = true
		return State.ROUT
	if value < SHAKEN_BELOW:
		return State.SHAKEN
	return State.STEADY
