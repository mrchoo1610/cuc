# GARRISON - Phase 2 (alert level, duties, QRF, morale)

Spec: `PLAN.md` section "PHASE 2 - GARRISON". Code: `scripts/ai/camp_garrison.gd` (`CampGarrison`), `scripts/ai/enemy_morale.gd`
(`EnemyMorale`), duty / rout / surrender code in `scripts/ai/squad_bot.gd`, wiring in `scripts/core/raid_manager.gd`.
Tests: `tools/test_garrison.gd`. Measurements: `tools/lethality_report.gd` (`--garrison=0|1`), `tools/perf_raid.gd`.
All constants are [Unverified] starting values (tuned in Phase 5).

Everything is inert while `bot.garrison == null` (5v5 / BattleManager, or `RaidManager.use_garrison = false`).

## Alert level

`CALM -> SUSPICIOUS -> ALERT -> COMBAT`. Up immediately on a stimulus, down only by decay.

| Stimulus | Level after |
|---|---|
| GUNSHOT_SUPPRESSED (heard inside the weapon `noise_radius`), NEAR_MISS, SAW_BODY | SUSPICIOUS |
| GUNSHOT_LOUD, PATROL_MISSING | ALERT |
| TOOK_HIT (victim survives `RADIO_DELAY = 1.0 s`) | ALERT |
| CONTACT (reporter still a combatant `RADIO_DELAY = 1.0 s` after seeing a SWAT) | COMBAT |

- A SWAT that kills a bot inside 1 s (suppressed weapon, headshot) never raises the level (stealth reward).
- Decay: SUSPICIOUS -> CALM after 45 s without stimulus, ALERT -> SUSPICIOUS after 90 s. After the camp has been COMBAT once the floor is ALERT.
  COMBAT -> ALERT after 60 s without contact (not in the spec, needed so COMBAT can end; floor rule still applies).
- Heavy logic runs at 1 Hz (`POLL`), radio timers and decay every tick.

### Effects per level
- **CALM:** bots do their duty (post / patrol / sleep).
- **SUSPICIOUS:** the 2 nearest awake bots (no towers) `investigate()` the stimulus (walk at 0.65x speed, look around 6 s, back to duty); every awake bot gets a 10 s wide vision cone; barracks keep sleeping.
- **ALERT:** barrack bots `schedule_wake(5..10 s)`; the 12 barrack bots nearest the stimulus become the QRF (2 x 6) and receive intel at `last_stimulus_pos` when they wake, the rest hold a post at the nearest barrack door. Tower / gate / HQ stay on post. At ALERT+ investigators are only picked among bots without a post.
- **COMBAT:** sleeping barracks wake within 2 s. Every 2 s the last SWAT position a garrison bot actually saw (snapshot at sighting, not live) is relayed only to the camp radio net (`RADIO_NET_GROUPS` = hq, tower, plus officers) without intel; error = 3 m + 1 m per second of report age (max 12 m), reports older than 15 s are not relayed. Other bots rely on the 28 m squad shout and searching around `last_stimulus_pos` (phase 9 E1, replaced the camp-wide broadcast). Tower / gate / HQ stay on post (combat AI, covers limited to `POST_LEASH = 8 m` around the post) unless flanked (enemy behind the post within 15 m).

### Body discovery / patrol check-in (1 Hz)
- Not in COMBAT: an awake bot within 20 m, inside its view cone, with LOS (1 ray) to an unseen body reports SAW_BODY.
- A patrol member dies and nobody saw the body: after 30 s the garrison reports PATROL_MISSING at the death position.

## Duties (`SquadBot`)
- `post` (tower, gate, HQ): walk back when > 1.5 m away, face `duty_yaw`; tower / gate scan +-40 deg every 4-6 s.
- `patrol`: loop `duty_route` at `move_speed x 0.40`, pause 1.5-3 s per waypoint. The second member of a pair is placed 2.5 m behind the leader on the route and starts 1.2 s later.
- `sleep` (barrack): dormant; woken by garrison / proximity (8 m) / being shot.
- `investigate(pos)` has priority over duty. A bot with intel uses the normal combat AI; without intel it uses `_evaluate_duty()` instead of the 5v5 search. Bots without a post (QRF) search around `garrison.last_stimulus_pos` instead of the 5v5 arena midfield.
- Gunshots: a garrison bot only reports the sound. Dormant bots start a wake countdown (loud 5-10 s, suppressed inside noise radius 3-6 s). Awake bots only go for the sound once the level is ALERT+ and they have no post. The radio call after seeing a SWAT is held back until the camp is COMBAT.

