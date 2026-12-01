# FIRETEAM - Phase 3 (formation, task API, bounding overwatch, focus fire)

Spec: `PLAN.md` section "PHASE 3 - FIRETEAM". Code: `scripts/ai/swat/formation.gd` (`Formation`), `scripts/ai/swat/fireteam_leader.gd`
(`FireteamLeader`), Task API + focus fire in `scripts/ai/squad_bot.gd`, wiring / HUD / overlay in `scripts/core/raid_manager.gd`.
Tests: `tools/test_fireteam.gd`. Measurements: `tools/lethality_report.gd` (`--fireteam=0|1`), `tools/perf_raid.gd` (`--no-fireteam`).
All constants are [Unverified] starting values (tuned in Phase 5, then moved into the doctrine).

Everything is inert while `bot.fireteam == null` (enemies, 5v5 / BattleManager / demo range, or `RaidManager.use_fireteams = false`).
Not in this phase: RaidCommander / planner, skills (frag / smoke / breach), doors, Stack & Breach (Phase 4). The route of each team is a fixed
placeholder: insertion -> nearest gate -> HQ room centre.

## Rules summary

### Formation (`Formation.get_slots(type, leader_pos, heading, n, spacing)`, pure)
Slot 0 = leader. Heading is flattened to XZ (zero / non-finite -> -Z). WEDGE: arms at 35 deg behind the leader, odd slots left, even right, rank = (k+1)/2.
FILE: straight line behind. LINE: abreast, alternating left / right. STACK_LEFT / STACK_RIGHT: column behind, 0.6 m to one side, gap `max(0.9, spacing*0.35)`.
The leader snaps the slots to the navmesh (`map_get_closest_point`).

### Task API (`SquadBot`)
`TaskKind { NONE, MOVE_TO, FOLLOW_SLOT, BOUND, OVERWATCH, HOLD }`, `set_task(kind, pos, cover, face, speed_mult)`, `clear_task()`, `task_arrived()` (within 1.2 m of
`task_pos`, or in cover at `task_cover`), `took_fire_recently(sec)` (stamped in `apply_suppression` / `on_incoming_fire`).
- No intel: `_evaluate_task()` replaces `_evaluate_search_tactics()` (same place as `_evaluate_duty()`): MOVE_TO / FOLLOW_SLOT walk to `task_pos`, BOUND / OVERWATCH / HOLD take `task_cover`.
  `_process_movement` multiplies the speed by `task_speed_mult` only while there is no intel; 0 = wait. `task_face` gives the facing (formation sector, outward at the objective).
- Intel: the combat AI is unchanged (firing, reload, bandage, medic, dodge); only the cover choice follows the task (`_evaluate_task_combat`):
  BOUND goes to `task_cover` / `task_pos` and does not pick another cover (unless it is taken); OVERWATCH / HOLD stay, never flank / push, and only change cover when the current one no longer
  protects against the threat (and then only within 6 m of the old cover, 3 s cooldown).
- A task with a cover reserves it immediately in `set_task` (the leader never hands the same cover to two bots).

### FireteamLeader (4 Hz, `tick(delta)`)
- Point = first living member. `route_idx` advances when any living member is within 2.5 m of the waypoint. Last waypoint reached -> ARRIVED.
- TRAVEL: point MOVE_TO the waypoint at `travel_speed` 0.6; others FOLLOW_SLOT at 0.69 (1.0 when more than 0.7 x spacing from the slot). WEDGE outside, FILE inside the camp rect + 4 m or within 12 m of a gate.
  Cohesion: a follower farther than 2.5 x spacing from its slot stops the point (speed 0); after 6 s the straggler is ignored for 20 s. A point that does not move 0.6 m in 8 s skips the waypoint.
- BOUNDING (any member has intel or was shot at within 3 s): pairs by `FireteamLeader.split_indices(n)` (4: 0,1 / 2,3 - 3: 0,1 / 2 - 2: 0 / 1 - 1: HOLD mode). The moving pair gets BOUND to free covers 3..8 m from the pair centre,
  `dot(dir, route_heading) > 0.3`, preferring covers that protect against the nearest known threat, two covers at most 4 m apart. No cover: BOUND to a point 8 m along the route when nobody sees an enemy, otherwise HOLD.
  The other pair gets OVERWATCH (current cover, or the nearest free cover within 6 m). Swap when every BOUND member `task_arrived()` and the overwatch pair has been arrived for 1 s, or after 8 s. Never two pairs BOUND.
  Back to TRAVEL after 6 s without intel and without being shot at.
- ARRIVED: each member takes the nearest free cover within 10 m of the objective, facing outward (HOLD).
- Log lines on every mode change (`Red: TRAVEL -> BOUNDING (contact)`), `get_debug()` / `get_stats()` for HUD, overlay and tests.

### Focus fire (SWAT with a fireteam only, `_score_visible_enemy`)
+14 enemy whose target is a squad-mate and who has line of sight to him, +10 officer (meta `profile == "officer"`), +6 machine gunner (`role == SUPPORT`). Added to the existing score.

