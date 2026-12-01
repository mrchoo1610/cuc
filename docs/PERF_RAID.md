# PERF_RAID - Phase 1a (58 bot, l3 Garrison, RTX 2060, windowed 1280x720)

Tool: `tools/perf_raid.gd` (windowed; `-- --novsync --profile --opt=N --secs=10 --wait=20`).
`SquadBot.PROFILE` = per-function microsecond counters, `SquadBot.opt_level` = cumulative optimisation switch (0 = original behaviour).
FPS numbers below are uncapped (`--novsync`) unless stated. "physics" = TIME_PHYSICS_PROCESS average per frame.

## BEFORE (opt_level 0) vs AFTER (opt_level 8)
| Phase | FPS before | FPS after | physics ms before | physics ms after (avg / p50) | rays/s before | rays/s after |
|---|---|---|---|---|---|---|
| Empty camp | 520 | 490 | 0.04 | 0.10 | 0 | 0 |
| Preview (58 bot, ready_hold) | 6.0 | 133 | 25.1 | 7.9 / 7.7 | 13265 | 0 |
| Live, first 10 s | 5.4 | 107 | 53.1 | 19.9 / 9.1 (p95 has ~100 ms hitches when first shots spawn VFX) | 9824 | 1253 |
| Live, 30-40 s | 17 (6-9 in other runs) | 55 | 17.0 | 15.7 / 15.7 | 109-5800 | ~1900 |
With vsync on (what the player sees): preview 60.0, live first 10 s 59.6, live 30 s 58.3 FPS.
Physics steps per frame: 8.0 (spiral at the cap) before, ~0.5-1.1 after.

## Step by step (preview / live-first FPS, uncapped, vision_mult off for comparability)
| opt_level | step | preview FPS | live first FPS |
|---|---|---|---|
| 0 | original | 6.1 | 5.1 |
| 1 | registry instead of group queries | 6.0 | 5.2 |
| 2 | ready_hold perception throttle (0.4-0.6 s) | 22.5 | 5.3 |
| 3 | distance cull before LOS | 23.1 | 5.6 |
| 4 | LOS cache (15 frames) | 20.3 | 5.8 |
| 5 | ally/pressure lists once per perception | 22.1 | 6.0 |
| 6 | dormant barrack AI | 27.0 | 7.3 |
| 7 | overhead-UI LOD (hide > 45 m, 5 Hz) | 36.8 | 12.1 |
| 8 | animation LOD 35/60 m + posture pacing + out-of-frustum LOD2 | 108 | 48 |
Later additions (not in the table): cover search radius 45 m, LOD intervals 3/6, projectile near-miss via registry + distance cull, capsule update only on change.

## Top functions (ms per physics step, profile run)
BEFORE preview: bot_total 11.7 (perception 6.76, posture 3.66 incl. animator 2.64, overhead_ui 0.38). BEFORE live: bot_total 9.2 (posture 3.8, combat 2.2, tactics 1.5). Engine-side (AnimationTree/skeleton/hitbox bones) was another ~10-45 ms.
AFTER preview: bot_total 1.8 (posture 1.4). AFTER live 30 s: bot_total 4.1 (posture 1.7, animator 1.4, combat 0.8, movement 0.56, tactics 0.24, perception 0.09), projectiles 1.3 (near-miss 0.86).

## Balance report (`--headless --fixed-fps 60 -- --rounds=6`, random seeds, noisy)
BEFORE: alpha 2 / bravo 4, timeouts 1, avg_dur 68.1 s. AFTER: alpha 3 / bravo 3, timeouts 0, avg_dur 41.9 s (second run: 5/0/1 draw).
30-round check, same code, `--opt=0` vs `--opt=8`: alpha 17/bravo 12/draw 1, avg_dur 57.4 s vs alpha 13/bravo 15/draw 2, avg_dur 57.0 s -> within noise.

## Remaining bottlenecks
- Heavy fights: physics ~14-16 ms/step, only ~5 ms is GDScript; the rest is engine (skeleton/AnimationTree ticks, 11 bone-attached hitbox Areas per bot, ~35 projectiles, mesh-based ImpactVFX with 6-14 MeshInstance3D each, ~3000 draw calls).
- First shots cause ~100 ms hitches (first-time VFX/material creation).
- Physics live <= 12 ms target is met on p50 only in light fights, not in the 30-40 s window.

## Phase 2 perf pass (2026-12-01): raid physics at 30 Hz
Measured windowed, vsync on, RTX 2060, l3, `tools/perf_raid.gd`. Run-to-run noise on this machine is about ±2 FPS and ±2 ms of physics time.

**Diagnosis.** In preview, physics took about 8-10 ms per step. Only about 1.8 ms of that was script callbacks; I measured this by bracketing all `_physics_process` calls with priority stamp nodes. The rest is engine work driven by 58 skinned bots:
- About 2.6 ms is the 649 bone-attached hitbox Areas.
- About 1.2-1.5 ms is the navigation server.
- The rest is skeleton and AnimationTree.

The Phase 2a commit, measured in the same session, gave the same 50-59 FPS live. So the garrison is not the cause; its poll costs 0.09 ms per second.

**Tried and dropped** (no gain beyond noise in alternating A/B runs):
- Skeleton modifier updates only on animation-LOD ticks.
- Hitbox "sleep", where Areas are removed from the space until a projectile comes near.
- Jolt Physics: about 1 FPS, with Jolt errors about non-uniform bone scale on the hitbox Areas.

**Change.** `RaidManager.raid_physics_hz := 30` sets `Engine.physics_ticks_per_second` while the raid scene is loaded and restores it on exit. Physics interpolation is already enabled in project.godot. To keep behaviour the same at 30 Hz:
- The LOS cache is set to 0.25 s, converted to frames.
- The animation LOD intervals keep the same pose rate.
- `SquadBot._per_step_chance()` makes the per-step suppressive-fire roll independent of tick rate.

`test_garrison` now converts frames to seconds with the actual tick rate.

| vsync, l3 | 60 Hz (before) | 30 Hz (after) |
|---|---|---|
| preview FPS | 59.9-60.0 | 57.7-58.8 |
| live, first 10 s FPS | 49-60 | 58.5-59.0 |
| live, 30-40 s FPS | 50-57 | 58.4-58.8 |
| physics per step (live) | 13-17 ms | 14-17 ms (half as many steps) |
| worst frame | 27-98 ms | 44-49 ms |

Trade-offs:
- Near-camera (LOD0) bots animate at 30 Hz because their AnimationTree runs in the physics callback.
- Hitbox positions update at 30 Hz.
- Set `RaidManager.raid_physics_hz = 60` (or 0 to keep the project rate) to go back.

**Rerun after the camera fix:** preview 59.9, live (first 10 s) 59.9, live (30-40 s) 58.4 FPS, worst frame 39-41 ms. `TacticalCamera` now sets `physics_interpolation_mode = OFF`: it is driven in `_process`, and Godot was warning that an interpolated Camera3D was moved outside physics.

**Balance at 30 Hz.** l3, 12 rounds, seeds 1000-1011, `lethality_report --garrison=1`. 60 Hz figures in brackets come from docs/GARRISON.md.
- Outcomes: 10 timeouts and 2 enemy wins [12 timeouts].
- Enemies neutralized: 19% [21%].
- SWAT alive at the end: 2.3 of 8 [2.8].
- Deaths: SWAT 68 [62], enemy 113 [125].
- Surrenders: 9 [10].
- Hits-to-death ratio: 1.97 [1.70].
- t_alert: 5.2 s [5.2 s].

These are within the noise of a 12-round sample.