## Morale (`EnemyMorale`, 4 Hz tick)
Base: conscript 40, guard 60, veteran 85, officer 90. Events: ally died <= 10 m -15, officer died -20 (once per officer), wounded -10, flanked -10 (hit from behind or two different SWAT > 90 deg apart within 3 s), camp COMBAT -5.
Continuous: suppression >= 0.6 -6/s, living officer <= 15 m +3/s (cap base), allies >= enemies visible and suppression < 0.3 +1/s (cap base).
States: `< 10` and a SWAT with LOS <= 6 m -> SURRENDER; `< 25` -> ROUT (until >= 35); `< 50` SHAKEN; else STEADY.
- **ROUT:** run to the rally point (HQ hall centre, else the camp point farthest from the nearest SWAT), only shoots a SWAT <= 8 m with LOS. Ends when at the rally point, 10 s without being shot at and morale >= 35; then `post` at the rally point. Events `routed` / `rallied`.
- **SURRENDER:** stops, drops the weapon, `disarmed = true`, crouches, overhead label `SURR`, ignored by SWAT perception (`is_combatant()` false). Event `surrendered`. Counts as neutralized.

## Blind fire (Phase 9 E2, `SquadBot._process_blind_fire`)
A garrison bot pinned in cover (suppression > 0.72 or pinned duck, threat > 5.5 m) that normally holds fire may instead
spray a 0.8-1.6 s burst at the last known threat (seen within `BLIND_FIRE_MEMORY = 6 s`): weapon held over the cover
(1.45 m) or around either edge (0.6 m), +0.12 rad spread, no reaction delay, 1-2 s pause after. Rate per profile
(`blind_fire_rate`, starts / s): conscript 0.6, guard 0.3, veteran / officer / SWAT 0. Not in 5v5 (no garrison).
Counter `blind_fire_rounds`, log event `blind_fire`. No dedicated animation (known issue).

## HUD / debug
- Line `Alert: COMBAT (t=42s) | Morale avg 48 | Rout 3 | Surr 1 | Neutralized 34/50` (t = time in the current level, Rout = bots routing now).
- Key `G`: `force_level((level + 1) % 4)`. Every level change is logged with its reason, e.g. `Alert CALM -> ALERT: GUNSHOT_LOUD by S1-2 @ (x,z)`.
- Overhead label marks: `zZ` asleep, `?` investigating, `!` has intel, `RUN` routing, `SURR` surrendered.
- Win: neutralized (dead + surrendered) >= 90 % logs `Camp neutralized (xx%)` and sets `RaidManager.camp_neutralized`.

## Deviations from the spec
- `report_stimulus(kind, pos, reporter, source = null)`: `reporter` is untyped (any node with `is_combatant()`, so tests can use stubs) and the optional `source` (shooter / dead bot) is used for the log reason.
- `Match outcome`: the existing code only logs "Camp cleared!" and never sets an outcome, so the 90 % rule also only logs and sets `camp_neutralized`; `tools/lethality_report.gd` ends a round on it.
- `t_suspicious / t_alert / t_combat` = first time the level was >= X, measured from `mark_live()`; jumping straight to COMBAT sets all three.
- Decay timers count from the later of the last stimulus and the last level change, so ALERT -> SUSPICIOUS (90 s) -> CALM takes another 45 s.
- COMBAT -> ALERT decay (60 s) was added.
- `enemies_visible` for morale is 0/1 (target seen within 1 s); `ally_died_near` is applied to every living enemy (also sleeping ones) within 10 m.
- TOOK_HIT counts for every non-lethal hit (also plate-stopped); a leg hit that makes the bot crawl returns before the hook.
- `EnemyCamp` patrol routes contain waypoints on isolated navmesh pockets (e.g. l3 seed 4242 route 0). `RaidManager` keeps only waypoints reachable from the camp centre, drops patrols with < 2 left to `post`, and starts a leader whose spawn is on a pocket at the first valid waypoint. A patrol that cannot reach its waypoint skips it after ~2.5 s.
- Patrol followers are placed 2.5 m behind the leader along the route instead of keeping the half-route-away spawn slot.
- Anim (Phase 9): surrender = `trigger_disarm()` (weapon dropped, `Disarm_Drop`), then `trigger_surrender()`: after 0.6 s the bot kneels (`SurrenderMix` -> `Crouch_Idle`) and both arms are raised by a procedural layer in `UpperBodyModifier` (`hands_up`, elbows out, forearms vertical, open hands). The layer stays active at far LOD so the pose reads from the tactical camera; it is cleared on death. Preview: `tools/anim_lab.gd -- Crouch_Idle 0.5 surr soldier smg handsup`.
- `tools/test_weapons.gd` (P1b): a heard shot now starts `_wake_delay` instead of waking at once, the test accepts either.
- `tools/lethality_report.gd`: the game-time conversion now uses `Engine.time_scale` (physics delta is scaled by it); `--speed` > 1 is not recommended for results.