### RaidManager
`static var use_fireteams := true`; after `_spawn_swat` two leaders ("Red" = S1-*, "Blue" = S2-*) are built with a navmesh route (insertion -> nearest gate (the second team prefers another gate)
-> centre of an HQ room (nearest to the gate, the second team takes the second nearest), waypoints thinned to >= 6 m). Leaders tick at 4 Hz while `is_live`.
HUD line `Red: BOUNDING swaps 3 prog 42m | Blue: TRAVEL prog 30m`. Overlay (T): route and waypoints, formation slots (TRAVEL), BOUND target lines (yellow), OVERWATCH / HOLD markers (green), pair link (white); one ImmediateMesh redrawn at 4 Hz only while the overlay is on.

Screenshots (l2, test-like quiet start, overlay on): `docs/img/fireteam_overlay_travel.png` (Red in WEDGE, slots and route), `docs/img/fireteam_overlay.png` (Red bounding inside the camp, bound targets / overwatch markers).

## Deviations from the spec / decisions

- `can_fire_while_moving` does not exist in the code: bots already fire while moving whenever they have line of sight, so BOUND simply keeps that.
- Quiet timer for BOUNDING -> TRAVEL uses a 1 s "shot at" window (entering contact uses 3 s). With 3 s a test of "6 s after the intel is dropped" could never pass; the 6 s of quiet are unchanged.
- Overwatch pair "ready" = every member `task_arrived()` for 1 s (in cover, or standing within 1.2 m of its position when no cover is near), not strictly "in cover".
- A pair that found no cover (HOLD fallback) hands over after 3 s instead of waiting for "all BOUND members arrived" (it has none).
- Waypoints advance when any living member is near, not only the point (in BOUNDING the point is not always the front man). Mode `HOLD` is used for a lone survivor in contact (spec lists the mode but only describes the task).
- Cover candidate for OVERWATCH / HOLD is the cover the bot is *in*; a cover it is still walking to from more than 6 m is dropped (otherwise a bot ordered to HOLD kept running to a far search cover).
- Followers catch up at full speed when more than 0.7 x spacing from the slot (0.69 alone could not close the gap behind a 0.6 point).
- `NavigationAgent3D` with avoidance keeps replaying its last desired velocity when `set_velocity` is not called: for a waiting fireteam bot (speed 0, or navigation finished) `_process_movement` now calls `set_velocity(ZERO)`. Guarded by `fireteam != null`, old behaviour untouched.
- Focus fire "targets a SWAT" is `enemy._target_enemy.team == my team` plus `enemy._has_visual_los`.
- Tests put SWAT vision at 6 m and held enemies at 1 m so nothing is seen on its own; contact is simulated with `on_incoming_fire`. At the end of the contact test the held enemies are moved away, because the bounding squad had reached the gate guards.
- `lethality_report.gd`: new columns are measured the same way with the fireteam off and on: `advance` = straight-line approach of each SWAT team centroid to the camp centre (average of the two teams), `t_gate` = first time any SWAT is within 12 m of a gate, `spread` = mean distance of living members to their team centroid, `swaps` / `contact_time` from the leaders (0 when off).

## Measurements

### Lethality, l3 Garrison (50 enemies, 8 SWAT), 12 rounds, seeds 1000-1011, cap 240 s, armour profiles ON, garrison ON
`Godot --headless --path . --fixed-fps 60 --script res://tools/lethality_report.gd -- --rounds=12 --profiles=1 --garrison=1 --cap=240 --fireteam=0|1`

| | BEFORE (`--fireteam=0`, Phase 2) | AFTER (`--fireteam=1`) |
|---|---|---|
| Outcomes | enemy_win 4, timeout 8, swat_win 0 | enemy_win 1, timeout 11, swat_win 0 |
| Avg round time | 208.8 s | 236.4 s |
| SWAT alive at the end (avg of 12) | 1.75 / 8 | 3.33 / 8 |
| Enemy alive at the end (avg) | 40.5 / 50 | 36.1 / 50 |
| Neutralized % (dead + surrendered) | 19.0 % | 27.8 % (no round reached 90 %) |
| SWAT dead / enemy dead (12 rounds) | 75 / 114 | 56 / 167 |
| Hits-to-death SWAT (avg hits before dying) | 9.15 | 7.12 |
| Hits-to-death enemy | 6.21 | 6.07 |
| Ratio SWAT / enemy hits-to-death | 1.47 | 1.17 |
| Avg lifetime of a dead SWAT | 75.6 s | 143.4 s |
| Advance of a team toward the camp centre (avg) | 35.2 m | 41.6 m |
| Squad spread (mean member distance to team centroid) | 17.0 m | 5.3 m |
| Time to first SWAT within 12 m of a gate | 36.5 s (11 / 12 rounds) | 155 s (12 / 12 rounds) |
| Role swaps (both teams, per round) | n/a | 78.6 |
| Time in contact (BOUNDING / HOLD, per team per round) | n/a | 200 s |
| Surrenders / bodies discovered | 8 / 12 | 0 / 99 |
| t_combat (first confirmed contact) | 5.2 s | 74.2 s |

Reading: the squads stay together (spread 17 m -> 5 m), SWAT die less often (56 vs 75 dead, 3.3 vs 1.75 alive at the end) and kill more (167 vs 114), but nobody clears the camp in 240 s. The fireteams are much slower to reach the gates
(155 s vs 37 s): contact starts almost at once and every contact is fought as bounding overwatch in 8 m steps, 200 s of 240 s are spent in BOUNDING. The old AI ran in fast and died (4 wipes) or got stuck at the gate;
the new one is more survivable and less decisive. Hits-to-death ratio fell because SWAT now die later in longer fights (fewer, longer-lived dead), not because they are weaker. Tuning (bound length, pair timeouts, when to push) belongs to Phase 4 / 5.

### Leader cost and performance
- Leader tick (`get_stats()`, l2 / l3 runs): average 0.05-0.12 ms, worst single tick 0.37-0.55 ms (a role swap that scans the cover list). The spec target of <= 0.3 ms holds for the average, not for the worst tick.
- Cover queries: leaders reuse `EnemyCamp.get_cover_points()` and scan it only when roles swap (not per tick); bots scan it only when an unprotected OVERWATCH / HOLD bot re-picks (3 s cooldown).
- `tools/perf_raid.gd` (windowed, vsync, l3, 58 bots, same machine, noisy - other load on the machine; the BEFORE rows are `--no-fireteam`):

| run | preview FPS | live first 10 s | live 30-40 s | physics ms live | rays/s live |
|---|---|---|---|---|---|
| fireteam ON, 2 runs back to back | 59.9 / 59.9 | 59.2 / 57.2 | 56.4 / 49.3 | 15.8-15.7 / 15.6-19.2 | 377-720 / 922-1237 |
| fireteam ON, first session (4 runs) | 60.0 / 58.7 / 59.9 / 59.9 | 59.7 / 59.6 / 58.7 / 45.8 | 59.0 / 17.8 (hiccup) / 33.9 (hiccup) / 53.9 | 14-18 / 15-31 | 893-1583 |
| fireteam OFF (`--no-fireteam`, 2 runs) | 57.3 / 59.9 | 55.3 / 56.8 | 51.0 / 56.5 | 17.5-20.1 / 16.9-18.2 | 2070-2947 |

  Reading: ON is as fast as OFF within the noise (live 30-40 s 49-59 FPS vs 51-57 FPS; two of eight ON runs had a transient hiccup to 18 / 34 FPS that did not repeat). Rays per second drop to a third because the SWAT no longer run the search AI. The previous baseline was 58.4-59.9 FPS (Phase 2).

## Tests (`tools/test_fireteam.gd`, windowed, `Engine.time_scale = 2`)
Run: `Godot --path . -s res://tools/test_fireteam.gd` (about 35 s real time).
1. Formation (pure): slot count n = 1..6 for every type and 4 headings, slot 0 = leader, min distance 0.9 x spacing (STACK 0.85 m), WEDGE / FILE behind the leader, LINE abreast, STACK_LEFT / STACK_RIGHT on the correct side, zero / vertical heading without NaN.
2. Pair split 4 / 3 / 2 / 1 / 0 alive, re-split after members die (real SquadBots in the l3 scene).
3. Scene l2 travel 20 s: each team advances >= 15 m (44 m measured), average slot error <= 3 m (2.3 m), max spread <= 4 x spacing (8.3 m), mode TRAVEL.
4. Contact: BOUNDING within 0.5 s (0.20 s), >= 2 swaps in 25 s (9), never two pairs BOUND (0 / 373 samples), advance >= 5 m (+35 m), back to TRAVEL after the intel is dropped (6 s quiet).
5. Focus fire order a > b > c > d and exact bonuses; no LOS = no bonus; `fireteam == null` = unchanged score.
6. Regression: `use_fireteams = false` -> no leaders, `fireteam == null`, the search AI runs; a SWAT with a fireteam but task NONE falls back to the search AI.

Result: `RESULT: 1771 checks, 0 failed` / `TEST_FIRETEAM: PASS`.
Regression (same session): `test_garrison` 290 checks 0 failed, `test_camp` 240 / 0, `test_weapons` 521 / 0, `test_armor` 354 / 0 (windowed), `test_anim_suite` 0 failures, `validate_anims` errors=0 warnings=0 (headless).

## Known issues

- At the start of l3 live the SWAT are in contact within a few seconds (insertion points are inside the opening-fire range of the outer posts), so the TRAVEL phase of a real run is short; TRAVEL is only exercised in full by the quiet test scene.
- Crowding at the insertion point: bounders sometimes wait several seconds for the avoidance system to let them through between overwatchers (they leave on the 8 s timeout at the latest).
- After ARRIVED the teams only HOLD (no room clearing until Phase 4), so they do not hunt the remaining enemies.
- Route is a placeholder and not adapted to contact: a team in contact keeps the same route heading for its bounds (covers must be "forward").
- `BOUND` covers are not checked for navmesh reachability; an unreachable one costs the 8 s timeout.