## Measurements

### Lethality, l3 Garrison (50 enemies, 8 SWAT), 12 rounds, seeds 1000-1011, cap 240 s, armour profiles ON
`Godot --headless --path . --fixed-fps 60 --script res://tools/lethality_report.gd -- --rounds=12 --profiles=1 --cap=240 --garrison=0|1`
The SWAT AI is still the 5v5 search AI (no campaign tactics until Phase 3+), so these runs show the garrison behaviour, not a balanced fight.

| | BEFORE (`--garrison=0`, Phase 2a) | AFTER (`--garrison=1`) |
|---|---|---|
| Outcomes | enemy_win 12 / 12 | timeout 12 / 12 (240 s), SWAT never wiped out |
| Avg round time | 69 s | 240 s (cap) |
| SWAT alive at the end (avg of 12) | 0 / 8 | 2.8 / 8 |
| Enemy alive at the end (avg) | 41.8 / 50 | 39.6 / 50 |
| Neutralized % (dead + surrendered; BEFORE = dead only) | 16 % | 21 % (no round reached 90 %) |
| Enemy dead / SWAT dead (12 rounds) | 98 / 96 | 125 / 62 |
| Surrenders | n/a | 10 (rounds with surrender: 5 of 12) |
| Routs (rout events, a bot can rout more than once) | n/a | 387 (24-43 per round) |
| t_alert (first level >= ALERT, s from live start) | n/a | avg 5.2 s (5-6 s in 12 / 12 rounds) |
| t_combat (first CONTACT confirmed) | n/a | avg 5.2 s (12 / 12 rounds) |
| QRF sent | n/a | 12 per round (144 total, cap 12) |
| Bodies discovered | n/a | 29 in 12 rounds |
| Hits-to-death ratio SWAT / enemy | 1.53 | 1.70 |

Reading: t_alert == t_combat because the SWAT AI opens fire at 4 s (`OPENING_FIRE_DELAY`) in sight of the outer posts and a confirmed contact follows 1 s later; the stealth path (SUSPICIOUS / ALERT without COMBAT) is covered by `tools/test_garrison.gd` (scenes 4-6), not by this AI. Without a garrison the whole camp charges the SWAT and wins in about a minute; with it the posts, the 12-man QRF and the routing bots keep the SWAT alive longer but nobody finishes the camp inside 240 s.

### Performance (`tools/perf_raid.gd`, l3, 58 bots, this machine, same session; noisy, other load on the machine)
| | preview FPS | live first 10 s | live 30-40 s | physics ms live |
|---|---|---|---|---|
| uncapped, garrison ON | 117 | 62 | 58 | 14.5 / 15.1 |
| uncapped, garrison OFF (`--no-garrison`) | 91 | 58 | 47 | 26.1 / 15.9 |
| vsync, garrison ON (3 runs) | 58-60 | 47.6-56.8 | 38.4-58.3 | 16-17 / 14-21 |
| vsync, garrison OFF | 59.9 | 47.2 | 33.5 | 25.2 / 18.6 |
Garrison poll cost (`get_stats()`): avg 0.085-0.090 ms, max 0.21-0.26 ms per poll at 1 Hz (limit 0.3 ms). Phase 2a numbers in `docs/PERF_RAID.md` (preview 124, live 84 / 62 uncapped) were measured on a faster machine state; in the same session the garrison build is not slower than the build with the garrison off. The l3 live FPS target (>= 60 vsync) was not reproducibly met in any of the runs of this session, with or without the garrison.

### Tests
`tools/test_garrison.gd` (windowed, `Engine.time_scale = 2`): 290 checks, 0 failed. `test_armor`, `test_weapons` (updated, see deviations), `test_camp`, `test_anim_suite`, `validate_anims` pass.
