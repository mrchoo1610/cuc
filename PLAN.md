# PLAN — Chiến dịch "Camp Raid": Đội SWAT tự động tấn công trại địch 50 lính + hệ thống Training

> Trạng thái: **Draft v1 (2026-12-01)** — chờ duyệt trước khi triển khai.
> Engine: Godot 4.7 (GDScript), không thêm dependency ngoài.
> Nền tảng hiện có được tái sử dụng: `SquadBot` (FSM + perception + cover + ballistics), `SquadCoordinator` (blackboard đội), `SwatClasses`/`WeaponSpecs` (data-driven), `MatchLogger`, `tools/balance_report.gd` (headless sim).

---

## 0. Giả định (cần xác nhận)

| # | Giả định | Mặc định trong plan | Có thể đổi |
|---|---|---|---|
| A1 | Quân số SWAT | **8 người = 2 fireteam × 4** (Red/Blue) | `swat_count` trong scenario `.tres` (4–12) |
| A2 | "Training" nghĩa là | **Tối ưu tham số chiến thuật bằng mô phỏng headless hàng loạt (Evolution Strategy)** — không phải neural-net RL | Phase 7 (tùy chọn) mô tả hướng RL |
| A3 | Địch "lính thường" | Không giáp, ngắm kém, phản xạ chậm, có **morale** (bỏ chạy/đầu hàng) | Chỉnh trong `enemy_profiles` |
| A4 | Điều kiện thắng | Hạ/khuất phục ≥ 90% địch **hoặc** chiếm HQ + giữ 20s; thua nếu SWAT chết hết hoặc quá 15 phút | `objectives` trong scenario |
| A5 | Cấu trúc thư mục | Giữ quy ước hiện có của project (`scripts/`, `scenes/`, `tools/`), **không** chuyển sang `src/` | — |

---

## 1. Mục tiêu & Definition of Done

**Mục tiêu:** Đội SWAT không có người điều khiển, tự lập kế hoạch và thực thi tấn công một trại địch 50 lính, đạt tỉ lệ thắng cao với thương vong thấp; tham số chiến thuật được "huấn luyện" tự động bằng mô phỏng.

**DoD:**
1. Scene `scenes/camp_raid.tscn` chạy được: 8 SWAT vs 50 địch, trại sinh theo seed.
2. SWAT thực hiện đủ các pha: Recon → Infiltrate → Breach/Assault → Clear → Consolidate (xem §4).
3. `tools/train_swat.gd` chạy headless, xuất `training/best_doctrine.tres` + báo cáo CSV/JSON theo thế hệ.
4. Doctrine sau training thắng **≥ 80%** trên 100 seed chưa từng thấy (held-out), SWAT KIA trung bình **≤ 1.5/8**. *(Ngưỡng là mục tiêu thiết kế, chưa kiểm chứng — sẽ hiệu chỉnh sau baseline ở Phase 5.)*
5. 60 FPS trên desktop với 58 bot ở 1x *(mục tiêu; cần đo — xem §8)*.
6. Tất cả test trong §9 pass; `balance_report.gd` cũ và test animation không vỡ.

---

## 2. Kiến trúc tổng thể

```
                ┌────────────────────────────┐
                │  RaidCommander (SWAT HQ)   │  ← Tầng chiến dịch: chọn kế hoạch, phase, mục tiêu
                │  - RaidPlanner (HTN-lite)  │
                │  - IntelMap (heatmap địch) │
                └──────────┬─────────────────┘
                           │ orders (Order resource)
          ┌────────────────┴───────────────┐
  ┌───────▼────────┐               ┌───────▼────────┐
  │ FireteamLeader │  Red (4)      │ FireteamLeader │  Blue (4)   ← Tầng chiến thuật: đội hình,
  │ - Formation    │               │ - Formation    │               bounding overwatch, stack & breach
  │ - Drills       │               │ - Drills       │
  └───────┬────────┘               └───────┬────────┘
          │ tasks (move_to / hold_sector / breach / suppress / throw)
  ┌───────▼─────────────────────────────────▼────────┐
  │ SquadBot (đã có) + SwatSkills (mới)              │  ← Tầng cá nhân: FSM, cover, ngắm bắn
  └──────────────────────────────────────────────────┘

  Địch: CampGarrison (alert level toàn trại) → EnemyGroup (patrol/guard/QRF) → SquadBot + EnemyMorale
  Training: ScenarioRunner (1 trận headless) ← TrainSwat (ES optimizer, đa process)
```

**Nguyên tắc:** core logic thuần (planner, scoring, ES, formation math) tách khỏi Node/scene để unit-test được; mọi con số chiến thuật nằm trong `SwatDoctrine` resource (đây chính là "genome" để train).

---

## 3. File layout (mới / sửa)

```
scenes/
  camp_raid.tscn                    # MỚI: scene chiến dịch
scripts/
  ai/
    squad_bot.gd                    # SỬA: nhận Task từ leader, hook skill, alert state cho địch
    squad_coordinator.gd            # SỬA: thêm sector claims, room-clear claims
    swat/                           # MỚI
      swat_doctrine.gd              # Resource: toàn bộ tham số train được (genome)
      raid_commander.gd             # Node: phase machine chiến dịch
      raid_planner.gd               # RefCounted thuần: HTN-lite chọn plan
      intel_map.gd                  # RefCounted thuần: lưới heatmap vị trí/ mật độ địch
      fireteam_leader.gd            # RefCounted: đội hình, drills, phân task
      formation.gd                  # RefCounted thuần: toán đội hình (wedge/file/line/stack)
      drills.gd                     # RefCounted: bounding overwatch, stack&breach, peel back
      swat_skills.gd                # RefCounted: frag, smoke, breach charge, suppressor, sniper overwatch
      task.gd / order.gd            # Resource: định nghĩa lệnh
    enemy/                          # MỚI
      camp_garrison.gd              # Node: alert level trại, QRF dispatch, alarm
      enemy_group.gd                # RefCounted: patrol route / guard post / barracks
      enemy_morale.gd               # RefCounted thuần: morale, rout, surrender
      enemy_profiles.gd             # const data: Conscript / Guard / Veteran
  combat/
    frag_grenade.gd                 # MỚI (dựa flashbang.gd)
    smoke_grenade.gd                # MỚI: chặn LOS (Area3D + check trong _point_has_los_to)
    breach_charge.gd                # MỚI: phá cửa, stun trong bán kính
  world/
    enemy_camp.gd                   # MỚI: generator trại theo seed (tường, tháp canh, barrack, HQ, cửa)
    room_volume.gd                  # MỚI: Area3D mô tả phòng + entry points + góc cần clear
    door.gd                         # MỚI: cửa đóng/mở/phá
  core/
    raid_manager.gd                 # MỚI: như BattleManager cho chế độ raid (spawn, win/lose, log)
    scenario_config.gd              # MỚI: Resource scenario (seed, quân số, layout, curriculum level)
tools/
  run_scenario.gd                   # MỚI: 1 trận headless → JSON kết quả (dùng bởi trainer)
  train_swat.gd                     # MỚI: ES optimizer, spawn N process Godot song song
  eval_doctrine.gd                  # MỚI: chấm doctrine trên held-out seeds
  test_raid_suite.gd                # MỚI: unit/integration test
training/                           # MỚI (git-ignore runs/, giữ best_doctrine.tres)
  baseline_doctrine.tres
  best_doctrine.tres
  runs/<timestamp>/gen_XXX.json
docs/
  RAID_DESIGN.md                    # sơ đồ trại, drills, bảng skill
```

---

## 4. Kịch bản & kế hoạch tác chiến của SWAT

### 4.1 Trại địch (`enemy_camp.gd`, sinh theo seed, ~60×60 m)
- Tường rào + **2–3 cổng**, **2–4 tháp canh** (Marksman địch), **3 barrack** (phòng kín, 2 cửa), **1 HQ** (2 tầng hoặc nhiều phòng), kho đạn, xe, bao cát.
- Phân bổ 50 lính:

| Nhóm | SL | Hành vi |
|---|---|---|
| Tháp canh | 4 | Đứng yên, tầm nhìn xa, cover HIGH |
| Gác cổng | 6 | Guard post, 2–3 người/cổng |
| Tuần tra | 8 | 4 tổ × 2, route waypoint quanh trại |
| Barrack (ngủ/nghỉ) | 24 | Unaware → mất 5–10s để "kích hoạt" khi báo động |
| HQ | 8 | Phòng thủ tại chỗ, có sĩ quan (giết → morale −) |

- **Alert level toàn trại** (`camp_garrison.gd`): `CALM → SUSPICIOUS → ALERT → COMBAT`.
  - Kích hoạt bởi: nghe súng không giảm thanh (bán kính theo vũ khí), thấy xác, lính bị bắn nhưng sống, tuần tra mất liên lạc > 30s.
  - `ALERT`: barrack đổ ra, QRF (Quick Reaction Force) 2 tổ × 6 tới vị trí cuối cùng nghi ngờ.

### 4.2 Hồ sơ địch (`enemy_profiles.gd`)
| Profile | base_spread | reaction (s) | suppression_resist | morale |
|---|---|---|---|---|
| Conscript (70%) | ×1.8 | 0.9–1.4 | −0.2 | 40 |
| Guard (25%) | ×1.3 | 0.6–0.9 | 0 | 60 |
| Veteran/Officer (5%) | ×1.0 | 0.4–0.6 | +0.2 | 85 |

`EnemyMorale`: −khi đồng đội chết gần (≤10m), bị áp chế lâu, sĩ quan chết, bị flank; +khi gần sĩ quan, ưu thế quân số. `< 25` → rout (chạy về HQ), `< 10` và bị chĩa súng ≤ 6m → **surrender** (tính là "khuất phục").

### 4.3 Phase chiến dịch (`raid_commander.gd`)
```
RECON ─► INFILTRATE ─► BREACH ─► CLEAR ─► CONSOLIDATE ─► (EXFIL/Win)
   ▲                       │
   └──── ABORT/REGROUP ◄───┘  (khi thương vong > ngưỡng doctrine)
```
1. **RECON (0–30s):** Marksman lên điểm cao, cập nhật `IntelMap`; planner chọn cổng/điểm đột nhập ít mật độ địch nhất.
2. **INFILTRATE:** di chuyển đội hình *file/wedge*, dùng **súng giảm thanh** hạ lính tuần tra/tháp canh đơn lẻ (ưu tiên giết 2 người cùng lúc — "coordinated takedown" khi cả 2 trong tầm của 2 SWAT).
3. **BREACH:** khi bị phát hiện **hoặc** tới cổng: smoke chặn tháp canh, Support áp chế, Breacher đặt charge.
4. **CLEAR:** từng tòa nhà theo thứ tự planner; drill **Stack & Breach** (flashbang → vào phòng, mỗi người 1 góc/sector); fireteam kia giữ **overwatch** sân trong.
5. **CONSOLIDATE:** giữ HQ 20s, medic xử lý thương binh, xử lý địch đầu hàng.

### 4.4 Planner (`raid_planner.gd`, HTN-lite)
- Mỗi plan = chuỗi task có điều kiện tiên quyết; chấm điểm bằng
  `score = w_stealth·P(không bị phát hiện) − w_risk·Σ(mật độ địch trên đường đi) − w_time·thời_gian + w_obj·giá_trị_mục_tiêu`
  (các `w_*` thuộc doctrine → được train).
- Re-plan khi: alert level đổi, mất ≥1 người, IntelMap thay đổi > ngưỡng.

---

## 5. Kỹ năng & Drills của SWAT

### 5.1 Skills (`swat_skills.gd`) — mỗi skill có `can_use(ctx) → bool`, `utility(ctx, doctrine) → float`, `execute()`
| Skill | Ai dùng | Hiệu ứng | Ghi chú triển khai |
|---|---|---|---|
| Suppressed fire | AR, Marksman, Medic | Bán kính nghe 6m thay vì ~40m | thêm `noise_radius` vào `WeaponSpecs` |
| Flashbang (đã có) | Breacher, AR | Stun theo LOS + khoảng cách | tái dùng `flashbang.gd` |
| Frag grenade | AR, Support | Sát thương AoE, falloff, bị cover chặn | raycast từ tâm nổ tới hitbox |
| Smoke | Support, Medic | Chặn LOS 20s, bán kính 4m | hook vào `_point_has_los_to` |
| Breach charge | Breacher | Phá cửa, stun 1.5s trong phòng | `door.gd` |
| Sniper overwatch | Marksman | Giữ sector, ưu tiên tháp canh/sĩ quan | target_profile "high_value" |
| Coordinated takedown | 2 bất kỳ | Bắn đồng thời trong 0.2s | `SquadCoordinator.sync_shot()` |
| Buddy drag/aid (đã có medic) | Medic | Kéo thương binh vào cover | mở rộng `_update_medic_aid` |

### 5.2 Drills (`drills.gd`)
- **Bounding overwatch:** team A cover/bắn, team B chạy tới cover kế tiếp (≤ `bound_length` m), đổi vai. Điều kiện chuyển: B tới cover **và** báo "set".
- **Stack & Breach:** 4 người xếp hàng cạnh cửa theo `RoomVolume.entry_points`; thứ tự: Breacher (charge/mở) → AR (flash) → vào theo pattern *button-hook / cross*; mỗi người claim 1 sector qua `SquadCoordinator.claim_sector()`.
- **Peel back:** khi bị áp đảo (địch nhìn thấy > doctrine `peel_threshold`), rút lui luân phiên + smoke.
- **Focus fire:** đã có `report_focus_target` — mở rộng ưu tiên: đang bắn đồng đội > sĩ quan > súng máy > gần nhất.

### 5.3 Formation (`formation.gd`, thuần toán)
`get_slots(type: FormationType, leader_pos: Vector3, heading: Vector3, n: int, spacing: float) -> Array[Vector3]` — WEDGE, FILE, LINE, STACK_LEFT/RIGHT.

---

## 6. Data model

### 6.1 `SwatDoctrine` (Resource — **genome**)
```gdscript
class_name SwatDoctrine
extends Resource
# Planner
@export_range(0, 5) var w_stealth := 1.5
@export_range(0, 5) var w_risk := 1.0
@export_range(0, 5) var w_time := 0.3
@export_range(0, 5) var w_obj := 1.0
# Tactical
@export_range(3, 15) var bound_length := 8.0
@export_range(1.5, 6) var formation_spacing := 3.0
@export_range(0, 1) var aggression := 0.5          # push vs hold
@export_range(0, 1) var suppress_bias := 0.5
@export_range(1, 8) var peel_threshold := 3.0      # số địch thấy cùng lúc
@export_range(0, 1) var abort_casualty_ratio := 0.5
# Skill utilities
@export_range(0, 3) var u_flash := 1.0
@export_range(0, 3) var u_frag := 1.0
@export_range(0, 3) var u_smoke := 1.0
@export_range(4, 20) var frag_min_targets_x2 := 4.0  # chỉ ném khi ≥ value/2 địch trong AoE
@export_range(0, 1) var stealth_patience := 0.6     # chờ takedown đồng bộ vs bắn ngay
# Targeting
@export_range(0, 3) var prio_officer := 1.5
@export_range(0, 3) var prio_threat_ally := 2.0

func to_vector() -> PackedFloat32Array        # chuẩn hoá [0,1] theo range
static func from_vector(v: PackedFloat32Array) -> SwatDoctrine
```

### 6.2 `ScenarioConfig` (Resource)
`seed, swat_count, enemy_count, curriculum_level, layout_variant, time_limit, enemy_profile_mix`.

### 6.3 Kết quả 1 trận (JSON từ `run_scenario.gd`)
```json
{ "seed": 123, "win": true, "duration": 412.5, "swat_kia": 1, "swat_wia": 2,
  "enemy_killed": 41, "enemy_surrendered": 6, "detected_at": 95.0,
  "civil_penalty": 0, "phase_times": {"RECON": 28, "INFILTRATE": 70, ...} }
```

---

## 7. Hệ thống Training

### 7.1 Fitness
```
fitness = 100·win
        − 25·swat_kia − 8·swat_wia
        + 0.5·(enemy_killed + 1.5·enemy_surrendered)
        − 0.05·duration
        + 10·(detected_at / time_limit)      # thưởng giữ bí mật lâu
```
Đánh giá mỗi doctrine trên **K = 8 seed** (cùng bộ seed trong 1 thế hệ — common random numbers để giảm nhiễu), lấy trung bình.

### 7.2 Thuật toán: (μ/μ, λ)-Evolution Strategy (GDScript thuần, ~150 dòng)
- Không gian: vector ~18 chiều chuẩn hoá [0,1]. λ = 16, μ = 4, σ khởi đầu 0.15, giảm theo rule 1/5 hoặc ×0.97/thế hệ.
- Mỗi thế hệ: 16 doctrine × 8 seed = 128 trận.
- Song song: `train_swat.gd` gọi `OS.create_process(godot, ["--headless", "--fixed-fps", "30", "--script", "res://tools/run_scenario.gd", "--", "--doctrine=...", "--seed=...", "--out=..."])`, tối đa `--jobs=N` (mặc định = số core − 1), poll file kết quả.
- Mỗi trận chạy `Engine.time_scale` cao + `--fixed-fps 30` để nhanh.
- *[Inference]* Nếu 1 trận headless ~20–40s thực tế với 8 process song song, 1 thế hệ ≈ 6–10 phút, 40 thế hệ ≈ 4–7 giờ. Cần đo ở Phase 5.

### 7.3 Curriculum
| Level | Địch | Alert ban đầu | Chuyển cấp khi |
|---|---|---|---|
| L1 | 10 (1 barrack) | CALM | fitness TB > ngưỡng 3 thế hệ liền |
| L2 | 25 | CALM | như trên |
| L3 | 50 | CALM | — |
| L4 | 50 | SUSPICIOUS (khó) | dùng để đánh giá độ bền |

### 7.4 Chống overfit
- Seed train ≠ seed eval; `eval_doctrine.gd` chạy 100 seed held-out và 3 layout variant.
- Lưu top-3 doctrine (hall of fame), chọn bản tốt nhất trên held-out.

### 7.5 Lệnh
```powershell
Godot --headless --path . --script res://tools/train_swat.gd -- --generations=40 --jobs=8 --curriculum=auto
Godot --headless --path . --script res://tools/eval_doctrine.gd -- --doctrine=res://training/best_doctrine.tres --seeds=100
```

---

## 8. Hiệu năng (58 bot)
Hiện `_update_perception()` duyệt toàn bộ group `squad_bots` cho mỗi bot (O(n²) raycast). Với 58 bot:
- Thêm `SpatialGrid` (ô 8m) trong `RaidManager`; perception chỉ xét địch trong `vision_range`.
- LOS budget: tối đa 1 raycast/cặp/0.25s, cache kết quả `los_cache[pair_id]`.
- Địch `CALM` ở barrack: **dormant** — không chạy perception, chỉ nghe sự kiện âm thanh.
- Animation LOD đã có 3 mức — ép LOD thấp cho bot ngoài camera.
- *[Unverified]* Chưa đo; Phase 1 phải có benchmark `tools/perf_raid.gd` in ms/frame trước và sau tối ưu.

---

## 9. Tests (`tools/test_raid_suite.gd`, headless)
**Unit (thuần):**
- `formation.get_slots` đúng số slot, khoảng cách ≥ spacing, hướng đúng heading.
- `SwatDoctrine.to_vector/from_vector` round-trip sai số < 1e-5; clamp range.
- `EnemyMorale`: chuỗi sự kiện → rout/surrender đúng ngưỡng.
- `IntelMap`: thêm/decay heat, `least_dense_path` chọn cổng trống.
- ES: trên hàm sphere 10 chiều hội tụ < 1e-3 sau 200 thế hệ.
- `RaidPlanner`: alert = COMBAT ⇒ không chọn plan stealth.

**Integration (scene):**
- Camp sinh theo seed giống hệt 2 lần (determinism của layout).
- Tiếng súng không giảm thanh ⇒ garrison lên ALERT trong ≤ 1s; súng giảm thanh ở 15m ⇒ không đổi.
- Smoke chặn `_point_has_los_to`.
- Stack & Breach: 4 SWAT vào phòng có 3 dummy địch ⇒ phòng clear < 10s, mỗi người claim sector khác nhau.
- `run_scenario.gd` kết thúc và ghi JSON hợp lệ trong giới hạn thời gian.

**Regression:** `test_anim_suite.gd`, `validate_anims.gd`, `balance_report.gd --rounds=5` vẫn chạy.

---

## 10. Lộ trình triển khai

| Phase | Nội dung | Kết quả kiểm chứng |
|---|---|---|
| **P1** | `ScenarioConfig`, `enemy_camp.gd` (layout + navmesh + cover), `RaidManager` spawn 8 vs 50 dùng AI hiện có, `SpatialGrid` + perf benchmark | Scene chạy, đo ms/frame |
| **P2** | Địch: `CampGarrison` alert level, patrol/guard/barrack dormant, `EnemyMorale`, profiles | Test alert + morale |
| **P3** | SWAT tầng chiến thuật: `formation`, `FireteamLeader`, Task API trong `SquadBot`, bounding overwatch, focus fire mở rộng | Quan sát đội di chuyển đúng đội hình |
| **P4** | Skills (suppressor, frag, smoke, breach charge, door, room volume) + Stack & Breach + `RaidCommander`/`RaidPlanner`/`IntelMap` | Test breach + trận end-to-end |
| **P5** | `SwatDoctrine`, `run_scenario.gd`, **baseline** 100 trận với doctrine tay → chốt lại ngưỡng DoD | Báo cáo baseline |
| **P6** | `train_swat.gd` (ES + curriculum + đa process), `eval_doctrine.gd`, HUD hiển thị phase/alert | Đường cong fitness tăng; held-out đạt DoD |
| **P7 (tùy chọn)** | RL: tích hợp addon *Godot RL Agents* (Python + ONNX) cho quyết định cấp fireteam; observation = IntelMap thu nhỏ + trạng thái đội | Chỉ làm nếu ES chạm trần |

Mỗi phase: chạy test, không commit tự động.

---

## 11. Rủi ro
| Rủi ro | Giảm thiểu |
|---|---|
| `squad_bot.gd` đã 2200 dòng, thêm logic dễ rối | Logic mới nằm trong `swat/`, `enemy/`; `SquadBot` chỉ nhận `Task` + hook |
| Mô phỏng không deterministic (physics) ⇒ fitness nhiễu | Common random numbers, K seed, `--fixed-fps` |
| Training chậm | Dormant AI, spatial grid, time_scale, giảm K ở curriculum thấp |
| Doctrine khai thác bug (exploit) thay vì chiến thuật thật | Xem replay top doctrine mỗi 10 thế hệ; giới hạn range tham số |
| Navmesh trong nhà/cửa sai | Test cửa/phòng riêng trong P4 |

---

# PHASE 1 — THAO TRƯỜNG "CAMP RAID" (spec chi tiết, triển khai ngay)

## P1.1 Phạm vi
Dựng **thao trường** (map + trại địch + vùng tiếp cận + điểm spawn/route) điều khiển bằng file cấu hình. **Chưa** làm AI chiến dịch (Phase 2+). Có chế độ **Live test** dùng AI `SquadBot` hiện có để kiểm tra navmesh/cover/hiệu năng.

## P1.2 Bố cục map (trục: +Z = Nam, −Z = Bắc; đơn vị mét)
```
 Bắc  z=-50 ┌──────────────────────────────────────────────┐
            │  rừng thưa / đá (cover)                      │
            │      ┌──────── TRẠI (camp_w × camp_d) ───┐   │
            │      │ T        HQ (nhiều phòng)         T│   │
            │      │   B1      sân tập / bãi xe     B2  │   │
            │      │        kho đạn        B3           │   │
            │      │ T     [cổng S]           [cổng E]──┼   │  ← cổng theo gate_sides
            │      └───────────────────────────────────┘   │
            │   mương / bờ đất         đồi overwatch (H)    │
            │   rừng rậm, đá, xe hỏng (vùng tiếp cận)       │
 Nam  z=+50 │   ▲ insertion S1     ▲ S2        ▲ E1         │
            └──────────────────────────────────────────────┘
      x=-60                                         x=+60
```
- Map tổng `map_size` mặc định **120 × 100**, tường biên collider vô hình + backdrop cây bên ngoài.
- Trại: tâm `camp_center` mặc định `(0, 0, -12)`, kích thước `camp_size` mặc định **60 × 44**.

## P1.3 Thành phần trại (`scripts/world/enemy_camp.gd`, `class_name EnemyCamp extends NavigationRegion3D`)
Tái dùng pattern của `urban_arena.gd` (`_create_collider_only`, `_spawn_cover_point`, `_bake_navmesh`, `PBRMaterials`). Layer: mọi collider địa hình ở layer 1 (Environment).

| Thành phần | Hình học | Cover points |
|---|---|---|
| Hàng rào | `fence_type="wall"`: tường cao `fence_height` (2.2m, chặn LOS). `"chainlink"`: tường thấp 1.1m (collider) + cột + lưới visual cao 2.2m. Chừa lỗ cổng rộng 4m | LOW hai bên cổng (trong/ngoài), HIGH góc ngoài |
| Cổng | `gate_sides` (S/E/W/N), barie visual + chòi gác 2×2×2.4m | HIGH quanh chòi |
| Tháp canh | `tower_count` 0–4 ở góc trại; sàn 3×3m cao `tower_height` 3.5m, lan can 1m, **ramp** dốc ≤ 35° để navmesh đi lên | HIGH trên sàn hướng ra ngoài |
| Barrack | `barrack_count` 1–4, mỗi cái 12×6m, tường 0.3m cao 3m, **2 cửa** rộng 1.4m (đầu + hông), 1 vách ngăn có lỗ cửa → 2 phòng; giường box 0.5m | HIGH khung cửa (trong & ngoài) |
| HQ | `has_hq`: 16×10m, 4 phòng + hành lang, 2 cửa, sân trước bao cát | HIGH khung cửa, LOW bao cát |
| Kho đạn / bãi xe / sân tập | crate, xe tải box, bao cát, thùng phuy | LOW |
| Mái | **chỉ visual** (không collider), ẩn/hiện bằng `set_roofs_visible` | — |

Mỗi phòng tạo `RoomVolume` (`scripts/world/room_volume.gd`, `class_name RoomVolume extends Area3D`, monitoring tắt): `room_id`, `building_id`, `entry_points: PackedVector3Array` (tâm khung cửa lùi ra 0.8m mỗi phía), `bounds: AABB`. Chưa có cửa đóng/mở (Phase 4) — khung cửa là lỗ trống.

## P1.4 Vùng tiếp cận
- Cây (thân cylinder collider r=0.3, tán visual), bụi (visual), mật độ `vegetation_density` 0–1, chỉ ngoài trại và cách hàng rào ≥ `clear_zone` (12m).
- Đá tảng (collider, LOW/HIGH cover), xe hỏng, mương = 2 bờ đất song song cao 0.8m → LOW cover.
- **Đồi overwatch**: dốc ≤ 30° (navmesh đi được), cao `hill_height` 3m, cách rào `hill_distance` 35m về phía Nam-Đông, đá cover trên đỉnh → `get_overwatch_points()`.
- Giữ hành lang trống rộng ≥ 3m từ mỗi insertion tới cổng gần nhất (không đặt vật cản trên đoạn thẳng đó).

## P1.5 API `EnemyCamp`
```gdscript
signal camp_ready
func build_camp(config: CampConfig) -> void
func get_cover_points() -> Array[CoverPoint]          # tương thích SquadBot
func set_cover_overlay(enabled: bool) -> void         # cover + marker spawn + route + AABB phòng
func set_roofs_visible(v: bool) -> void
func get_enemy_spawns() -> Array[Dictionary]          # {pos, yaw, group:"tower|gate|patrol|barrack|hq", group_id:int, profile:"conscript|guard|veteran|officer"}
func get_patrol_routes() -> Array[PackedVector3Array]
func get_swat_insertions() -> Array[Dictionary]       # {pos, yaw, name}
func get_rooms() -> Array[RoomVolume]
func get_gates() -> Array[Dictionary]                 # {pos, side, width}
func get_overwatch_points() -> Array[Vector3]
func get_camp_bounds() -> AABB
```
Phân bổ quân theo `enemy_count` × `allocation` (tower: 1 người/tháp, patrol theo cặp, làm tròn, phần dư vào barrack). Profile theo `profile_mix`; HQ có ≥ 1 `officer` khi enemy_count ≥ 10. Spawn barrack cạnh giường trong phòng; mọi spawn cách nhau ≥ 0.9m và nằm trên navmesh. Mọi random dùng `RandomNumberGenerator` seed từ config (deterministic).

## P1.6 Cấu hình `scripts/core/camp_config.gd` (`class_name CampConfig extends Resource`)
```gdscript
@export var preset_name := "L3 Garrison"
@export var seed := 1337
@export var map_size := Vector2(120, 100)
@export var camp_center := Vector3(0, 0, -12)
@export var camp_size := Vector2(60, 44)
@export_enum("wall", "chainlink") var fence_type := "wall"
@export var fence_height := 2.2
@export var gate_sides := PackedStringArray(["S", "E"])
@export var tower_count := 3
@export var tower_height := 3.5
@export var barrack_count := 3
@export var has_hq := true
@export var enemy_count := 50
@export var allocation := {"tower": 0.08, "gate": 0.12, "patrol": 0.16, "barrack": 0.48, "hq": 0.16}
@export var profile_mix := {"conscript": 0.70, "guard": 0.25, "veteran": 0.05}
@export var vegetation_density := 0.6
@export var clear_zone := 12.0
@export var hill_distance := 35.0
@export var hill_height := 3.0
@export var swat_count := 8
@export var insertion_sides := PackedStringArray(["S", "E"])
@export_enum("day", "dusk", "night") var time_of_day := "dusk"
@export var vision_mult := {"day": 1.0, "dusk": 0.75, "night": 0.5} # Phase sau áp vào vision_range
```
Presets trong thư mục mới `data/scenarios/`:
| File | enemy | gates | towers | barracks | HQ | fence | veg | time | Mục đích |
|---|---|---|---|---|---|---|---|---|---|
| `l1_outpost.tres` | 10 | S | 1 | 1 | no | chainlink | 0.7 | day | Curriculum L1 |
| `l2_camp.tres` | 25 | S,E | 2 | 2 | yes | chainlink | 0.6 | dusk | L2 |
| `l3_garrison.tres` | 50 | S,E | 3 | 3 | yes | wall | 0.6 | dusk | **Mặc định — kịch bản chính** |
| `l4_fortress.tres` | 50 | S | 4 | 3 | yes | wall | 0.35 | day | Khó: ít cover, 1 cổng |
(l1 dùng camp_size nhỏ hơn, ví dụ 36×28.)

## P1.7 Scene & điều khiển
`scenes/camp_raid.tscn`: copy WorldEnvironment/DirectionalLight từ `main.tscn`; node `EnemyCamp`, `Units`, `Projectiles`, `VFX`, `TacticalCamera` (cấu trúc như main.tscn, zoom_max 90, pan_speed 35), `RaidManager`, `HUD` (CanvasLayer + Label: preset, seed, breakdown địch theo group, số cover/rooms, FPS, ms physics, alive mỗi team, danh sách phím).

`scripts/core/raid_manager.gd` (`class_name RaidManager extends Node`):
- `@export var config: CampConfig` (mặc định `res://data/scenarios/l3_garrison.tres`). Ánh sáng theo `time_of_day` (dusk: light ~0.9 màu cam; night: ~0.25, ambient xanh tối).
- Implement đủ interface `SquadBot`/`projectile`/`flashbang` gọi trên `_battle_manager`: `get_coordinator(team)`, `get_stalemate_level()`, `record_shot/hit/ricochet/suppression/body_hit/kill/event` (đếm đơn giản). Tạo `SquadCoordinator` cho team 0/1.
- Phím: `R` seed mới · `1..4` đổi preset · `T` overlay · `H` mái · `P` **Preview** (spawn đủ địch + SWAT tại điểm spawn, `set_ready_hold(true)`, đứng yên) · `Space` **Live test** (bỏ ready_hold, AI hiện có đánh nhau) · `Tab` về `demo_range.tscn`.
- Role địch (team 1) theo group: tower→MARKSMAN, gate/patrol→RIFLEMAN, hq→SUPPORT xen RIFLEMAN, barrack→RIFLEMAN. SWAT (team 0) chia 2 tổ tại insertion: mỗi tổ [BREACHER, RIFLEMAN, MEDIC, MARKSMAN] (tổ 2 thay MARKSMAN bằng SUPPORT).
- Spawn bot theo đúng trình tự của `BattleManager._spawn_squad` (set team/role/bot_name trước add_child, rồi `setup(...)`).
- Không đổi `run/main_scene`. README thêm mục Camp Raid.

## P1.8 Tests `tools/test_camp.gd` (`extends SceneTree`, headless, `quit(0|1)`)
1. Mỗi preset × 3 seed: build không lỗi; tổng spawn == `enemy_count`; insertion ≥ 1; rooms ≥ barrack_count × 2.
2. Determinism: cùng seed → cùng spawn list (pos làm tròn 0.01) và cùng số cover.
3. Spawn cách nhau ≥ 0.9m; spawn & insertion cách navmesh ≤ 0.6m (`NavigationServer3D.map_get_closest_point`, chờ map sync vài physics frame sau bake).
4. Reachability: `NavigationServer3D.map_get_path` từ mỗi insertion tới mỗi cổng và mỗi entry point của RoomVolume — điểm cuối cách đích ≤ 1.0m.
5. Tower spawn ở độ cao ≥ tower_height − 0.5 và reachable từ trong trại.
6. Không có cây/đá trong `clear_zone`.
7. Perf smoke: l3, spawn đủ unit, live 600 physics frame, in ms trung bình (không fail).

Lệnh: `D:\ChungPX3\Setups\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/test_camp.gd`
Regression: `tools/validate_anims.gd` vẫn pass.

## P1.9 DoD Phase 1
- `test_camp.gd` pass, không có `SCRIPT ERROR`/`Parse Error` trong output; project import headless sạch lỗi.
- `scenes/camp_raid.tscn` hiển thị trại hoàn chỉnh; `P` hiện đủ unit; `Space` chạy không crash.
- README có mục Camp Raid.

---

# PHASE 1a — TỐI ƯU HIỆU NĂNG 58 BOT + SỬA INSERTION (làm trước 1b)

## P1a.0 Hiện trạng đo được (RTX 2060, windowed, l3)
| Tình huống | FPS | TIME_PROCESS | TIME_PHYSICS_PROCESS |
|---|---|---|---|
| Trại trống | 60 | 20 ms | 0.1 ms |
| main.tscn 5v5 | 60 | ~17 ms | ~7 ms |
| Preview 58 bot (ready_hold) | 6.5 | 12 ms | 23 ms |
| Live 58 bot | 5.7 | 17 ms | 66 ms |
Nghi vấn: physics step > 16.7 ms → Godot chạy nhiều physics step/frame (spiral). Nguồn chính: `_update_perception()` gọi **mỗi physics frame** khi `ready_hold_mode` (squad_bot.gd ~930), mỗi lần duyệt `get_nodes_in_group("squad_bots")` và `_can_see_enemy` → tối đa 3 raycast/cặp; các vòng O(n) khác: `_enemy_pressuring_ally` (gọi trong scoring → O(n³)), `_emit_gunshot_audio`, `_broadcast_squad_intel`, `_pick_best_cover`, flashbang target loop, `claim_wounded_ally`.

## P1a.1 Bước 0 — đo trước khi sửa
Tạo `tools/perf_raid.gd` (extends SceneTree, **chạy windowed** hoặc headless với `--fixed-fps 60`): load `camp_raid.tscn`, đo 4 pha (trại trống / preview / live 10s / live sau 30s) → in FPS, TIME_PROCESS, TIME_PHYSICS_PROCESS trung bình, số raycast/giây (đếm qua counter tĩnh trong `_point_has_los_to`), và **thời gian từng hàm** của SquadBot bằng bộ đếm `Time.get_ticks_usec()` bật bằng cờ tĩnh `SquadBot.PROFILE := false` (perception, evaluate_tactics, movement, combat, posture/animator, overhead_ui, aim_line). In bảng top cost. Lưu kết quả trước/sau vào `docs/PERF_RAID.md`.

## P1a.2 Tối ưu (theo thứ tự, đo lại sau mỗi bước, dừng khi đạt mục tiêu)
1. **Registry thay group query**: `RaidManager`/`BattleManager` (hoặc static trong SquadBot) giữ `Array[SquadBot]` theo team, cập nhật khi spawn/chết. Mọi `get_nodes_in_group("squad_bots")` trong squad_bot.gd dùng helper `_all_bots()`/`_enemies_of(team)`/`_allies_of(team)`; fallback về group nếu manager không có registry (giữ demo_range/main chạy).
2. **Throttle perception**: `ready_hold` → perception mỗi 0.4–0.6s (jitter để rải đều giữa các bot), không phải mỗi frame. Live: giữ nhịp `_evaluate_tactics` hiện tại nhưng đảm bảo không có đường nào gọi perception mỗi frame.
3. **Distance cull rẻ trước**: so `distance_squared` với `vision_range²` trước khi gọi bất cứ thứ gì đắt; bỏ qua bot cùng team/chết sớm.
4. **LOS cache theo cặp**: `Dictionary` key = (min_id, max_id) → {has_los, aim_pos, t}; TTL 0.25s (dùng chung cho cả hai chiều với tầm nhìn đối xứng; aim_pos tính theo người hỏi nên cache riêng aim_pos theo chiều, chỉ dùng chung bit `has_los` thô). Cache nằm ở manager, xóa khi rebuild/clear.
5. **`_enemy_pressuring_ally`**: tính 1 lần/tick tactics/team (coordinator lưu danh sách vị trí đồng đội bị thương + khỏe), tra trong scoring bằng vòng nhỏ — không gọi lồng duyệt toàn bộ bot.
6. **Dormant AI**: bot có meta `group == "barrack"` khi chưa bị kích hoạt → không chạy perception/tactics; thức dậy khi: nghe súng trong `noise` bán kính (đi qua `on_enemy_gunshot`), bị bắn/suppress, hoặc đồng đội trong 15m báo radio. Thêm `SquadBot.dormant: bool` (mặc định false → không ảnh hưởng chế độ cũ) và `wake()`; RaidManager set dormant cho barrack spawns.
7. **Overhead UI / aim line**: chỉ cập nhật text khi chuỗi đổi, và tối đa 5 Hz; ẩn khi bot cách camera > 45m hoặc khi overlay tắt (giữ hành vi cũ cho demo_range).
8. **Animation LOD**: LOD khoảng cách hiện 70/100m quá xa cho map 120m nhìn từ trên cao — RaidManager override `lod_mid_dist=35`, `lod_far_dist=60` qua một bản copy của animation_tuning (không sửa file .tres gốc), hoặc truyền hệ số scale. Bot ngoài frustum camera → LOD 2.
9. Nếu vẫn chưa đạt: giảm `Engine.physics_ticks_per_second`? **Không** — giữ 60; thay vào đó cân nhắc `Engine.max_physics_steps_per_frame = 3` trong camp_raid để tránh spiral (ghi rõ trade-off).

## P1a.3 Sửa scenario (enemy_camp.gd / raid_manager.gd)
- **Insertion phải ngoài tầm phát hiện ban đầu**: khoảng cách từ mỗi insertion tới mọi spawn địch ngoài trại (gate/tower/patrol route) ≥ `vision_range_max × vision_mult[time_of_day] + 6m` (vision_range_max = 48 hiện tại) **hoặc** không có LOS (bị cây/đá che). Nếu map không đủ chỗ: tăng `map_size.y` của preset (l3/l4 → 140) và dịch insertion ra xa; thêm 1 hàng cây/đá che giữa insertion và trại.
- Áp `vision_mult[time_of_day]` cho **cả hai team** ngay trong RaidManager sau `setup()` (`bot.vision_range *= mult`) — NVG cho SWAT để Phase 1b.
- Test mới trong `test_camp.gd`: với mỗi preset, preview + chạy 5s live mà SWAT không di chuyển (giữ ready_hold cho SWAT, thả địch) → không địch nào có `_has_intel` về SWAT (camp không bị lộ ngay đầu trận).

## P1a.4 Hình ảnh (raid_manager / enemy_camp, nhẹ)
- Giảm fog_density cho camp scene (khoảng 0.0015) và fog dusk bớt xám; nền trong trại (đất nện) và tường khác tông rõ rệt (tường bê tông xám/ xanh rêu, nền đất nâu nhạt); mái tôn xám. Không đụng main.tscn.

## P1a.5 Mục tiêu / DoD
- Windowed l3: **Preview ≥ 55 FPS**, **Live ≥ 40 FPS** trung bình 10s đầu; TIME_PHYSICS_PROCESS live ≤ 12 ms. *(mục tiêu; nếu không đạt phải báo số đo và nút thắt còn lại)*
- Hành vi chiến đấu không đổi về ý nghĩa: `balance_report.gd --rounds=6` (5v5) chạy xong, không lỗi; ghi tỉ lệ thắng/thời lượng trước-sau vào `docs/PERF_RAID.md` để so (chấp nhận dao động ngẫu nhiên).
- `test_camp.gd`, `validate_anims.gd`, `test_anim_suite.gd` pass.

---

# PHASE 1b — KHO SÚNG PHỤC KÍCH (làm sau khi P1 xong)

## P1b.1 Vũ khí (`scripts/ai/weapon_specs.gd`)
- Thêm trường `noise_radius` (m) cho **mọi** spec: ar 34, ar_lmg 40, dmr 45, shotgun 34, smg 28, smg_cqb 28, pistol 24; và `suppressed` (bool, mặc định false).
- Biến thể giảm thanh (copy spec gốc rồi override; dùng chung model, `model_kind` giữ nguyên):
  | key | gốc | override |
  |---|---|---|
  | `ar_sd` | ar | label "Carbine SD", damage 22, projectile_speed 55, noise_radius 12, suppression_power 0.8 |
  | `dmr_sd` | dmr | label "DMR SD", damage 32, projectile_speed 68, noise_radius 15 |
  | `smg_sd` | smg | label "SMG SD", noise_radius 8, suppression_power 0.7 |
  | `pistol_sd` | pistol | label "Sidearm SD", noise_radius 6 |
- `shotgun.spare_mags` 2 → 4.
- Helper: `static func noise_radius(kind) -> float`, `static func is_suppressed(kind) -> bool`.

## P1b.2 Hook vào `SquadBot`
- `_emit_gunshot_audio()`: thay hằng 34.0 bằng `noise_radius` của vũ khí đang dùng (sidearm nếu `using_sidearm`).
- Visual: nếu suppressed, gắn ống giảm thanh (CylinderMesh r≈0.025, dài ≈0.16, màu tối) ở đầu nòng model súng. Tìm đầu nòng từ AABB model theo trục dài nhất.
- Muzzle flash/VFX (nếu có) giảm 70% khi suppressed.

## P1b.3 Loadout theo kịch bản (`scripts/ai/swat_classes.gd`)
- Thêm khóa tùy chọn `weapon_swat_raid`, `sidearm_swat_raid` và các khóa trang bị `frags`, `smokes`, `breach_charges`, `nvg` (mặc định 0/false — không ảnh hưởng 5v5 cũ).
- `SquadBot` có `@export var loadout_mode := "default"` (`"default" | "raid"`); `raid` dùng khóa `_raid` nếu có. `RaidManager` set `loadout_mode = "raid"` cho team 0 trước `add_child`.
  | Role | weapon_swat_raid | sidearm | frags | smokes | flash | breach | nvg |
  |---|---|---|---|---|---|---|---|
  | BREACHER | shotgun | pistol_sd | 0 | 0 | 2 | 2 | true |
  | RIFLEMAN | ar_sd | pistol_sd | 2 | 0 | 1 | 0 | true |
  | SUPPORT | ar_lmg | pistol_sd | 1 | 2 | 0 | 0 | true |
  | MARKSMAN | dmr_sd | pistol_sd | 0 | 0 | 0 | 0 | true |
  | MEDIC | smg_sd | pistol_sd | 0 | 2 | 0 | 0 | true |
- Số lượng frag/smoke/breach chỉ lưu vào biến bot (`frags_left`, `smokes_left`, `breach_charges_left`, `has_nvg`) và hiển thị trên overhead/HUD; logic ném là Phase 4.
- NVG: Phase 1a đã áp `vision_mult[time_of_day]` cho cả hai team trong `RaidManager`. Sửa chỗ đó: bot có `has_nvg` dùng hệ số `max(mult, 0.95)` thay vì `mult`.
- Tiếng súng phải đi qua đường đánh thức bot `dormant` hiện có (`on_enemy_gunshot` → `wake()`): bắn giảm thanh ngoài `noise_radius` không được đánh thức barrack.
- Khóa insertion-distance test của 1a dùng tầm nhìn tối đa thực tế; nếu NVG làm đổi giá trị, đảm bảo test vẫn hợp lệ (NVG chỉ là SWAT, test đo tầm nhìn địch).

## P1b.4 Tests (thêm vào `tools/test_camp.gd` hoặc `tools/test_weapons.gd`)
1. Mọi spec có `noise_radius > 0`; biến thể `_sd` có noise < 50% gốc và `suppressed == true`.
2. Bắn bằng `ar_sd` cách địch 20m → địch không nhận `on_enemy_gunshot`; bằng `ar` → có.
3. Bot raid nhận đúng vũ khí/trang bị theo bảng; bot 5v5 (`default`) không đổi (regression: weapon key như cũ).
4. Night + NVG: vision SWAT ≥ 0.95× base; địch = 0.5× base.
5. `validate_anims.gd`, `test_camp.gd`, `balance_report.gd --rounds=2` vẫn chạy.

---

# PHASE 2a — GIÁP & HỒ SƠ BẤT ĐỐI XỨNG (làm sau 1b, trước AI chiến dịch)

## P2a.0 Nguyên tắc thiết kế: "chết nhanh nhưng bất đối xứng"
- **Giữ** độ sát thương: trúng đầu vẫn rất nguy hiểm, chảy máu vẫn chết. Không thêm HP/"trâu máu".
- Lợi thế SWAT đến từ **trang bị thật** (giáp có vùng che, ngưỡng xuyên) và **kỹ năng** (chính xác, phản xạ, chịu áp chế), không từ việc chịu nhiều đạn.
- Lý do: tránh optimizer khai thác độ trâu thay vì học chiến thuật (rủi ro §11); giữ quyết định có ý nghĩa (góc sườn, ưu tiên tháp canh/sĩ quan AP).
- Mọi con số dưới đây là **điểm xuất phát, chưa kiểm chứng** — hiệu chỉnh sau baseline (P2a.5 và Phase 5).

## P2a.1 Hiện trạng (vấn đề cần sửa)
- SWAT vs lính chỉ khác `helmet_deflect +0.10` (`squad_bot._apply_role_stats`); giáp ngực theo **vai trò** dùng chung hai phe.
- 5/8 SWAT (Assaulter, Marksman, Medic) không có tấm giáp.
- Ngưỡng xuyên tấm giáp cố định 0.50 → DMR (0.60) của địch trên tháp xuyên mọi giáp SWAT.
- Lính HQ đóng vai SUPPORT → có 2 tấm giáp + mũ 0.45, trái giả định A3.

## P2a.2 Data model mới
`scripts/ai/armor_profiles.gd` (`class_name ArmorProfiles`, const data, thuần):
```gdscript
const PROFILES := {
	# key: helmet_deflect, plates, plate_coverage, plate_rating, spread_mult, reaction, suppression_resist_add, bandage_mult, ap_rounds_chance
	"swat":      {"helmet_deflect": 0.45, "plates": 2, "plate_coverage": 0.70, "plate_rating": 0.70, "spread_mult": 0.80, "reaction": [0.30, 0.50], "suppression_resist_add": 0.20, "bandage_mult": 1.0},
	"swat_breacher": {"inherit": "swat", "plates": 3, "helmet_deflect": 0.55},
	"swat_marksman": {"inherit": "swat", "helmet_deflect": 0.35},
	"conscript": {"helmet_deflect": 0.08, "plates": 0, "plate_coverage": 0.0, "plate_rating": 0.0, "spread_mult": 1.80, "reaction": [0.90, 1.40], "suppression_resist_add": -0.20, "bandage_mult": 1.30},
	"guard":     {"helmet_deflect": 0.15, "plates": 0, "plate_coverage": 0.0, "plate_rating": 0.0, "spread_mult": 1.30, "reaction": [0.60, 0.90], "suppression_resist_add": 0.0, "bandage_mult": 1.30},
	"veteran":   {"helmet_deflect": 0.25, "plates": 1, "plate_coverage": 0.70, "plate_rating": 0.50, "spread_mult": 1.00, "reaction": [0.40, 0.60], "suppression_resist_add": 0.20, "bandage_mult": 1.30},
	"officer":   {"inherit": "veteran", "ap_rounds_chance": 1.0},
}
static func get_profile(key: String) -> Dictionary   # giải "inherit", trả bản merge
```
- `plate_coverage`: xác suất một phát trúng hitbox TORSO chạm tấm giáp (còn lại lọt khe/sườn → tính như torso không giáp).
- `plate_rating`: tấm giáp chặn đạn khi `armor_pen < plate_rating` (thay hằng 0.50 hiện tại).
- Phát bắn từ **sau lưng / sườn** (góc giữa `hit_dir` và hướng nhìn > 110°): coverage × 0.5 (giáp sau nhỏ hơn) — tùy chọn, bật bằng cờ.

## P2a.3 Áp dụng trong `SquadBot`
- Thêm `@export var armor_profile := ""`. Rỗng = hành vi cũ (5v5/demo không đổi). Khác rỗng → **ghi đè** helmet/plates/coverage/rating và nhân spread, cộng suppression_resist, bandage_time theo profile.
- `reaction`: thời gian trễ từ lúc thấy mục tiêu mới đến phát bắn đầu tiên (random trong khoảng). Hiện chưa có → thêm `_reaction_timer` đặt khi `_target_enemy` đổi sang bot khác; `_process_combat` không bắn khi timer > 0.
- `take_anatomical_hit` TORSO: `if torso_plate_left > 0 and randf() < coverage_eff and hit_armor_pen < plate_rating` → tấm giáp chặn.
- Đạn AP: bot có `ap_rounds_chance` → `armor_pen` của vũ khí đặt = max(pen, 0.75) với xác suất đó lúc spawn (sĩ quan luôn có).

## P2a.4 Gán profile trong `RaidManager`
- SWAT: BREACHER → `swat_breacher`, MARKSMAN → `swat_marksman`, còn lại `swat`.
- Địch: theo meta `profile` đã có từ `EnemyCamp` (conscript/guard/veteran/officer). **Bỏ** role SUPPORT cho HQ nếu profile là conscript/guard (dùng RIFLEMAN); chỉ veteran có thể là SUPPORT (LMG). Tower vẫn MARKSMAN nhưng DMR pen 0.60 < plate_rating 0.70 của SWAT → không xuyên.
- Bảng tham chiếu đạn (ghi chú, [Unverified] theo kiến thức chung về chuẩn NIJ): 5.56/7.62 đạn thường không xuyên tấm Level III+; chỉ AP (≥0.70) xuyên.

## P2a.5 Đo lường & tests
- `tools/lethality_report.gd` (headless batch): chạy N trận camp raid (AI hiện có, chưa có chiến dịch) và 5v5 có `armor_profile`; xuất theo **team**: số lần trúng theo bộ phận, tỉ lệ tấm giáp chặn, nguyên nhân chết (HEAD/CHEST/ABDOMEN/bleedout), số phát trúng trung bình trước khi chết, thời gian sống. Ghi vào `docs/LETHALITY.md` bảng trước/sau.
- Unit test (`tools/test_armor.gd`):
  1. `get_profile` merge `inherit` đúng.
  2. Profile rỗng → stats y như trước (regression 5v5).
  3. SWAT + DMR 0.60 vào ngực: tấm giáp chặn trong ~70% (±5%, 2000 mẫu, seed cố định); AP 0.75 → luôn xuyên.
  4. Conscript: phát ngực đầu tiên luôn gây chảy máu.
  5. Reaction: bot conscript không bắn trước 0.9s sau khi thấy mục tiêu mới.
- Mục tiêu tham chiếu (để hiệu chỉnh, không phải DoD cứng): trong camp raid **chưa có AI chiến dịch**, tỉ lệ "số phát trúng trung bình đến khi chết" SWAT/lính ≈ 1.8–2.5×; nếu > 3× → giảm coverage/helmet SWAT (tránh "trâu máu").

---

# PHASE 2 — GARRISON: ALERT LEVEL, NHIỆM VỤ GÁC/TUẦN TRA, MORALE (làm sau 2a)

## P2.0 Hiện trạng (vấn đề cần sửa)
- `start_live()` thả mọi bot ra AI 5v5. Địch không có intel nên chạy `_evaluate_search_tactics()` và đi lùng theo `_default_advance_reference()`, vốn là toạ độ của đấu trường 5v5, không phải của trại. Hậu quả: lính gác, tháp canh và tuần tra **bỏ vị trí đi lang thang**.
- Không có alert level chung. Mỗi bot tự tỉnh qua `_alert_timer` hoặc qua radio của 1 bot khác. Barrack tỉnh **ngay** khi nghe súng, trong khi spec 4.1 muốn trễ 5–10 s.
- `get_patrol_routes()` có dữ liệu nhưng chưa nơi nào dùng.
- Chưa có morale, rout, surrender (A3, A4).

## P2.1 File
```
scripts/ai/camp_garrison.gd   # MỚI  class_name CampGarrison extends Node — alert level, stimulus, QRF, body discovery, patrol check-in
scripts/ai/enemy_morale.gd    # MỚI  class_name EnemyMorale extends RefCounted — thuần, không đụng scene
scripts/ai/squad_bot.gd       # SỬA  duty (post/patrol/sleep), hook garrison, morale, rout, surrender
scripts/core/raid_manager.gd  # SỬA  tạo garrison, gán duty, HUD, win check 90%, phím G
scripts/ui/raid_hud.gd        # SỬA  dòng Alert / Morale
tools/test_garrison.gd        # MỚI  tests
tools/lethality_report.gd     # SỬA  thêm cột neutralized %, routs, surrenders, t_alert, t_combat
docs/GARRISON.md              # MỚI  mô tả luật + bảng số liệu đo
```
Mọi tính năng chỉ bật khi `bot.garrison != null`. Điều kiện đó chỉ đúng với địch trong RaidManager, khi `RaidManager.use_garrison := true` (static). 5v5 và BattleManager **giữ nguyên hành vi** (regression).

## P2.2 `CampGarrison`
```gdscript
enum Level { CALM, SUSPICIOUS, ALERT, COMBAT }
enum Stim { GUNSHOT_LOUD, GUNSHOT_SUPPRESSED, SAW_BODY, TOOK_HIT, CONTACT, PATROL_MISSING, NEAR_MISS }
signal level_changed(old_level: int, new_level: int, reason: String)
var level := Level.CALM
var last_stimulus_pos := Vector3.ZERO
func setup(camp: EnemyCamp, bots: Array[SquadBot]) -> void
func report_stimulus(kind: Stim, pos: Vector3, reporter: SquadBot) -> void
func report_contact(reporter: SquadBot, enemy: SquadBot) -> void   # bắt đầu đếm radio
func on_enemy_died(bot: SquadBot) -> void                          # body list, morale event, patrol tracking
func force_level(l: Level, reason := "debug") -> void              # phím G / tests
func get_stats() -> Dictionary  # {level, t_suspicious, t_alert, t_combat, routs, surrenders, qrf_sent, bodies_found}
func tick(delta: float) -> void  # gọi từ _physics_process; tests gọi trực tiếp với delta giả lập
```
Garrison tick trong `_physics_process`. Logic nặng chạy **1 Hz** (`POLL := 1.0`). Radio timer chạy mỗi frame vì rẻ.

### Chuyển mức
Mức đi lên ngay khi có stimulus. Mức đi xuống chỉ qua decay.

| Stimulus | Mức tối thiểu sau stimulus |
|---|---|
| GUNSHOT_SUPPRESSED (bot nghe được, tức là nằm trong noise_radius của súng SD), NEAR_MISS (đạn sượt, không trúng), SAW_BODY | SUSPICIOUS |
| GUNSHOT_LOUD (súng không giảm thanh), TOOK_HIT (bị trúng mà còn sống), PATROL_MISSING | ALERT |
| CONTACT xác nhận: reporter **còn sống và vẫn là combatant sau `RADIO_DELAY = 1.0 s`** kể từ lúc thấy SWAT | COMBAT |

- Ý đồ thiết kế: SWAT hạ gọn một lính trong 1 s (súng SD, headshot) thì trại **không** báo động. Luật này thưởng cho stealth và coordinated takedown, Phase 4 sẽ dùng.
- TOOK_HIT xử lý giống CONTACT: nếu lính bị trúng nhưng chết trước RADIO_DELAY thì mức không tăng.
- Decay:
  - SUSPICIOUS → CALM sau 45 s không có stimulus.
  - ALERT → SUSPICIOUS sau 90 s không có stimulus.
  - **Trại đã từng lên COMBAT thì mức sàn là ALERT**, không về CALM hay SUSPICIOUS nữa.
- Hằng số đặt dạng `const` ở đầu file, ghi chú [Unverified]. Chỉnh ở Phase 5.

### Hiệu ứng theo mức
- **CALM:**
  - Bot làm duty (P2.3).
  - Giữ nón nhìn hẹp hiện có (`_alert_timer <= 0`).
- **SUSPICIOUS:**
  - Chọn **1 cặp điều tra**: 2 bot awake gần `last_stimulus_pos` nhất, không lấy tower.
  - Gán `investigate(pos)` cho cặp này: đi nhanh tới điểm, nhìn quanh 6 s, rồi về duty.
  - Mọi bot awake: đặt `_alert_timer = max(.., 10)` để mở nón nhìn rộng.
  - Barrack vẫn ngủ.
- **ALERT:**
  - **Barrack:**
    - Mỗi bot gọi `schedule_wake(randf_range(5,10))`. Đây là bộ đếm ngược; hết giờ thì gọi `wake()`.
    - Bị trúng đạn hoặc địch tới gần ≤ 8 m thì tỉnh ngay (giữ logic proximity hiện có).
  - **QRF:**
    - Khi barrack tỉnh, gom tối đa **2 tổ × 6**, ưu tiên bot gần `last_stimulus_pos`.
    - Gán intel `last_stimulus_pos` cho QRF, theo cơ chế giống `on_squad_radio_callout`, để AI combat hiện có tự tiến tới.
    - Barrack còn lại: giữ cover gần barrack (duty = post tại cửa barrack gần nhất).
  - **Tower, gate, HQ:** giữ post (không đi lùng), mở nón nhìn rộng.
- **COMBAT:**
  - Mọi bot awake. Barrack nào chưa tỉnh thì rút delay xuống ≤ 2 s.
  - Broadcast vị trí SWAT gần nhất đã biết cho mọi bot **chưa có intel**: 1 lần mỗi 2 s, sai số ±3 m.
  - Tower, gate, HQ **vẫn không rời post**. Ngoại lệ: post bị flank, tức là có địch sau lưng ≤ 15 m.
    - Các bot này vẫn dùng combat AI.
    - Riêng `_pick_best_cover` chỉ được chọn trong bán kính `POST_LEASH = 8 m` quanh post.

### Body discovery & patrol check-in (poll 1 Hz)
- **Body:**
  - Garrison giữ danh sách xác địch chưa bị phát hiện.
  - Mỗi poll, xét các bot awake khi trại chưa lên COMBAT.
  - Nếu một xác cách bot ≤ 20 m, nằm trong nón nhìn và có LOS (kiểm bằng 1 raycast):
    - Báo `SAW_BODY` tại vị trí xác.
    - Đánh dấu xác đó đã bị phát hiện.
- **Patrol:**
  - Garrison theo dõi từng `group_id` tuần tra.
  - Khi 1 thành viên chết mà **chưa có ai CONTACT hoặc SAW_BODY** về bot đó, garrison đếm 30 s.
  - Hết 30 s thì báo `PATROL_MISSING` tại vị trí chết.

## P2.3 Duty trong `SquadBot`
```gdscript
var garrison: CampGarrison = null
var duty := ""                         # "post" | "patrol" | "sleep" | "" (không duty)
var duty_pos := Vector3.ZERO
var duty_yaw := 0.0
var duty_route := PackedVector3Array()
var _duty_idx := 0
var _duty_pause := 0.0
var _investigate_pos := Vector3.ZERO
var _investigate_timer := 0.0           # >0 ⇒ đang điều tra
var _wake_delay := -1.0                 # >=0 ⇒ đang đếm để tỉnh
var morale: EnemyMorale = null
var surrendered := false
var routing := false
func set_duty(kind: String, pos: Vector3, yaw: float, route := PackedVector3Array()) -> void
func investigate(pos: Vector3) -> void
func schedule_wake(delay: float) -> void
func is_combatant() -> bool             # alive and not surrendered
```
- **Trong `_evaluate_tactics()`:** nếu `garrison != null and not _has_intel` thì gọi `_evaluate_duty()` thay cho `_evaluate_search_tactics()`.
  - `post`:
    - Cách `duty_pos` > 1.5 m thì đi bộ về post.
    - Tới nơi thì đứng hoặc nấp, quay về hướng `duty_yaw`.
    - Tower và gate quét ±40° mỗi 4–6 s.
  - `patrol`:
    - Đi vòng `duty_route` (loop) ở **tốc độ đi bộ** `move_speed × PATROL_SPEED_MULT (0.40)`.
    - Dừng 1.5–3 s ở mỗi waypoint.
    - Cặp tuần tra: bot thứ 2 đi sau bot 1 khoảng 2–3 m. Cách làm đơn giản: cùng route, cùng start index, khởi hành trễ 1.2 s.
  - `investigate` được ưu tiên hơn duty khi `_investigate_timer > 0`.
  - Ở mức ALERT và COMBAT:
    - Bot `post` vẫn về post khi mất intel, không đi lùng.
    - Bot QRF và barrack không có post dùng search hiện có, nhưng **lấy `garrison.last_stimulus_pos` làm tham chiếu** thay cho `_default_advance_reference()`.
- **`_process_movement`:** thêm hệ số `_duty_speed_mult`, chỉ áp dụng khi bot không có intel. Giá trị: 1.0 mặc định, 0.40 khi patrol, 0.65 khi investigate.
- **Hooks** (chỉ khi `garrison != null`):
  - `on_enemy_gunshot`:
    - Báo `GUNSHOT_SUPPRESSED` nếu `WeaponSpecs.is_suppressed(shooter.weapon_kind)`, còn lại báo `GUNSHOT_LOUD`.
    - Bot **dormant** không `wake()` ngay:
      - Súng to: `schedule_wake(randf_range(5,10))`.
      - Súng SD trong noise_radius: `schedule_wake(randf_range(3,6))`.
  - Perception thấy SWAT: gọi `garrison.report_contact(self, enemy)`.
  - `take_anatomical_hit` mà bot còn sống: báo `TOOK_HIT`, qua radio delay như CONTACT.
  - Đạn bay sượt gần (đã có `apply_suppression` / `on_incoming_fire`): báo `NEAR_MISS`.
  - `_die`: gọi `garrison.on_enemy_died(self)`.
  - Tên biến và hàm trong code thật có thể khác spec. Subagent làm theo code hiện có và ghi lại chỗ lệch.

## P2.4 `EnemyMorale` (thuần)
```gdscript
const BASE := {"conscript": 40.0, "guard": 60.0, "veteran": 85.0, "officer": 90.0, "": 60.0}
const ROUT_BELOW := 25.0
const RALLY_ABOVE := 35.0
const SURRENDER_BELOW := 10.0
const SURRENDER_RANGE := 6.0
enum State { STEADY, SHAKEN, ROUT, SURRENDER }
var value: float
var base: float
var routing := false   # hysteresis
func _init(profile := "") -> void
func on_event(kind: String) -> void
func tick(delta: float, ctx: Dictionary) -> void
	# ctx: suppression (0..1), near_officer (bool), allies_near (int, ≤15 m), enemies_visible (int)
func state(enemy_dist_with_los: float) -> State   # INF nếu không thấy địch
```
| Sự kiện / điều kiện | Δ morale |
|---|---|
| `ally_died_near` (đồng đội chết ≤ 10 m) | −15 |
| `officer_died` (bất kỳ sĩ quan nào trong trại, tính 1 lần/sĩ quan) | −20 |
| `wounded` (bị trúng còn sống) | −10 |
| `flanked` (trúng từ sau lưng theo `_is_rear_hit`, hoặc thấy SWAT ở 2 hướng lệch > 90° trong 3 s) | −10 |
| `camp_combat` (trại lên COMBAT, 1 lần) | −5 |
| `suppression ≥ 0.6` | −6/s |
| `near_officer` (sĩ quan sống ≤ 15 m) | +3/s, tối đa bằng `base` |
| `allies_near ≥ enemies_visible` và suppression < 0.3 | +1/s, tối đa bằng `base` |

- Morale clamp trong 0..100.
- Xác định state theo thứ tự:
  1. `value < SURRENDER_BELOW` **và** `enemy_dist_with_los ≤ SURRENDER_RANGE` → SURRENDER.
  2. `value < ROUT_BELOW` → ROUT. Bot đang ROUT thì giữ ROUT cho tới khi `value ≥ RALLY_ABOVE`.
  3. `value < 50` → SHAKEN.
  4. Còn lại → STEADY.
- SHAKEN: spread × 1.15, không chủ động flank. Đây chỉ là chỉnh nhẹ trong SquadBot.
- Các hằng số là [Unverified], chỉnh ở Phase 5.

### Hành vi trong `SquadBot`
- Morale tick 4 Hz bằng timer, chỉ áp dụng cho địch có garrison. Khi sĩ quan chết, garrison phát `officer_died` cho mọi địch còn sống.
- **ROUT:**
  - Đặt `routing = true`.
  - Chạy về rally point, là tâm HQ (room "hq" từ `get_rooms()`). Fallback: điểm trong trại xa SWAT gần nhất.
  - Không bắn, trừ khi SWAT ≤ 8 m và có LOS.
  - Hết rout khi đủ cả 3 điều kiện: đã tới rally, 10 s không bị bắn, morale ≥ RALLY_ABOVE. Sau đó duty = post tại rally.
- **SURRENDER:**
  - Đặt `surrendered = true`, dừng lại, thả súng (`_drop_weapon_with_physics`), đặt `disarmed = true`, ngồi xuống (crouch).
  - Dùng pose disarmed hiện có. Chưa có anim giơ tay, ghi vào known issues.
  - Không bắn, không di chuyển.
  - SWAT không chọn làm mục tiêu: `_can_see_enemy` và perception bỏ qua bot có `not is_combatant()`. Đạn lạc vẫn có thể trúng (giữ vật lý).
  - Overhead label hiện "SURR".
- Ghi sự kiện bằng `RaidManager.record_event(bot, "surrendered" | "routed" | "rallied")`.

## P2.5 `RaidManager`
- Thêm `static var use_garrison := true`.
- Sau `_spawn_enemies`:
  - Tạo `CampGarrison` làm con của RaidManager, gọi `setup(camp, enemy_bots)`.
  - Gán duty theo group:
    - tower, gate, HQ → `post`, dùng pos/yaw lúc spawn.
    - patrol → `patrol` với `get_patrol_routes()[group_id]`. Route rỗng thì fallback về post.
    - barrack → `sleep` (dormant như hiện tại).
- Morale: `bot.morale = EnemyMorale.new(profile)`.
- Neutralized = số chết + số surrendered.
- **Win** (A4): neutralized ≥ 90% số địch thì:
  - Log "Camp neutralized (xx%)".
  - Đặt match outcome giống chỗ đang log "Camp cleared!".
- HUD thêm dòng: `Alert: COMBAT (t=42s) | Morale avg 48 | Rout 3 | Surr 1 | Neutralized 34/50`.
- Phím **G** (debug): `force_level(next)`.
- Mỗi lần đổi mức, log kèm lý do, ví dụ "GUNSHOT_LOUD by S1-2 @ (x,z)".
- Overhead label địch thêm ký hiệu trạng thái cá nhân:
  - `zZ` = đang ngủ.
  - `?` = đang điều tra.
  - `!` = có intel.
  - `RUN` = rout.
  - `SURR` = đầu hàng.

## P2.6 Tests — `tools/test_garrison.gd`
Yêu cầu chung: `extends SceneTree`, chạy được cả windowed lẫn headless, kết thúc bằng `quit(0|1)`, in `RESULT: N checks, M failed` và `TEST_GARRISON: PASS|FAIL`.

1. **EnemyMorale thuần:**
   - Conscript 40, sau 2× `ally_died_near` còn 10 → ROUT.
   - Thêm `wounded` → 0. SURRENDER chỉ khi `enemy_dist ≤ 6`; ở 10 m vẫn là ROUT.
   - `near_officer` trong 10 s làm morale tăng nhưng không vượt base.
   - Morale clamp trong 0..100.
   - ROUT → rally cần morale ≥ 35 (hysteresis).
2. **Garrison transitions** (đơn vị: gọi `tick(delta)` giả lập, reporter là bot thật hoặc stub):
   - LOUD → ALERT.
   - SD → SUSPICIOUS.
   - Decay đúng 45 s / 90 s.
   - Đã COMBAT thì mức sàn là ALERT.
   - CONTACT mà reporter chết trước 1.0 s → không lên COMBAT.
   - CONTACT mà reporter còn sống → lên COMBAT trong khoảng 1.0–1.2 s.
3. **Scene l2, trạng thái yên** (SWAT giữ ready_hold, địch live). Sau 20 s:
   - Level vẫn CALM.
   - Mọi bot `post` cách post ≤ 2 m.
   - Mỗi bot `patrol` đã đi ≥ 10 m và nằm gần route (≤ 3 m tới polyline).
   - Barrack vẫn dormant.
   - Test này bắt lỗi lang thang ở P2.0.
4. **Scene, súng to:** 1 SWAT bắn `ar` không giảm thanh (gọi `_emit_gunshot_audio` hoặc tương đương) trong noise_radius của ≥ 1 địch.
   - Trại lên ALERT trong ≤ 1 s.
   - Không barrack nào tỉnh trước 5 s, trừ trường hợp proximity.
   - Mọi barrack tỉnh trước 11 s.
   - QRF ≤ 12 bot, có intel trỏ tới `last_stimulus_pos`.
5. **Scene, súng SD:** bắn `ar_sd` (noise 12) cách địch gần nhất 15 m. Level không đổi, khớp §9 PLAN.
6. **Patrol missing:**
   - Giết 1 bot tuần tra (gọi `_die(null)`) ở xa mọi bot khác. Sau 30 s (cộng thời gian poll), trại lên ALERT với lý do PATROL_MISSING.
   - Biến thể: có bot thấy xác trước thì trại lên SUSPICIOUS và một cặp điều tra được gán.
7. **Surrender:** ép morale về 5 và đặt SWAT cách ≤ 6 m có LOS.
   - Bot chuyển sang `surrendered` và `disarmed`.
   - Perception của SWAT không chọn bot đó.
   - Số neutralized tăng.
8. **Regression:**
   - Bot không có garrison vẫn chạy `_evaluate_search_tactics` như cũ.
   - `test_armor`, `test_weapons`, `test_camp`, `test_anim_suite` pass như trước.
- Mô phỏng dài (30 s trở lên): ưu tiên gọi `garrison.tick()` với delta giả lập; nếu cần scene thật thì dùng `Engine.time_scale` ≤ 4. Ghi rõ đã làm cách nào.

## P2.7 Đo & DoD
- **Đo:**
  - `lethality_report.gd`: khi `use_garrison` bật, thêm các cột neutralized %, routs, surrenders, `t_alert`, `t_combat` (giây tính từ lúc live) và số QRF.
  - Ghi bảng trước/sau Phase 2 (l3, 12 trận) vào `docs/GARRISON.md`.
- **Kỳ vọng định tính** (không phải DoD cứng, vì AI SWAT chưa có chiến thuật):
  - Địch **không** còn lang thang khi CALM.
  - `t_alert` > 0, tức là SWAT phải vào gần mới bị phát hiện.
  - Có rout hoặc surrender trong trận dài.
- **Hiệu năng:**
  - l3 live vẫn ≥ 60 FPS (vsync) như Phase 2a, đo bằng `tools/perf_raid.gd`.
  - Mỗi lần garrison poll tốn ≤ 0.3 ms.
- **DoD:**
  - Tests P2.6 pass khi chạy windowed.
  - Regression pass.
  - Hiệu năng giữ được.
  - `docs/GARRISON.md` có số liệu.

---

# PHASE 3 — FIRETEAM: ĐỘI HÌNH, TASK API, BOUNDING OVERWATCH, FOCUS FIRE (làm sau Phase 2)

## P3.0 Hiện trạng & phạm vi
- Hiện trạng: mỗi SWAT tự chạy AI 5v5 riêng (`_evaluate_search_tactics` → `_default_advance_reference()` theo toạ độ đấu trường). Không có đội hình, không chia vai. Hai fireteam không có mục tiêu chung.
- Phase 3 làm **tầng chiến thuật** (§2: FireteamLeader → Task → SquadBot):
  - Toán đội hình.
  - Task API trong `SquadBot`.
  - `FireteamLeader`: đi đội hình khi chưa chạm địch, bounding overwatch khi đã chạm địch.
  - Focus fire có thứ tự ưu tiên.
- Phase 3 **chưa** có: RaidCommander/Planner, skill (frag/smoke/breach), cửa, Stack & Breach. Những phần này để Phase 4.
- Thay cho commander, `RaidManager` cấp cho mỗi fireteam 1 **route mục tiêu** cố định: insertion → cổng gần nhất → tâm HQ. Đây là placeholder cho đến Phase 4.
- Bật/tắt bằng `RaidManager.use_fireteams := true` (static). `bot.fireteam == null` ⇒ giữ đúng hành vi cũ (5v5, BattleManager, demo).

## P3.1 File
```
scripts/ai/swat/formation.gd        # MỚI  class_name Formation extends RefCounted — thuần toán
scripts/ai/swat/fireteam_leader.gd  # MỚI  class_name FireteamLeader extends RefCounted — mode machine, pairs, task phân phát
scripts/ai/squad_bot.gd             # SỬA  Task API, hook fireteam, focus fire SWAT
scripts/ai/squad_coordinator.gd     # SỬA  (nếu cần) focus target theo fireteam
scripts/core/raid_manager.gd        # SỬA  tạo 2 fireteam, route, tick 4 Hz, overlay T, HUD
tools/test_fireteam.gd              # MỚI
tools/lethality_report.gd           # SỬA  --fireteam=0|1 + cột progress/cohesion
docs/FIRETEAM.md                    # MỚI
```

## P3.2 `Formation` (thuần, không đụng scene)
```gdscript
enum Type { WEDGE, FILE, LINE, STACK_LEFT, STACK_RIGHT }
static func get_slots(type: Type, leader_pos: Vector3, heading: Vector3, n: int, spacing: float) -> Array[Vector3]
```
- Quy ước: slot 0 = `leader_pos`. `heading` được chuẩn hoá trên mặt phẳng XZ; heading bằng 0 thì dùng −Z.
  - **WEDGE:** slot 1 lệch trái-sau, slot 2 lệch phải-sau, slot 3 lệch trái-sau xa hơn, ... Góc khoảng 35° so với −heading, các slot cách nhau `spacing`.
  - **FILE:** các slot thẳng hàng phía sau, cách nhau `spacing`.
  - **LINE:** các slot ngang hai bên leader, xen kẽ trái/phải.
  - **STACK_LEFT / STACK_RIGHT:** hàng dọc sát tường (lệch ngang 0.6 m về phía trái/phải), cách nhau `max(0.9, spacing*0.35)`. Phase 4 sẽ dùng cho Stack & Breach.
- Không snap navmesh trong Formation (vì là hàm thuần). Leader snap bằng `NavigationServer3D.map_get_closest_point`.

## P3.3 Task API trong `SquadBot`
```gdscript
enum TaskKind { NONE, MOVE_TO, FOLLOW_SLOT, BOUND, OVERWATCH, HOLD }
var fireteam: FireteamLeader = null
var task_kind := TaskKind.NONE
var task_pos := Vector3.ZERO
var task_cover: CoverPoint = null       # BOUND/OVERWATCH/HOLD: cover được leader gán (có thể null)
var task_face := Vector3.ZERO           # hướng nhìn khi không có địch (sector)
var task_speed_mult := 1.0
func set_task(kind: TaskKind, pos: Vector3, cover: CoverPoint = null, face := Vector3.ZERO, speed_mult := 1.0) -> void
func clear_task() -> void
func task_arrived() -> bool             # trong 1.2 m của task_pos hoặc đã is_in_cover tại task_cover
func took_fire_recently(sec := 3.0) -> bool
```
- `_evaluate_tactics()` khi `fireteam != null`:
  - **Không có intel** → `_evaluate_task()` thay cho `_evaluate_search_tactics()`:
    - MOVE_TO / FOLLOW_SLOT: đi tới `task_pos`, tốc độ `move_speed × task_speed_mult`, quay theo `task_face`.
    - BOUND / OVERWATCH / HOLD: vào `task_cover` nếu có, không có thì đứng tại `task_pos`.
  - **Có intel:** giữ combat AI hiện có (bắn, reload, bandage, medic, né), nhưng **quyết định chọn cover** bị task chi phối:
    - BOUND: đi tới `task_cover` / `task_pos`. Bắn được khi dừng hoặc khi `can_fire_while_moving` hiện có cho phép. Không tự chọn cover khác, trừ khi `task_cover` bị chiếm hoặc bị flank (đã có logic `_is_protected_from` để nhận biết).
    - OVERWATCH / HOLD: ở lại cover hiện tại hoặc cover được gán để bắn. Không chủ động flank hay push. Chỉ đổi cover khi cover hiện tại không còn bảo vệ được trước threat. Khi đó chọn cover mới cách cover cũ ≤ 6 m.
  - Các trạng thái RELOADING, bandaging, medic aid, immobilized, stun giữ nguyên độ ưu tiên như hiện tại.
- `_process_movement`: nhân thêm `task_speed_mult` khi `fireteam != null and not _has_intel`.
- Nhớ thời điểm bị bắn (`on_incoming_fire` / `apply_suppression` / bị trúng) vào `_last_fired_upon_time` để phục vụ `took_fire_recently()`.

## P3.4 `FireteamLeader`
```gdscript
enum Mode { TRAVEL, BOUNDING, HOLD, ARRIVED }
var name := "Red"
var members: Array[SquadBot] = []       # thứ tự: BREACHER (point), RIFLEMAN, MEDIC, MARKSMAN/SUPPORT
var route: PackedVector3Array           # waypoint world, đã snap navmesh
var mode := Mode.TRAVEL
var spacing := 3.0                      # doctrine.formation_spacing (Phase 5)
var bound_length := 8.0                 # doctrine.bound_length
var travel_speed := 0.6                 # đi chiến thuật
func setup(name: String, bots: Array[SquadBot], route: PackedVector3Array, camp: EnemyCamp, nav_map: RID) -> void
func tick(delta: float) -> void         # gọi 4 Hz từ RaidManager
func alive_members() -> Array[SquadBot]
func get_debug() -> Dictionary          # {mode, slots, bound_targets, pairs, route_idx, progress_m}
func get_stats() -> Dictionary          # {progress_m, swaps, contact_time, avg_slot_err, max_spread}
```
- **Point** = thành viên sống đầu tiên trong `members`. `route_idx` tăng khi point cách waypoint < 2.5 m.
- **TRAVEL** (chưa có thành viên nào có intel; không ai bị bắn trong 3 s):
  - Point nhận MOVE_TO tới waypoint kế, `speed_mult = travel_speed`, `face` = hướng đi.
  - Các thành viên khác nhận FOLLOW_SLOT tại `Formation.get_slots(type, point_pos, heading, n, spacing)[i]` (đã snap navmesh), `speed_mult = travel_speed × 1.15` để bắt kịp. `face` xoè theo sector: trái / phải / sau với người cuối.
  - Kiểu đội hình:
    - FILE khi point ở trong `camp_bounds` nới thêm 4 m, hoặc cách cổng ≤ 12 m.
    - Ở ngoài thì WEDGE.
  - **Cohesion:** có thành viên cách slot > `spacing × 2.5` thì point đứng chờ (speed_mult 0). Chờ quá 6 s mà vẫn kẹt thì bỏ qua thành viên đó.
- **BOUNDING** (bất kỳ thành viên nào có intel hoặc `took_fire_recently()`):
  - Chia cặp từ các thành viên còn sống, theo thứ tự:

    | Số người sống | Cặp A | Cặp B |
    |---|---|---|
    | 4 | 0, 1 | 2, 3 |
    | 3 | 0, 1 | 2 |
    | 2 | 0 | 1 |
    | 1 | không chia cặp, dùng combat AI mặc định với task HOLD | |

  - Cặp đang **di chuyển** nhận BOUND tới cover được chọn như sau:
    - Ứng viên: cover point cách tâm cặp 3..`bound_length` m.
    - Phải "đi tới trước": `dot(dir_to_cover, route_heading) > 0.3`.
    - Chưa bị reserve.
    - Ưu tiên cover có `protection_dir` hướng về threat (dùng `_last_known_enemy_pos` gần nhất của đội).
    - Mỗi người 1 cover, 2 cover cách nhau ≤ 4 m.
    - Không có cover hợp lệ: nếu không ai trong đội thấy địch thì BOUND tới điểm trên route cách `bound_length`, ngược lại thì HOLD.
  - Cặp còn lại nhận **OVERWATCH** (giữ cover hiện tại; đang đứng giữa trống thì lấy cover gần nhất trong 6 m).
  - **Đổi vai** khi:
    - mọi thành viên cặp BOUND đều `task_arrived()` và cặp OVERWATCH đã ở trong cover ≥ 1 s; hoặc
    - cặp BOUND hết hạn 8 s.
  - Đếm `swaps`.
  - Quay về TRAVEL khi 6 s không thành viên nào có intel và không ai bị bắn.
- **ARRIVED:** point tới waypoint cuối → HOLD: mọi người vào cover trong 10 m quanh mục tiêu, mặt hướng ra ngoài. Phase 4 sẽ thay phần này bằng clear phòng.
- Không bao giờ có 2 cặp cùng BOUND.

## P3.5 Focus fire (chỉ SWAT có `fireteam != null`)
- Trong `_score_visible_enemy()`, cộng điểm thêm cho SWAT trên score hiện có:
  - **+14** địch đang bắn hoặc nhắm một SWAT: `bot._target_enemy` là đồng đội và `bot._has_visual_los`.
  - **+10** sĩ quan (meta `profile == "officer"`).
  - **+6** súng máy (`role == SUPPORT`).
- Các hằng số đặt `const`, ghi chú [Unverified], sẽ chuyển vào doctrine ở Phase 5.
- Focus target báo qua coordinator, giữ nguyên cơ chế cũ.

## P3.6 `RaidManager`
- `static var use_fireteams := true`. Sau `_spawn_swat` thì tạo 2 `FireteamLeader` ("Red" = S1-*, "Blue" = S2-*).
- **Route** cho mỗi đội:
  - Lấy insertion của đội → cổng (`get_gates()`) gần insertion nhất → tâm room "hq" (fallback: tâm camp).
  - Hai đội ưu tiên khác cổng nếu có ≥ 2 cổng.
  - Waypoint lấy từ `NavigationServer3D.map_get_path(...)`, lọc còn các điểm cách nhau ≥ 6 m.
- Tick leader **4 Hz** trong `_physics_process` khi `is_live`.
- HUD thêm dòng: `Red: BOUNDING swaps 3 prog 42m | Blue: TRAVEL prog 30m`.
- **Overlay (phím T, đã có):** vẽ route, slot đội hình và bound target của mỗi đội. Dùng ImmediateMesh / MeshInstance3D nhẹ, chỉ khi overlay bật.
- Log khi đổi mode ("Red: TRAVEL → BOUNDING (contact)").

## P3.7 Tests — `tools/test_fireteam.gd`
Yêu cầu chung: chạy windowed, `quit(0|1)`, in `RESULT: N checks, M failed` và `TEST_FIRETEAM: PASS|FAIL`. Thời gian tính theo `Engine.physics_ticks_per_second` thật (raid đang chạy 30 Hz).
1. **Formation thuần:**
   - Mỗi type trả đúng số slot với n = 1..6. Slot 0 = leader.
   - 2 slot bất kỳ cách nhau ≥ 0.9 × spacing (STACK: ≥ 0.85 m).
   - WEDGE/FILE: mọi slot ≠ 0 nằm phía sau leader (`dot(slot - leader, heading) < 0`).
   - LINE: các slot nằm ngang, `|dot| < 0.2·spacing`.
   - STACK_LEFT lệch sang trái, STACK_RIGHT lệch sang phải.
   - Heading bằng 0 không gây NaN.
2. **Chia cặp:** 4/3/2/1 người sống cho ra cặp đúng bảng P3.4. Thành viên chết thì được chia lại cặp.
3. **Scene l2, travel** (địch giữ ready_hold và bị đặt vision ngắn để không chạm). Sau 20 s game:
   - Mỗi đội tiến ≥ 15 m dọc route.
   - Sai số slot trung bình của follower ≤ 3 m.
   - Độ trải đội (max khoảng cách tới point) ≤ 4 × spacing.
   - Mode = TRAVEL.
4. **Scene, contact giả lập** (gọi `on_incoming_fire` / đặt intel bằng một bot địch thật đứng xa, bị held):
   - Trong ≤ 0.5 s chuyển sang BOUNDING.
   - Trong 25 s có ≥ 2 lần đổi vai.
   - Ở mọi tick lấy mẫu: không có thành viên của cả 2 cặp cùng mang task BOUND.
   - Đội tiến ≥ 5 m dọc route.
   - 6 s sau khi bỏ intel thì về TRAVEL.
5. **Focus fire:** dựng 4 địch cùng khoảng cách: (a) đang nhắm 1 SWAT, (b) officer, (c) SUPPORT, (d) thường. Score SWAT phải theo thứ tự a > b > c > d. Bot không có fireteam thì score giữ nguyên như cũ.
6. **Regression:**
   - `fireteam == null` vẫn đi `_evaluate_search_tactics`.
   - `test_garrison`, `test_camp`, `test_weapons`, `test_armor`, `test_anim_suite`, `validate_anims` pass.

## P3.8 Đo & DoD
- `lethality_report.gd --fireteam=0|1`: l3, 12 trận, seeds 1000–1011. Thêm cột:
  - quãng đường tiến của đội;
  - số lần đổi vai;
  - thời gian tới cổng;
  - SWAT sống, neutralized %, tỷ lệ hits-to-death.
- Ghi bảng trước/sau vào `docs/FIRETEAM.md`.
- **Kỳ vọng định tính** (không phải DoD cứng; chưa có skill và commander):
  - SWAT đi thành đội hình, không còn tản ra.
  - Khi chạm địch thì luân phiên bắn và tiến.
  - Tỷ lệ chết của SWAT không tệ hơn rõ rệt so với hiện tại.
- **Hiệu năng:** l3 live vẫn ≈ 58–60 FPS vsync (`tools/perf_raid.gd`). Leader tick ≤ 0.3 ms mỗi lần.
- **DoD:**
  - Tests P3.7 pass khi chạy windowed.
  - Regression pass.
  - Hiệu năng giữ được.
  - `docs/FIRETEAM.md` có số liệu.
  - Quan sát windowed: đội di chuyển đúng đội hình (chụp 1 screenshot overlay T lưu vào `docs/img/` nếu được).

---

# PHASE 7 — SMOKE KHI CẮT QUA SÂN & CHỌN FLASH / FRAG KHI VÀO PHÒNG

## P7.0 Hiện trạng (đo 10 trận, preset 2, seed 2000–2009, cap 240 s)
- 0/10 thắng, SWAT KIA 6.7/8, phòng clear 1.1/11. 45/64 KIA ở CLEAR; **32/64 ở `CLEARING:APPROACH`** (cả đội đi hàng dọc
  giữa sân tới cửa), kẻ bắn chủ yếu là địch trên mặt đất trong sân (`killer_camp_ground_*` = 46).
- `StackBreachDrill` APPROACH: tối đa 1 smoke (`APPROACH_MAX_SMOKES`), chỉ khi khoảng cách ≥ 10 m và thành viên có intel,
  ném 1 lần duy nhất lúc bắt đầu. Chỉ SUPPORT có smoke (2), RIFLEMAN 0.
- BREACH_FLASH: **luôn** flash, rồi thêm frag nếu `frag_entry` (= alert ≥ 2, gần như luôn đúng) → tốn cả hai, không theo tình huống.

## P7.1 Phạm vi file
| File | Thay đổi |
|---|---|
| `scripts/ai/swat/drills.gd` | `StackBreachDrill`: phase con SCREEN trong APPROACH, re-smoke, `choose_entry_tool()`; bỏ "flash + frag" cố định |
| `scripts/ai/swat/raid_commander.gd` | truyền `combat` + `intel` vào drill thay `frag_entry`; cộng metrics từ drill |
| `scripts/ai/swat_classes.gd` | RIFLEMAN `"smokes": 0 → 1` |
| `tools/test_room_entry.gd` (mới) | unit test các hàm thuần |
Không đổi `SmokeGrenade`, `FragGrenade`, `SwatSkills` (chỉ gọi `SwatSkills.execute`/`can_use`).

## P7.2 Smoke khi cắt qua sân (APPROACH)
Hằng số mới trong `StackBreachDrill`:
`SCREEN_MIN_DIST := 8.0`, `SCREEN_MAX_SMOKES := 2`, `SCREEN_SETTLE := 1.1` (s, fuse 0.85 + nở mây),
`APPROACH_MAX_SMOKES := 3` (tổng mỗi drill), `RESMOKE_CD := 3.0`, `RESMOKE_FIRE_WINDOW := 1.5`, `SMOKE_PUSH := 3.0`, `THREAT_DEDUPE := 6.0`.
Biến mới: `combat := false` (commander set), `intel: IntelMap = null`, `approach_smokes := 0`, `_screen_t := -1.0`, `_resmoke_cd := 0.0`.

1. **Mối đe dọa đã biết** — `static func known_threats(members) -> Array[Vector3]`: `get_threat_pos()` của thành viên có
   `has_intel()`, khử trùng lặp trong `THREAT_DEDUPE` (2D). Không dùng vị trí thật của địch (không gian lận).
2. **Vị trí smoke** — `static func screen_point(from: Vector3, to: Vector3, threat: Vector3, push := SMOKE_PUSH) -> Vector3`:
   điểm gần `threat` nhất trên đoạn `from→to` (2D, y = 0), đẩy thêm `push` m về phía `threat`. Thuần, có test.
3. **SCREEN** (đầu APPROACH, một lần): nếu `combat` và khoảng cách centroid→`_entry_outside` ≥ `SCREEN_MIN_DIST` và có threat:
   ném tối đa `SCREEN_MAX_SMOKES` (mỗi threat một quả, người ném khác nhau, ưu tiên người có smoke gần điểm ném nhất,
   qua `SwatSkills.execute(SMOKE, …)` — nó tự kiểm tầm 3.5–22 m). Nếu ném ≥ 1: mọi thành viên `HOLD` tại chỗ
   (`set_task(HOLD, global_position, get_current_cover(), center, 0.0)`) trong `SCREEN_SETTLE` rồi mới chạy.
   Không có threat / không có smoke / không combat → đi ngay như cũ. `approach_timeout` cộng thêm `SCREEN_SETTLE` khi có chờ.
   Thay thế `_smoke_cover()` cũ (xóa hoặc để nó gọi logic mới).
4. **Re-smoke** (APPROACH và STACK, mỗi tick, khi `_resmoke_cd <= 0` và `approach_smokes < APPROACH_MAX_SMOKES`):
   nếu có thành viên `took_fire_recently(RESMOKE_FIRE_WINDOW)` và `has_intel()` và
   `not SmokeGrenade.blocks_segment(member_pos + 1.4y, threat + 1.4y)` → ném smoke tại
   `screen_point(member_pos, _entry_outside, threat)` (người ném = thành viên có smoke gần nhất). Đặt `_resmoke_cd = RESMOKE_CD`.
   Không dừng đội khi re-smoke.

## P7.3 Chọn công cụ vào phòng (BREACH_FLASH)
`enum EntryTool { NONE, FLASH, FRAG }`. Hằng số: `FRAG_MIN_OCCUPANTS := 2`, `FRAG_HEAT := 1.5`
(ngưỡng `IntelMap.sample(center)`; subagent kiểm thang đo heat thực tế trong `intel_map.gd` và chỉnh nếu vô lý, ghi lại trong báo cáo).

- `func estimate_occupants(members, enemy_bots) -> int`: số địch còn sống, **chưa đầu hàng**, nằm trong `room` mà team
  "biết": có thành viên có `has_intel()` với `get_threat_pos()` nằm trong room (2D, nới 1 m), HOẶC thành viên có LOS tới
  nó (`member._point_has_los_to(member_eye, enemy_pos)` nếu hàm dùng được từ ngoài; nếu không, dùng tiêu chí intel thôi).
- `func room_has_surrendered(enemy_bots) -> bool`: có địch `surrendered` hoặc `routing` trong room.
- `static func choose_entry_tool(occupants: int, heat: float, combat: bool, has_frag: bool, has_flash: bool, soft_targets: bool) -> EntryTool` (thuần):
  1. `soft_targets` (đầu hàng/rout trong phòng) → FLASH nếu có, không thì NONE (không frag người đầu hàng).
  2. `combat and has_frag and (occupants >= FRAG_MIN_OCCUPANTS or heat >= FRAG_HEAT)` → FRAG.
  3. `has_flash` → FLASH.
  4. `has_frag and combat and occupants >= 1` → FRAG.
  5. còn lại → NONE.
- Thực thi trong BREACH_FLASH: mở/breach cửa như cũ. Sau đó:
  - FLASH: ném flash như code cũ (người có flash), vào phòng sau `wait_t` như cũ.
  - FRAG: `_throw_room_frag()`; nếu thành công chờ `FRAG_ENTRY_WAIT`; **nếu ném thất bại** (`frag_plan` không an toàn) → fallback FLASH.
  - NONE: vào sau `wait_t`.
  - **Không bao giờ ném cả hai** cho cùng một lần vào.
- Biến kết quả: `entry_tool: EntryTool` (để commander đọc), log qua commander: `"%s entry %s: %s (occ=%d heat=%.1f)"`.

## P7.4 Commander
- Thay `ft._active_drill.frag_entry = _current_alert() >= 2` bằng `combat = _current_alert() >= 2` và `intel = intel`.
- Khi drill xong/hủy (trước khi `_active_drill = null` trong FireteamLeader thì không đọc được) → đọc từ drill khi
  `start_room_clear` chạy ở tick tiếp: đơn giản nhất là drill giữ tham chiếu `stats: Dictionary` do commander truyền vào
  (`metrics`), drill tự cộng: `room_smokes`, `entry_frag`, `entry_flash`, `entry_none`.
- `run_scenario.gd` đã xuất toàn bộ `metrics` → không cần sửa.

## P7.5 Loadout
`swat_classes.gd` RIFLEMAN `"smokes": 1`. Không đổi class khác.

## P7.6 Tests — `tools/test_room_entry.gd` (extends SceneTree, headless được, in `RESULT: N checks, M failed` và `TEST_ROOM_ENTRY: PASS/FAIL`, `quit(0/1)`)
- `screen_point`: threat vuông góc giữa đoạn → điểm giữa + push; threat vượt đầu đoạn → kẹp vào đầu mút; y = 0.
- `choose_entry_tool`: đủ 5 nhánh ở P7.3 + ưu tiên soft_targets + không có gì → NONE.
- `known_threats` dedupe: dùng bot giả nếu tạo SquadBot quá nặng thì bỏ test này và ghi lý do.
- Không hồi quy: `tools/test_phase4.gd`, `tools/test_phase5_6.gd`, `tools/test_fireteam.gd` vẫn PASS.

## P7.7 DoD
- Tất cả test trên PASS, không có `SCRIPT ERROR` khi chạy `run_scenario.gd` 1 trận.
- Log cho thấy cả FLASH và FRAG được chọn tùy phòng, có smoke SCREEN trong APPROACH.
- Đánh giá (Opus làm): 10 trận seed 2000–2009 so với P7.0 — mục tiêu giảm `CLEAR/CLEARING:APPROACH_in` KIA.

---

# PHASE 8 — BẢNG CHIẾN THUẬT CỦA LEADER (TACTICAL BOARD, LIVE MINIMAP)

## P8.0 Mục tiêu
Một bảng ở **góc dưới phải** màn hình Camp Raid cho người xem biết chỉ huy SWAT đang làm gì: phase của commander,
mỗi team đang làm gì / đi đâu / clear phòng nào bằng gì, vẽ live trên bản đồ trại nhìn từ trên xuống.
Bảng hiển thị **những gì leader biết** (intel của SWAT), không phải vị trí thật của mọi địch.

## P8.1 File
| File | Thay đổi |
|---|---|
| `scripts/ui/tactical_board.gd` (mới) | `class_name TacticalBoard extends Control`; vẽ bằng `_draw()` |
| `scripts/ui/raid_hud.gd` | tạo board, `set_board_source(mgr)`, `cycle_board()` |
| `scripts/core/raid_manager.gd` | gọi `_hud.set_board_source(self)` khi build; phím **M** → `_hud.cycle_board()`; thêm `[M] board` vào dòng phím HUD |
| `scripts/ai/swat/raid_commander.gd` | thêm `get_board_state() -> Dictionary` (chỉ đọc, không đổi hành vi) |
| `scripts/ai/swat/fireteam_leader.gd` | thêm `get_board_info() -> Dictionary` (chỉ đọc) |
| `tools/test_tactical_board.gd` (mới) | test |

## P8.2 Dữ liệu (getter chỉ đọc)
`FireteamLeader.get_board_info()`:
`{ "name", "mode": String, "alive": int, "total": int, "leader_pos": Vector3 (thành viên sống đầu tiên),
  "members": Array[{ "pos": Vector3, "alive": bool, "role": String (class_tag), "crawling": bool, "task": String }],
  "route_rest": PackedVector3Array (route từ route_idx tới hết), "bound_targets": Array[Vector3],
  "drill_room": String ("" nếu không CLEARING), "drill_phase": String (tên phase StackBreachDrill), "entry_tool": String ("" / FLASH / FRAG / NONE nếu drill có) }`
`RaidCommander.get_board_state()`:
`{ "phase": String, "phase_time": float, "time": float, "approach": String, "alert": int,
  "breach_gate": int, "rally": Vector3,
  "rooms": { room_id: { "state": "cleared" | "clearing" | "assigned" | "open", "team": String } },
  "team_target": { team_name: room_id },   # từ _team_room
  "known_threats": Array[Vector3],          # get_threat_pos() của SWAT còn sống có has_intel(), dedupe 4 m
  "teams": Array[Dictionary] (get_board_info của từng fireteam) }`
Trạng thái phòng: cleared nếu trong `cleared_rooms`; clearing nếu team sở hữu đang `is_clearing_room()` với room đó;
assigned nếu có trong `_rooms_in_progress`; còn lại open. Viết phần suy ra này thành
`static func room_state(room_id, cleared: Dictionary, in_progress: Dictionary, clearing_rooms: Dictionary) -> String` để test.

## P8.3 Vẽ (`TacticalBoard`)
- Kích thước: chế độ `NORMAL` 380×320 px, `LARGE` 620×520 px, `HIDDEN`. Phím M xoay vòng NORMAL → LARGE → HIDDEN. Neo góc dưới phải, lề 12 px.
- Nền bán trong suốt tối (`Color(0.05,0.07,0.09,0.82)`), viền mảnh; tiêu đề 1 dòng trên cùng:
  `CMD: CLEAR 42s | Alert COMBAT | Rooms 3/11`. Dưới bản đồ: 1 dòng mỗi team, màu theo team, ví dụ
  `RED 3/4  CLEARING B2_R1 · STACK · FLASH` hoặc `BLUE 4/4  BOUNDING → B2_R0`.
- Bản đồ: vùng thế giới = AABB trại (`get_camp_bounds()`) nới 25 m, mở rộng để chứa mọi SWAT còn sống + rally; giữ tỉ lệ (letterbox).
  Trục: x thế giới → phải, z thế giới → xuống. Hàm thuần
  `static func world_to_board(p: Vector3, world: Rect2, board: Rect2) -> Vector2` (giữ tỉ lệ, căn giữa) — có test.
- Lớp vẽ (dưới → trên):
  1. Hàng rào trại: chữ nhật viền xám. Cổng: vạch ngắn; cổng đang breach (`breach_gate`) màu vàng.
  2. Phòng: hình chữ nhật từ `RoomVolume.bounds` (x,z). open = viền xám mờ; assigned = viền màu team; clearing = viền màu team dày + nhấp nháy nhẹ (alpha theo `sin(t*6)`); cleared = tô xanh lá mờ + dấu ✓ (vẽ 2 đoạn thẳng).
  3. Khói: `SmokeGrenade.active_clouds` đang active → tròn xám bán trong suốt bán kính `SMOKE_RADIUS` (quy đổi tỉ lệ).
  4. Route còn lại của mỗi team: polyline nét đứt màu team (alpha 0.6), mũi tên ở điểm cuối. Bound targets: chấm vàng nhỏ.
  5. Mối đe dọa đã biết: dấu "x" đỏ nhỏ (không vẽ địch không ai thấy).
  6. Rally point: tam giác nhỏ trắng.
  7. SWAT: chấm tròn màu team (Red `Color(1,0.35,0.3)`, Blue `Color(0.35,0.6,1)`; team khác / sau merge giữ màu team hiện tại); leader có viền trắng;
     đang bò = chấm nhỏ hơn; chết = dấu "x" xám tại chỗ chết (lưu vị trí cuối cùng thấy còn sống).
- Cập nhật: đọc `get_board_state()` 10 Hz (timer), `queue_redraw()` mỗi frame chỉ khi board không HIDDEN (để nhấp nháy mượt; nếu tốn thì giảm còn 15 Hz).
  Không tạo Node mỗi frame; font dùng `ThemeDB.fallback_font`, cỡ 12 (13 ở LARGE).
- Khi chưa có commander (preview / tắt commander): vẽ bản đồ + phòng, tiêu đề `CMD: —`.
- `mouse_filter = MOUSE_FILTER_IGNORE` để không chặn camera.

## P8.4 Hiệu năng
Mục tiêu < 0.3 ms/frame cho `_draw` ở NORMAL trên preset 2 (đo bằng `Time.get_ticks_usec()` trong test, in ra, không fail nếu vượt — chỉ cảnh báo).

## P8.5 Tests — `tools/test_tactical_board.gd`
Chạy được **có cửa sổ** (không `--headless`): `Godot --path . --script res://tools/test_tactical_board.gd`.
- `world_to_board`: góc/tâm thế giới map đúng góc/tâm board; giữ tỉ lệ khi world không vuông.
- `room_state`: 4 trạng thái.
- Tích hợp: load `camp_raid.tscn` như `tools/run_scenario.gd` (preset 2, seed 2000), spawn, `start_live()`, `Engine.time_scale = 4`,
  chạy tới khi commander vào CLEAR hoặc 150 s mô phỏng; kiểm `get_board_state()` có `teams.size() == 2`, `rooms.size() > 0`,
  mỗi team có `mode` hợp lệ; board tồn tại trong HUD và đang hiển thị NORMAL.
  Lưu ảnh màn hình (NORMAL rồi LARGE) vào `user://tactical_board_normal.png` / `user://tactical_board_large.png`
  (`get_viewport().get_texture().get_image().save_png(...)`, sau 2 frame vẽ), in đường dẫn tuyệt đối (`ProjectSettings.globalize_path`).
- In `RESULT: N checks, M failed` và `TEST_TACTICAL_BOARD: PASS/FAIL`, `quit(0/1)`.
- Không hồi quy: `test_phase4`, `test_phase5_6`, `test_fireteam`, `test_room_entry` PASS.

## P8.6 DoD
Test PASS; ảnh chụp cho thấy bảng ở góc dưới phải, không che bảng thông tin trái-trên và log phải-trên; phím M hoạt động;
không `SCRIPT ERROR` khi chạy `run_campaign.bat` / `run_scenario.gd`.

---

# PHASE 9 — SWAT TUNING (đo → chẩn đoán → sửa chiến thuật → tune tham số → kiểm chứng)

> Trạng thái: **Draft (2026-12-02)**, chờ duyệt. Ngoài phạm vi: đổi độ khó địch (xem P9.8), RL (để sau Phase 9).

## P9.0 Hiện trạng (đo 2026-12-02, sau Phase 7)
Lệnh: `eval_doctrine.gd --doctrine=baseline --seeds=20 --start_seed=2000 --preset=2 --jobs=6` → `training/eval20_p7_baseline.json`.
Thời gian thực: **183 s cho 20 trận với 6 job** (≈ 9 s/trận khi chạy song song; máy 16 luồng).

| Chỉ số | Giá trị |
|---|---|
| Win | 1/20 (5%) |
| SWAT KIA / WIA | 6.65 / 1.25 trên 8 (phân bố KIA: 8→6 trận, 7→8, 6→3, ≤4→3) |
| Enemy killed / surrendered | 22.6 / 1.0 trên 50 |
| Chạm cap 240 s | 13/20 |
| Phòng: bắt đầu / clear | 3.1 / 1.35 mỗi trận (preset 2 có 11 phòng) |
| Thời gian TB theo phase (s) | RECON 5.1, INFILTRATE 1.4, **BREACH 110.5**, CLEAR 48.1, ABORT 57.4 |
| Gate | thành công 0.7, thất bại 0.3; aborts 0.85/trận |
| peel_backs / regroups | **0 / 0** → hai cơ chế này không bao giờ kích hoạt |

KIA theo ngữ cảnh (tổng 133 KIA / 20 trận):
| Ngữ cảnh | KIA | % |
|---|---|---|
| `CLEAR/CLEARING:APPROACH_in` (từ vị trí hiện tại tới cửa phòng, trong trại) | 63 | **47%** |
| `BREACH/BOUNDING_out` (bounding ngoài hàng rào) | 20 | 15% |
| `CLEAR/CLEARING:STACK_in` | 10 | 8% |
| `ABORT/BOUNDING_in` | 10 | 8% |
| Kẻ bắn `camp_ground` (lt15 + lt30 + ge30) | 76 | 57% |
| Kẻ bắn `camp_elev_ge30` (tháp/mái) | 16 | 12% |

Vấn đề với ES và doctrine:
1. `best_doctrine` (sau training) **kém hơn** baseline trên 100 seed: fitness −141.2 so với −129.5, KIA 4.43 so với 3.85 (`best_eval_100.json` vs `baseline_eval_100.json`).
   [Inference] Nguyên nhân có thể là (a) chọn best theo 1 mẫu nhiễu (k=4 seed), (b) train ở preset 0 / cap 180 nhưng eval ở preset 2 / cap 240.
2. **5/17 gene không được code nào đọc**: `suppress_bias`, `frag_min_targets_x2`, `stealth_patience`, `prio_officer`, `prio_threat_ally`.
3. Hằng số chiến thuật quan trọng vẫn hardcode (`ROOM_START_DIST=45`, `DRILL_TRIGGER_DIST`, `SCREEN_*`, `RESMOKE_CD`, `BOUND_TIMEOUT`, `COHESION_*`…).
4. `_pick_room_for()` chọn phòng **gần nhất theo khoảng cách**, không xét mức phơi lộ. Drill bắt đầu APPROACH khi tâm đội cách cửa ≤ 45 m → đội băng qua sân trống dài, khớp với 47% KIA ở APPROACH.
5. Win ≈ 0 nên fitness hiện tại chủ yếu phản ánh KIA và thời gian; thiếu tín hiệu tiến độ (số phòng clear).

## P9.1 Mục tiêu & DoD (theo mốc; ngưỡng là mục tiêu thiết kế, hiệu chỉnh sau M1)
| Mốc | Dev set (60 seed 2000–2059, preset 2) | Bước |
|---|---|---|
| M1 — sửa chiến thuật | KIA `APPROACH_in` giảm ≥ 40% so với P9.0; rooms_cleared ≥ 3.0; win không giảm | B |
| M2 — tune tham số | Win ≥ 20%, KIA TB ≤ 5.0 | C + D |
| M3 — kiểm chứng | Trên **held-out 100 seed (3000–3099)**: doctrine mới tốt hơn baseline có ý nghĩa thống kê (P9.2) | E |

Mục tiêu dài hạn §1 (win ≥ 80%, KIA ≤ 1.5) giữ làm hướng, không phải DoD của Phase 9.

## P9.2 Quy trình & quy tắc chấp nhận thay đổi
Mỗi thay đổi (code hoặc doctrine): **giả thuyết → sửa → eval dev set (paired, cùng seed) → so sánh → giữ/bỏ**.
- Bộ seed cố định, không chồng chéo: **train 5000–5999**, **dev 2000–2059**, **held-out 3000–3099** (chỉ dùng ở M3).
- **Cập nhật sau A/A test (2026-12-02)**: sim không cho kết quả giống nhau khi chạy lại cùng seed; với 30 seed nửa CI ≈ ±38 fitness, ±1.1 KIA.
  → Quyết định giữ/bỏ dùng **60 seed (2000–2059)**; 30 seed đầu chỉ để thử nhanh. Chỉ fitness/KIA/win dùng để quyết định, metric chẩn đoán chỉ để giải thích.
- So sánh bằng `tools/analysis/compare_evals.py` (Python stdlib): ghép cặp theo seed, Δ trung bình và **95% CI bootstrap (10 000 lần, RNG seed cố định)** cho fitness, KIA, win, rooms_cleared, và Δ từng `kia_ctx`.
- **Giữ** khi cận dưới CI của Δfitness > 0, **hoặc** cận trên CI của ΔKIA < 0 mà win không giảm. Ngược lại: bỏ, hoặc ghi "không kết luận" và chạy lại với 60 seed.
- Mỗi quyết định ghi 1 dòng vào `docs/tuning-log.md` (ngày, thay đổi, file eval, Δ ± CI, quyết định).
- **Cập nhật 2026-12-03 — mốc gộp:** 4 lần chạy mốc cùng code (gene = 0) lệch nhau tới 0.5 KIA, 11 fitness, 3.3% win. Từ nay:
  - **Mốc** = gộp 4 file `20261202_dev60_a0_base`, `20261203_d0_measure`, `20261203_base_c`, `20261203_base_d` (trung bình theo seed).
  - `compare_evals.py` nhận danh sách file phân cách bằng dấu phẩy cho mỗi bên: `compare_evals.py b1.json,b2.json,b3.json,b4.json n1.json[,n2.json]`.
  - Ứng viên chạy 1 lần 60 seed để lọc. Nếu gần ngưỡng giữ hoặc compare báo KEEP → chạy lần 2 và quyết định trên **2 lần ứng viên vs mốc gộp**.
  - Code đổi hành vi mặc định (gene giữ, enemy change) → dựng lại mốc gộp (≥ 2 lần chạy).

## P9.3 Bước A — Hạ tầng đo (không đổi hành vi)
1. `tools/analysis/compare_evals.py`
   - CLI: `python tools/analysis/compare_evals.py <base.json> <new.json> [--metrics fitness,swat_kia,win,rooms_cleared] [--boot 10000] [--json out.json]`
   - Hàm thuần: `paired(base, new)`, `bootstrap_ci(diffs, n, rng) -> (mean, lo, hi)`, `ctx_delta(base, new) -> dict`. Luôn exit 0.
2. `tools/analysis/summarize_eval.py <eval.json>`: in bảng như P9.0.
3. Metrics mới trong `RaidCommander.metrics` (mỗi trận):
   - `approach_dist_sum`, `approach_count` → khoảng cách TB từ tâm đội tới cửa lúc bắt đầu drill.
   - `approach_time_sum` → thời gian TB trong APPROACH.
   - `exposed_time` → tổng giây-người SWAT sống, ở trong trại, không có cover trong 2 m.
   - `elev_kills` → địch trên tháp/mái bị SWAT hạ.
   - `room_fail` → room drill kết thúc mà phòng chưa clear.
4. `eval_doctrine.gd`: thêm `--set=name:value,...` để ghi đè gene khi eval (cho sweep), không cần tạo file `.tres`.
5. File eval mới lưu ở `training/evals/<yyyymmdd>_<tag>.json`; file cũ trong `training/` giữ nguyên.

## P9.4 Bước B — Sửa chiến thuật theo thứ tự tác động (giả thuyết, cần đo)
Mỗi mục là 1 thay đổi riêng, eval riêng theo P9.2.

**B1. Rút ngắn quãng APPROACH qua sân (47% KIA).** — spec chi tiết (2026-12-02)

*Hiện trạng code:* `_tick_clear()` route đội tới **cửa phòng** (`_room_entry`), và bắt đầu `StackBreachDrill` ngay khi tâm đội cách cửa ≤ `ROOM_START_DIST` (45 m) và có người trong trại. Drill APPROACH cho cả đội chạy hàng dọc (`APPROACH_SPEED 1.2`, không cover) tới cửa. Đo ở dev baseline: approach TB 27 m / 12.7 s.

*Thay đổi:* đội đi tới **điểm tập kết (staging)** gần cửa bằng chế độ di chuyển của fireteam (TRAVEL/BOUNDING có overwatch, ARRIVED tự chiếm cover trong 10 m quanh đích), **sau đó** mới bắt đầu drill → APPROACH chỉ còn ≤ ~12 m.

1. `drills.gd` — tách phần tính `_entry_outside` / `_entry_normal` trong `StackBreachDrill.setup()` thành
   `static func door_outside(door: Door, room: RoomVolume, team_pos: Vector3) -> Dictionary  # {"pos": Vector3, "normal": Vector3}`
   (giữ nguyên thuật toán, kể cả các nhánh không có cửa), `setup()` gọi lại hàm này → hành vi drill không đổi.
2. `drills.gd` — hàm thuần mới trong `StackBreachDrill`:
   `static func pick_staging(entry_out: Vector3, normal_out: Vector3, cands: Array, n_threats: int, min_d: float, max_d: float) -> Dictionary`
   - `cands`: mảng `{"pos": Vector3, "protects": int}` (số mối đe dọa đã biết mà cover đó che được).
   - Loại ứng viên: khoảng cách 2D tới `entry_out` ngoài `[min_d, max_d]`; nằm phía sau cửa: `(pos − entry_out)·normal_out < −1.0` (2D).
   - Điểm: `score = d + STAGING_THREAT_PENALTY · (n_threats − protects)` với `STAGING_THREAT_PENALTY := 6.0`; chọn score nhỏ nhất, hòa thì gần cửa hơn.
   - Trả `{"pos": pos, "has_cover": true}`; không có ứng viên → `{"pos": entry_out + normal_out · clampf(6.0, min_d, max_d), "has_cover": false}`.
3. `raid_commander.gd` — hằng số mới: `STAGING_MIN_DIST := 4.0`, `STAGING_MAX_DIST := 12.0`, `STAGING_SETTLE := 1.5`, `STAGING_ROUTE_TIMEOUT := 40.0`. `ROOM_START_DIST` (45) **không dùng nữa** để bắt đầu drill (xóa hằng số nếu không còn chỗ dùng).
4. `raid_commander.gd` — `_staging_for(ft, room) -> Vector3`: tính 1 lần khi đội được gán phòng (lưu `_team_staging[ft] = {"room_id", "pos", "routed_t", "arrived_t"}`), xóa khi đội bắt đầu drill / đổi phòng / `_release_team_rooms`.
   - Ứng viên = `_camp.get_cover_points()` còn `is_instance_valid`, `is_available(null)`, **không** nằm trong bất kỳ `RoomVolume` nào của trại.
   - `protects` = số điểm trong `Drills.StackBreachDrill.known_threats(alive)` mà `cp.protects_from(t)` đúng; `n_threats` = số điểm đó.
   - `pos` trả về được snap lên navmesh (`NavigationServer3D.map_get_closest_point`).
5. `raid_commander.gd` — `_tick_clear()`:
   - Route đội tới **staging** thay vì `entry` (`_route_team_to(ft, alive, staging)`), cùng cơ chế "chỉ route lại khi đổi phòng" như hiện tại.
   - Bắt đầu drill khi **một trong**: (a) `d_entry <= 6.0` (giữ nguyên); (b) `ft.mode == ARRIVED` và đã ở ARRIVED ≥ `STAGING_SETTLE` s; (c) đã route tới staging quá `STAGING_ROUTE_TIMEOUT` s **và** có người trong trại (chống kẹt).
   - Phần khởi tạo drill sau khi bắt đầu giữ nguyên (combat, intel, metrics, log_cb, `room_starts`).
6. Metrics (chẩn đoán, khởi tạo = 0): `staging_count` (số lần dùng staging), `staging_no_cover` (lần fallback không có cover), `staging_wait_sum` (giây từ lúc route tới staging đến lúc bắt đầu drill), `staging_timeout` (lần bắt đầu theo điều kiện c). Cộng vào `eval_doctrine.gd` như các metric khác (`avg_*`).
7. Log: `Commander: <ft> staging for <room> at (x, z) d=<m> cover=<bool>`.
8. Test (thêm vào `tools/test_room_entry.gd`, hàm thuần):
   - chọn ứng viên hợp lệ gần nhất khi `n_threats = 0`;
   - loại ứng viên ngoài `[min_d, max_d]` và ứng viên phía sau cửa;
   - với `n_threats = 2`: ứng viên xa hơn nhưng `protects = 2` thắng ứng viên gần hơn `protects = 0` khi chênh khoảng cách < 12 m;
   - không có ứng viên → fallback đúng công thức, `has_cover = false`.
9. Kiểm chứng (Opus): eval 60 seed dev (2000–2059) so với `training/evals/<date>_dev60_baseline.json` bằng `compare_evals.py`.
   Kỳ vọng chẩn đoán: `approach_dist_avg` ≤ 12 m (nếu không → lỗi cài đặt, không phải kết quả). Quyết định theo P9.2.

*Kết quả (2026-12-02): **BỎ**.* Đội gặp địch trên đường tới staging → BOUNDING chậm (0.5–1 m/s) → phần lớn drill vẫn bắt đầu do timeout ở 16–42 m.
KIA APPROACH −2.43/trận nhưng KIA `CLEAR/BOUNDING_in` +2.15; rooms_cleared −0.55 (CI [−0.92, −0.20]). Biến thể hybrid 20 m: không kết luận, cùng hiện tượng.
Code lưu ở branch `experiment/b1-staging` (commit `3fb0203`), main giữ code trước B1. Chi tiết: `docs/tuning-log.md`.
→ Nguyên nhân gốc không phải đường đi mà là **địch trong sân bắn tự do**. Thứ tự Bước B cần xét lại (xem B1v2 đề xuất, chờ duyệt).

**B2. Chọn phòng theo mức phơi lộ thay vì gần nhất.**
- `_pick_room_for()`: `score = d_entry + w_exposure · exposure(room)`; `exposure` = số mối đe dọa đã biết (intel, không dùng vị trí thật) có LOS tới đường đội → staging, +1 cho mỗi vị trí trên cao còn địch (theo intel) trong 40 m.
- Hàm thuần `static func room_score(d_entry: float, exposure: float, w: float) -> float`.

**B3. Hạ địch trên cao (tháp canh) — spec chi tiết (2026-12-02).**

*Hiện trạng (mốc `20261202_dev60_s1_skill.json`):* `killer_camp_elev_ge30` ≈ 1.2 KIA/trận; `elev_kills` ≈ 3.2/trận. Địch trên cao = bot ở tháp canh (`EnemyCamp.get_tower_tops()`, nhóm garrison `"tower"`, y sàn = `tower_height`). Target profile `overwatch` (DMR) và `suppressor` (SUPPORT) đã cộng +10 / +12 cho nhóm `tower`; các lớp khác không ưu tiên. GateAssaultDrill: `SET_SUPPORT → SMOKE → RUSH → FOOTHOLD`, không chờ hạ tháp.

Hai thay đổi, **mỗi cái điều khiển bằng 1 gene, mặc định 0 = hành vi cũ**, eval riêng bằng `--set=`:

1. **Gene mới** (`swat_doctrine.gd`, thêm `@export_range` + **nối vào cuối** `GENES` để vector cũ vẫn đọc được):
   - `elev_priority` khoảng 0–30, mặc định 0.
   - `elev_suppress_time` khoảng 0–20 (giây), mặc định 0.
   - `training/baseline_doctrine.tres` không cần sửa (thiếu key → mặc định 0).
2. **B3a — ưu tiên mục tiêu trên cao (mọi phase).**
   - `squad_bot.gd`: `const ELEV_Y := 2.5` (cùng ngưỡng với `killer_*_elev_*`), `var elev_priority := 0.0`.
   - Trong `_score_visible_enemy()`, cuối hàm (sau `_fireteam_focus_bonus`): `if fireteam != null and elev_priority > 0.0 and bot.global_position.y > ELEV_Y: score += elev_priority`.
     Hàm chỉ chấm địch **đang thấy**, nên không dùng thông tin ẩn.
   - `raid_commander.gd` `setup()`: gán `b.elev_priority = doctrine.elev_priority` cho mọi SWAT bot (doctrine null → 0).
3. **B3b — chờ hạ tháp trước khi rush qua cổng.**
   - `drills.gd` `GateAssaultDrill`: thêm phase `ELEV_SUPPRESS` vào enum **giữa `SET_SUPPORT` và `SMOKE`** (`enum Phase { SET_SUPPORT, ELEV_SUPPRESS, SMOKE, RUSH, FOOTHOLD, DONE, FAILED }`).
   - `var elev_hold_max := 0.0` (commander gán = `doctrine.elev_suppress_time` sau `setup()`); `const ELEV_QUIET := 3.0`, `const ELEV_SEEN_WINDOW := 6.0`, `const ELEV_MAX_RANGE := 70.0`.
   - `var _elev_seen := {}` (enemy bot → `total_time` lần cuối có thành viên drill **đang thấy** nó: `m._target_enemy == e and m._has_visual_los`, e còn sống, `e.global_position.y > SquadBot.ELEV_Y`, khoảng cách 2D tới `gate_pos` ≤ `ELEV_MAX_RANGE`). Cập nhật mỗi tick ở mọi phase.
   - Hàm thuần `static func elev_threats(seen: Dictionary, now: float, window: float) -> Array`: trả các key có `now − seen[k] ≤ window` và `is_instance_valid(k)` và còn sống (`k.is_alive()` nếu có method). Test dùng Object giả → cho phép key không phải SquadBot: nếu không có method `is_alive` thì coi là sống.
   - `SET_SUPPORT`: khi `ready or phase_time >= SET_TIMEOUT`: nếu `elev_hold_max > 0` và `elev_threats(...)` không rỗng → `_set_phase(ELEV_SUPPRESS)`, ngược lại → `SMOKE` như cũ.
   - `ELEV_SUPPRESS` mỗi tick:
     - support: `_task_support(s_alive, face)` với `face` = hướng tới mối đe dọa gần nhất (thay `face_in`).
     - assault: giữ task như `SET_SUPPORT` (BOUND/cover quanh staging) nhưng `face` = mối đe dọa gần nhất.
     - Hàm `_task_support` hiện tự tính `face` về `gate_pos + inward*6`; thêm tham số tùy chọn `face_override := Vector3.ZERO` (≠ 0 → dùng hướng tới điểm đó).
     - Thoát sang `SMOKE` khi `elev_threats(...)` rỗng liên tục `ELEV_QUIET` giây (biến `_elev_quiet_t`), hoặc `phase_time >= elev_hold_max`. Ghi `elev_hold_exit := "quiet" | "timeout"`.
   - Đếm: `var elev_hold_time := 0.0` (tổng giây ở ELEV_SUPPRESS), `var elev_holds := 0`.
4. **Metrics** (`raid_commander.gd`, khởi tạo 0 trong `metrics`, cộng vào `count_sum` của `eval_doctrine.gd`): `elev_hold_count`, `elev_hold_time_sum`, `elev_hold_quiet_exit`, `elev_hold_timeout`. Cộng khi gate drill kết thúc (DONE hoặc FAILED) từ các biến của drill.
5. **Log**: `Commander: gate ELEV_SUPPRESS start (<n> elevated threats)` và `... end <quiet|timeout> after <s>s` (qua log của commander; drill có thể trả chuỗi để commander log, hoặc commander phát hiện đổi phase).
6. **Test** (`tools/test_tuning.gd`):
   - `elev_threats`: lọc theo cửa sổ thời gian; bỏ key đã free; rỗng → rỗng.
   - Gene mới: `apply_overrides({"elev_priority": 50})` clamp về 30; `dim()` = 19; round-trip vẫn < 1e-5; `from_vector` với vector 17 phần tử cũ → 2 gene mới = 0.
   - `GateAssaultDrill.Phase` có `ELEV_SUPPRESS` nằm giữa `SET_SUPPORT` và `SMOKE`.
7. **Kiểm chứng (Opus)**: eval 60 seed so với `20261202_dev60_s1_skill.json`:
   - B3a: `--set=elev_priority:15`.
   - B3b: `--set=elev_suppress_time:12` (B3a tắt).
   - Chẩn đoán kỳ vọng: `elev_kills` tăng, `killer_camp_elev_*` giảm; B3b: `elev_hold_count` > 0. Quyết định theo P9.2; gene được giữ thì cập nhật `baseline_doctrine.tres`.

*Kết quả (2026-12-02): **BỎ cả B3a và B3b** (gene giữ mặc định 0).* Mục tiêu phụ đạt (KIA do tháp −0.4, gate_success 0.63 → 0.78/0.83, vào CLEAR 88% → 97–98%), nhưng KIA tổng +0.6–0.7 vì đội vào sân nhiều hơn rồi chết ở `CLEAR/CLEARING:APPROACH_in` (+0.5). B3a fitness −16.6 [−32.9, −2.0]. Chi tiết: `docs/tuning-log.md`.
→ Nút thắt kế tiếp: quãng **sân → cửa phòng** trong CLEAR.

**B4. BREACH lâu (110 s) và `BREACH/BOUNDING_out` (15% KIA).**
- `t_gate` TB 97 s → phần lớn BREACH là di chuyển tới cổng. Sweep `bound_length`, `aggression`, `bound_timeout` ở Bước C trước; chỉ sửa code nếu sweep không cải thiện.

**B5. peel_back / regroup không bao giờ kích hoạt.**
- Kiểm tra `_should_peel()` và `REGROUP_MIN_ALIVE` trên log 5 trận. Sửa để kích hoạt đúng, hoặc **xóa** (kèm gene `peel_threshold`) nếu sửa không cải thiện theo P9.2.

**B6. ABORT (57 s TB, 8% KIA).**
- Đánh giá `abort_casualty_ratio` qua sweep (Bước C). Không sửa code trừ khi sweep cho thấy abort gây hại rõ.

**B7. Dọn sân (SECURE) trước khi đi clear phòng** — spec (2026-12-02), thay hướng B1 đã bỏ.

*Giả thuyết:* đội chết trong sân vì địch dưới đất < 30 m được bắn tự do trong lúc đội đang di chuyển (B1 cho thấy đổi cách di chuyển chỉ chuyển chỗ chết). Nếu đội **dừng lại trong cover và đấu súng tới khi sân yên** rồi mới di chuyển, số địch bắn vào đội lúc di chuyển giảm.

1. Cơ chế dùng sẵn: `FireteamLeader.begin_external(reason)` → `Mode.DRILL` (commander tự giao task, `_tick_clear` đã bỏ qua đội ở DRILL); `end_external(reason)` → TRAVEL. `FireteamLeader._is_quiet(alive)` / `_in_contact(alive)` đã có.
2. `raid_commander.gd` — hằng số: `SECURE_QUIET := 4.0` (giây yên liên tục để kết thúc), `SECURE_MAX := 25.0` (giới hạn mỗi lần), `SECURE_COVER_R := 10.0`, `SECURE_THREAT_PENALTY := 6.0`.
   State: `_team_secure := {}` (FireteamLeader → `{"t0": float, "quiet": float}`).
3. **Khi nào vào SECURE** (mỗi đội, chỉ trong phase CLEAR, chỉ khi đội không ở CLEARING và không ở DRILL khác):
   (a) lần đầu đội được xử lý trong CLEAR; (b) ngay sau khi đội clear xong 1 phòng (`consume_finished_room()` trả về phòng);
   và **chỉ khi** `ft._in_contact(alive)` đúng tại thời điểm đó. Không contact → đi phòng như hiện tại.
4. **Trong SECURE** (xử lý ở đầu vòng lặp đội trong `_tick_clear`, trước `_pick_room_for`):
   - Lúc vào: `ft.begin_external("secure courtyard")`; mỗi member nhận `set_task(HOLD, pos, cover, face, 1.0)`:
     cover = CoverPoint gần member nhất trong `SECURE_COVER_R`, `is_available(member)`, không nằm trong RoomVolume nào; chấm điểm `d + SECURE_THREAT_PENALTY · (0 nếu protects_from(threat) else 1)` với `threat = member.get_threat_pos()` nếu `member.has_intel()`, ngược lại threat của đội (`Drills.StackBreachDrill.known_threats(alive)` điểm gần nhất), không có threat → chỉ xét khoảng cách. Không có cover → HOLD tại chỗ. `face` = threat (hoặc hướng ra sân nếu không có).
   - Hàm thuần mới trong `drills.gd`: `static func pick_hold_cover(from: Vector3, cands: Array, max_d: float, penalty: float) -> int` với `cands = [{"pos": Vector3, "protects": bool}]`, trả index tốt nhất hoặc −1.
   - Giao lại task khi số member sống thay đổi (giống `_tick_hold`).
   - Mỗi tick: `quiet += dt` nếu `ft._is_quiet(alive)` else `quiet = 0`.
   - **Thoát** khi `quiet >= SECURE_QUIET` (lý do "quiet") hoặc `_time − t0 >= SECURE_MAX` ("timeout") hoặc đội còn ≤ 1 người ("lone"): `ft.end_external("secure: <lý do>")`, xóa state, rồi xử lý đội như bình thường trong cùng tick.
   - Đội đang SECURE không được `_merge_lone_survivors` gộp **vào** (main) — chọn main khác hoặc bỏ qua tick đó; đội SECURE còn 1 người thoát theo "lone" rồi được gộp như cũ.
   - `_begin_abort` xóa toàn bộ `_team_secure` (gọi `end_external` cho đội đang SECURE trước khi xử lý abort).
5. Metrics (khởi tạo 0, cộng vào `eval_doctrine.gd`): `secure_count`, `secure_time_sum`, `secure_quiet_exit`, `secure_timeout`.
   KIA trong SECURE có ngữ cảnh `CLEAR/DRILL_in|out` (từ `_bot_ctx`, không đổi code đó).
6. Log: `Commander: <ft> SECURE start (contact, n=<alive>)` và `Commander: <ft> SECURE end <lý do> after <s>s`.
7. Test (`tools/test_room_entry.gd`): `pick_hold_cover` — chọn gần nhất khi không ứng viên nào protects; ứng viên protects xa hơn thắng khi chênh < penalty; loại ứng viên ngoài `max_d`; rỗng → −1.
8. Kiểm chứng (Opus): 60 seed dev so với `20261202_dev60_baseline.json`. Chẩn đoán kỳ vọng: `secure_count` ≥ 1/trận; `enemy_killed` tăng; KIA `CLEAR/CLEARING:APPROACH_in` + `CLEAR/BOUNDING_in` giảm. Quyết định theo P9.2.

*Kết quả (2026-12-02): **GIỮ bản B7b**.*
- B7 (đúng spec trên): KIA −0.50 [−0.92, −0.07] nhưng win −1 trận, thời gian +24 s; 128/133 SECURE kết thúc do timeout 25 s vì `_is_quiet` đòi không còn intel (intel nhớ tới ~10 s) → chưa đạt.
- **B7b** (đang dùng): `SECURE_MAX` 25 → **12 s**; "yên" = `_secure_quiet()`: không ai **đang thấy** địch (`has_visual_contact`) và không ai bị bắn trong 1 s.
  Kết quả: fitness **+24.6 [+5.8, +44.6]**, KIA **−0.83 [−1.43, −0.23]**, win 3.3% → 11.7% (CI [−1.7, +18.3]), rooms ≈ 0, thời gian +15 s. `DECISION: KEEP`.
- Lưu ý: B7b được chọn sau khi đã xem kết quả B7 trên cùng dev set → kiểm chứng lại ở held-out (M3). `SECURE_MAX`, `SECURE_QUIET` là ứng viên gene cho Bước C.

## P9.5 Bước C — Doctrine v2 và phân tích độ nhạy
1. **Doctrine v2** (`swat_doctrine.gd`):
   - Xóa 5 gene chết (P9.0 mục 2).
   - Thêm gene (mặc định = giá trị hardcode hiện tại, trừ khi B1–B3 nói khác):

     | Gene | Khoảng | Nguồn |
     |---|---|---|
     | `room_start_dist` | 8–45 | B1 (`ROOM_START_DIST`) |
     | `staging_max_dist` | 6–20 | B1 |
     | `w_exposure` | 0–30 | B2 |
     | `elev_suppress_time` | 0–20 | B3 |
     | `drill_trigger_dist` | 8–30 | `DRILL_TRIGGER_DIST` |
     | `screen_min_dist` | 4–16 | `StackBreachDrill.SCREEN_MIN_DIST` |
     | `resmoke_cd` | 1.5–8 | `StackBreachDrill.RESMOKE_CD` |
     | `bound_timeout` | 3–12 | `FireteamLeader.BOUND_TIMEOUT` |
     | `cohesion_factor` | 1.5–4 | `FireteamLeader.COHESION_FACTOR` |

   - Tổng ≈ 21 gene. Code đọc từ doctrine khi có, fallback về hằng số cũ khi `doctrine == null`.
   - `baseline_doctrine.tres` cập nhật để tái hiện **đúng** hành vi trước khi đổi cấu trúc (eval trước/sau không khác biệt có ý nghĩa theo P9.2).
2. **Sweep độ nhạy (one-at-a-time)**: `tools/sweep_doctrine.gd -- --gene=<name> --values=5 --seeds=30 --start_seed=2000 --jobs=6`
   - Mỗi gene: 5 giá trị đều trên khoảng, 30 seed dev → `training/evals/sweep_<gene>.json`.
   - [Inference] Ước tính theo tốc độ đo ở P9.0: 1 gene = 150 trận ≈ 23 phút; 21 gene ≈ 8 giờ. Ưu tiên ~10 gene trước.
   - Gene có chênh lệch fitness (tốt nhất − tệ nhất) nhỏ hơn độ rộng CI → **đóng băng** ở mặc định, không đưa vào ES.

## P9.6 Bước D — ES v2 (`tools/train_swat.gd`, `scripts/ai/swat/es_optimizer.gd`)
1. **Khớp điều kiện train và eval**: mặc định `--preset=2 --cap=240`; không dùng curriculum auto ở Phase 9 (giữ code).
2. **Common random numbers**: mỗi thế hệ cùng k = 8 seed cho mọi ứng viên; seed từ dải train 5000–5999, đổi theo thế hệ.
3. **Chống winner's curse**: cuối mỗi thế hệ eval lại **top-3** trên 16 seed train mới; chỉ cập nhật `best_doctrine.tres` khi điểm eval lại tốt hơn best hiện tại.
4. **Hall of fame**: top-5 qua mọi thế hệ trong `training/runs/<run>/hof/`; cuối run eval cả 5 trên dev set, chọn theo P9.2.
5. Chỉ tối ưu gene không bị đóng băng (ước tính 8–12 chiều). λ = 12, μ = 4, σ₀ = 0.12.
6. **Fitness v2** (trọng số khởi đầu, chỉnh sau M1):
   ```
   fitness = 100·win − 20·swat_kia − 6·swat_wia
           + 6·rooms_cleared + 10·gate_success
           + 0.5·(enemy_killed + 1.5·enemy_surrendered)
           − 0.05·duration + 10·(detected_at / time_limit)
   ```
   Thêm `"fitness_version": 2` vào JSON output để không so lẫn với file cũ.
7. [Inference] Ngân sách: 96 trận/thế hệ + 48 trận eval lại ≈ 144 trận ≈ 22 phút ở 6 job; 20 thế hệ ≈ 7–8 giờ. Đo lại sau thế hệ 1, ghi vào tuning log.

## P9.7 Bước E — Kiểm chứng
1. Eval `baseline_doctrine.tres` và `best_doctrine.tres` trên held-out 3000–3099, preset 2, cap 240.
2. `compare_evals.py` → `docs/tuning-log.md` và mục kết quả trong `README.md`.
3. Xem 3 trận có cửa sổ (seed thắng, seed thua nặng nhất, seed trung vị) bằng `run_campaign.bat`; ghi nhận xét hành vi vào log.

## P9.8 Track độ khó (người dùng quyết định, không tự làm)
Nếu sau M2 win dev set vẫn < 10%: báo cáo số liệu và đề xuất phương án cân bằng địch (độ chính xác, phản xạ, số lính trên tháp ở preset 2). Không đổi `enemy_profiles` hay `CampConfig` khi chưa được duyệt.

## P9.9 File
| File | Thay đổi |
|---|---|
| `tools/analysis/compare_evals.py`, `tools/analysis/summarize_eval.py` | mới |
| `tools/analysis/test_compare_evals.py` | mới (unittest) |
| `tools/sweep_doctrine.gd` | mới |
| `tools/eval_doctrine.gd` | `--set=`, ghi `training/evals/`, `fitness_version` |
| `tools/train_swat.gd`, `scripts/ai/swat/es_optimizer.gd` | ES v2 |
| `scripts/ai/swat/swat_doctrine.gd` | doctrine v2, fitness v2 |
| `scripts/ai/swat/raid_commander.gd` | metrics mới, staging, room score, elev suppress, B5 |
| `scripts/ai/swat/drills.gd` | `pick_staging()`, đọc gene từ doctrine |
| `scripts/ai/swat/fireteam_leader.gd` | đọc `bound_timeout`, `cohesion_factor` từ doctrine |
| `training/baseline_doctrine.tres` | cấu trúc v2 |
| `docs/tuning-log.md` | mới |
| `tools/test_tuning.gd` | mới |
| `run_tests.bat`, `.github/workflows/tests.yml` | thêm `test_tuning` (và chạy unittest Python trên CI) |

## P9.10 Tests
`tools/test_tuning.gd` (`extends SceneTree`, headless, in `RESULT: N checks, M failed` và `TEST_TUNING: PASS/FAIL`, `quit(0/1)`):
1. Doctrine v2: round-trip `to_vector`/`from_vector` < 1e-5; khoảng hợp lệ; `dim()` = số gene.
2. Không có gene chết: bảng `CONSUMERS` (gene → file) khai báo trong test; kiểm tra file chứa `doctrine.<gene>` bằng `FileAccess`.
3. `pick_staging()`: chọn cover gần cửa có che theo hướng mối đe dọa; trả `entry` khi không có cover phù hợp.
4. `room_score()`: cùng khoảng cách → phòng phơi lộ hơn điểm cao hơn; `w = 0` → chỉ còn khoảng cách.
5. `compute_fitness` v2: thắng 0 KIA, thua 8 KIA, thiếu key → mặc định 0.
6. ES v2: eval lại top-3 không thay best khi điểm eval lại kém hơn (fitness giả, không chạy trận).

`tools/analysis/test_compare_evals.py` (unittest, stdlib): `paired`, `bootstrap_ci` (CI chứa giá trị thật trên dữ liệu giả lập, seed cố định), `ctx_delta`.
Toàn bộ `run_tests.bat` phải PASS.

## P9.11 Lệnh
```powershell
& $env:GODOT --headless --path . --script res://tools/eval_doctrine.gd -- --doctrine=res://training/baseline_doctrine.tres --seeds=30 --start_seed=2000 --preset=2 --jobs=6 --out=res://training/evals/20261202_dev_baseline.json
python tools/analysis/compare_evals.py training/evals/20261202_dev_baseline.json training/evals/<new>.json
& $env:GODOT --headless --path . --script res://tools/sweep_doctrine.gd -- --gene=room_start_dist --values=5 --seeds=30 --start_seed=2000 --jobs=6
& $env:GODOT --headless --path . --script res://tools/train_swat.gd -- --generations=20 --jobs=6 --k=8 --preset=2 --cap=240
```

## P9.12 Thứ tự triển khai & phân công
1. Bước A (Sonnet) → Opus review → eval dev baseline 30 seed (mốc so sánh chính thức).
2. B1 → eval → giữ/bỏ; rồi B2, B3, B5 (Sonnet làm từng mục; Opus eval và quyết định).
3. Doctrine v2 + sweep (chạy qua đêm).
4. ES v2 + train (chạy qua đêm).
5. Bước E, cập nhật README.

## P9.13 Rủi ro
| Rủi ro | Giảm thiểu |
|---|---|
| Nhiễu lớn (win 0/1, KIA lệch) dẫn tới quyết định sai | Paired seed + bootstrap CI; chạy lại 60 seed khi không kết luận |
| Staging (B1) làm đội đứng lâu, bị bao vây | `STAGING_MAX_WAIT`; đo `exposed_time` và thời gian CLEAR |
| Overfit dev set do eval nhiều lần | Held-out chỉ dùng ở M3; ghi số lần dùng dev set trong tuning log |
| Đổi cấu trúc doctrine làm đổi hành vi baseline | Eval baseline trước/sau, yêu cầu không khác biệt có ý nghĩa |
| Training chiếm máy nhiều giờ | Chạy qua đêm; `--jobs` chừa lại ít nhất 4 luồng |

## P9.14 Track đạn — A0 đo, A1 chia đạn, A2 lấy đạn đồng đội đã chết (spec 2026-12-02)

*Hiện trạng (thăm dò 18 trận dev, preset 2):* SWAT còn sống cuối trận: 3/23 đang dùng súng ngắn, 2/23 hết sạch đạn, súng chính còn ≈ 1/3 cơ số; địch còn 83%.
Code: hết băng dự phòng → `_switch_to_sidearm()` (súng ngắn, cơ số mới mỗi lần gọi) → hết nốt → `out_of_ammo = true`, ngừng bắn. Không có chia đạn, nhặt đạn hay tiếp tế. Xác bot **không** bị free (vẫn trong group `"squad_bots"`, `is_alive() == false`, giữ nguyên `spare_mags`).

Mỗi cơ chế có 1 gene, **mặc định 0 = tắt** (hành vi cũ), eval riêng bằng `--set=`.

### A0 — Đo (không đổi hành vi)
1. `tools/run_scenario.gd` đã có `result["ammo"] = {"swat": {...}, "enemy": {...}}` (`alive`, `sidearm`, `out`, `primary_left`) — giữ nguyên.
2. `tools/eval_doctrine.gd`: tổng hợp `mt["avg_swat_sidearm_end"]`, `mt["avg_swat_out_end"]` (TB trên mọi trận), `mt["avg_swat_primary_left"]` (TB trên các trận có `alive − sidearm − out > 0`), tương tự cho `enemy`. Trận thiếu key `ammo` → bỏ qua.
3. Metrics commander (khởi tạo 0, cộng vào `count_sum` của eval): `ammo_shared`, `ammo_scavenged`, `ammo_scav_aborted`, `primary_restored`.
   Cộng trong `RaidManager.record_event(bot, type, data)`: nếu `commander != null`, `bot is SquadBot`, `bot.team == 0` và `type` thuộc 4 tên trên → `commander.metrics[type] += 1`.

### Module thuần mới: `scripts/ai/swat/ammo_logistics.gd`
`class_name AmmoLogistics extends RefCounted`, chỉ hàm static, không truy cập scene:
- Hằng số: `SHARE_TIME := 2.0`, `SHARE_COOLDOWN := 8.0`, `SCAV_LOOT_TIME := 2.5`, `SCAV_TIMEOUT := 15.0`, `SCAV_ABORT_COOLDOWN := 6.0`, `CHECK_INTERVAL := 1.0`, `SAFE_SUPPRESSION := 0.4`, `SAFE_FIRE_WINDOW := 2.0`, `ARRIVE_DIST := 1.2`.
- `static func is_low(primary_rounds: int, mag_size: int) -> bool` → `primary_rounds < mag_size` (ít hơn 1 băng đầy, kể cả băng trong súng).
- `static func split_rounds(rounds: int, mag_size: int) -> Array[int]` → chia thành các băng ≤ `mag_size` (60, 30 → [30, 30]; 45, 30 → [30, 15]; 7, 30 → [7]; ≤ 0 → []).
- `static func pick_donor(cands: Array, max_d: float) -> int`: `cands = [{"dist": float, "spares": int, "rounds": int, "caliber_ok": bool, "safe": bool}]`; hợp lệ khi `dist <= max_d`, `spares >= 2`, `caliber_ok`, `safe`; chọn `rounds` lớn nhất (hòa → gần hơn); không có → −1.
- `static func pick_corpse(cands: Array, max_d: float) -> int`: `cands = [{"dist": float, "rounds": int, "caliber_ok": bool, "claimed": bool}]`; hợp lệ khi `dist <= max_d`, `rounds > 0`, `caliber_ok`, không `claimed`; chọn gần nhất; không có → −1.

### Gene (`swat_doctrine.gd`, nối cuối `GENES`, mặc định 0)
`ammo_share_range` 0–8 (m), `ammo_scav_range` 0–20 (m). `RaidCommander.setup()` gán cho mọi SWAT bot (giống `elev_priority`).

### Phía bot (`squad_bot.gd`)
1. State mới: `var ammo_share_range := 0.0`, `var ammo_scav_range := 0.0`, `var _primary_model := ""`, `var _sidearm_store: Array = []` (`[ammo, spare_mags.duplicate()]` của súng ngắn khi cất đi), `_ammo_check_t`, `_ammo_busy_t`, `_ammo_cd`, `var _scav_target: SquadBot = null`, `_scav_t`, `_scav_loot_t`, `var scav_claimed_by: SquadBot = null` (trên xác).
2. `_primary_model`: gán = `weapon_model` ở nơi vũ khí chính được chọn/thiết lập lần đầu (trước khi có thể rút súng ngắn); không đổi khi rút súng ngắn.
3. `func primary_rounds() -> int`: 0 nếu `using_sidearm` hoặc `out_of_ammo`, ngược lại `total_rounds()`. `func primary_caliber() -> String`: `WeaponSpecs.get_spec(_primary_model).get("caliber", "")`.
4. `func give_spare_mag() -> int`: lấy ra băng dự phòng **đầy nhất**, trả số viên (không có → 0).
5. `func receive_rounds(n: int) -> void`: n ≤ 0 → bỏ qua; nếu `using_sidearm` hoặc `out_of_ammo` → `_restore_primary()`; rồi `spare_mags.append_array(AmmoLogistics.split_rounds(n, mag_size))`, `out_of_ammo = false`. Súng rỗng tự nạp ở `_process_combat` (`ammo <= 0 → _start_reload`).
6. `func _restore_primary()`: lưu `_sidearm_store = [ammo, spare_mags.duplicate()]`; `weapon_model = _primary_model`; `using_sidearm = false`; `out_of_ammo = false`; `_apply_weapon_stats()`; `mag_size = WeaponSpecs.mag_capacity(_primary_model, role == Role.SUPPORT)`; `ammo = 0`; `spare_mags.clear()`; `_attach_weapon_model(_primary_model)`; `_burst_remaining = 0`; `_log_event("primary_restored", {})`; `_update_overhead_ui()`.
7. `_switch_to_sidearm()`: sau `_setup_ammunition()`, nếu `_sidearm_store` khác rỗng → khôi phục `ammo`, `spare_mags` từ đó (không cấp cơ số mới lần 2); nếu tổng = 0 → `out_of_ammo = true` và log `out_of_ammo`.
8. `func ammo_safe() -> bool`: `state != State.RELOADING and not _has_visual_los and suppression < SAFE_SUPPRESSION and not took_fire_recently(SAFE_FIRE_WINDOW)`.
9. Mỗi physics tick, chỉ khi `fireteam != null and team == 0 and is_alive() and not surrendered` và (`ammo_share_range > 0` hoặc `ammo_scav_range > 0`): giảm `_ammo_busy_t`, `_ammo_cd`; `_ammo_check_t -= delta`, ≤ 0 → đặt lại `CHECK_INTERVAL` và gọi `_ammo_logistics_check()`; nếu `_scav_target != null` → `_scav_tick(delta)` mỗi tick.
10. `_ammo_logistics_check()` — bỏ qua nếu `_scav_target != null`, `_ammo_cd > 0`, không `is_low(primary_rounds(), primary_mag)` (`primary_mag = WeaponSpecs.mag_capacity(_primary_model, role == Role.SUPPORT)`), hoặc không `ammo_safe()`:
    - **A1** (nếu `ammo_share_range > 0`): ứng viên = bot trong group `"squad_bots"` cùng `team`, sống, khác self, không `using_sidearm`/`out_of_ammo`; `dist` 2D; `spares = spare_mags.size()`; `rounds = primary_rounds()`; `caliber_ok = primary_caliber() == self.primary_caliber()`; `safe = ammo_safe()`. `pick_donor(..., ammo_share_range)` ≥ 0 → `receive_rounds(donor.give_spare_mag())`; `_ammo_busy_t = donor._ammo_busy_t = SHARE_TIME`; `_ammo_cd = SHARE_COOLDOWN`; `_log_event("ammo_shared", {"from": donor.bot_name})`; return.
    - **A2** (nếu `ammo_scav_range > 0`, `not _has_intel`, `fireteam.mode` ∈ {TRAVEL, ARRIVED, HOLD}): ứng viên = bot trong group cùng `team`, `not is_alive()`; `rounds` = tổng `spare_mags` nếu xác **không** `using_sidearm`, ngược lại 0; `caliber_ok` so `primary_caliber()`; `claimed = scav_claimed_by != null and is_instance_valid(scav_claimed_by) and scav_claimed_by.is_alive()`. `pick_corpse(..., ammo_scav_range)` ≥ 0 → `_scav_target = xác`, `xác.scav_claimed_by = self`, `_scav_t = 0`, `_scav_loot_t = 0`, `_release_cover_for_duty()` nếu có cover, `_task_nav_to(xác.global_position)`, `_log_event("scavenge_start", {})`.
11. `_scav_tick(delta)`: `_scav_t += delta`. **Hủy** (log `"ammo_scav_aborted"`, `_ammo_cd = SCAV_ABORT_COOLDOWN`) khi: xác không hợp lệ, `_has_visual_los`, `took_fire_recently(1.0)`, `suppression >= SAFE_SUPPRESSION`, `_scav_t > SCAV_TIMEOUT`, hoặc `fireteam.mode` ∈ {CLEARING, DRILL, BOUNDING}. Khi cách xác ≤ `ARRIVE_DIST` (2D): `_scav_loot_t += delta`; ≥ `SCAV_LOOT_TIME` → `n` = tổng `xác.spare_mags`; `xác.spare_mags.clear()`; `receive_rounds(n)`; `_log_event("ammo_scavenged", {"rounds": n})`; `_ammo_cd = SHARE_COOLDOWN`. Kết thúc hoặc hủy đều: `xác.scav_claimed_by = null` (nếu hợp lệ), `_scav_target = null`, rồi gọi lại `set_task(task_kind, task_pos, task_cover, task_face, task_speed_mult)` nếu `task_kind != NONE` để khôi phục đường đi.
12. Điều hướng khi đang scavenge (`_scav_target != null`):
    - `set_task()`: vẫn lưu các trường task nhưng **không** đổi nav/cover (return sau khi lưu).
    - `_evaluate_task()` và `_evaluate_task_combat()`: đầu hàm, nếu đang scavenge → `_task_nav_to(_scav_target.global_position)` và return.
    - `_process_movement()`: nếu đang scavenge và cách xác ≤ `ARRIVE_DIST` → `velocity = ZERO` (và `_nav_agent.set_velocity(ZERO)` nếu avoidance) rồi return (đặt sau khối dodge).
13. `_process_combat()`: sau khối `State.RELOADING`, nếu `_ammo_busy_t > 0` → return (đang trao/nhận băng thì không bắn).

### Test (`tools/test_tuning.gd`, phần "== ammo logistics")
`is_low`; `split_rounds` (60/30, 45/30, 7/30, 0); `pick_donor` (lọc dist, spares < 2, caliber, unsafe; chọn rounds lớn nhất; rỗng → −1); `pick_corpse` (lọc dist, rounds 0, claimed, caliber; chọn gần nhất); gene mới mặc định 0, `dim()` = 21, `from_vector` với vector 19 phần tử → 2 gene mới = 0.

### Kiểm chứng (Opus)
Mốc mới cùng code (gene = 0) để có số đo `ammo`. A1: `--set=ammo_share_range:5`. A2: `--set=ammo_scav_range:15`.
Chẩn đoán kỳ vọng: `ammo_shared` / `ammo_scavenged` > 0; `swat_sidearm_end` + `swat_out_end` giảm; `swat_primary_left` tăng. Quyết định theo P9.2; gene được giữ → `baseline_doctrine.tres`.

*Kết quả (2026-12-02): **BỎ / không kết luận cả A1 và A2** (gene giữ mặc định 0).* Mỗi cơ chế chỉ kích hoạt ≈ 2 lần / 60 trận vì SWAT thường chết trước khi cạn đạn; chênh lệch fitness/win nằm trong nhiễu. Chi tiết: `docs/tuning-log.md`.

## P9.15 D2' — Gác hậu khi tiếp cận cửa phòng (spec 2026-12-03)

*Bằng chứng (D0, `training/evals/20261203_d0_measure.json`):* `CLEAR/CLEARING:APPROACH_in` 2.08 KIA/trận; kẻ bắn 74% ở **sân**, 18% phòng khác, 2% phòng mục tiêu; 78% nạn nhân đang không ngắm kẻ bắn mình. `STACK_in` 0.67/trận, 50% từ phòng khác.
*Ý tưởng:* khi fireteam chạy tới cửa và xếp hàng (APPROACH, STACK, BREACH_FLASH), 1 thành viên tách ra, núp ở cover gần cửa (ngoài phòng) và chĩa súng ra sân / phòng bên cạnh. Những người còn lại làm drill như cũ. Gác hậu nhập lại đội khi drill vào pha ENTER.

### Gene (SwatDoctrine, thêm **cuối** mảng GENES, mặc định 0 = tắt)
- `rear_guard_r` ∈ [0, 15]: bán kính (m) tìm cover cho gác hậu quanh điểm cửa ngoài `_entry_outside`. **0 = tắt** (hành vi cũ y hệt). `dim()` → 22. Vector cũ 21 phần tử → gene mới = 0.
- `RaidCommander` truyền gene vào drill ngay sau `ft._active_drill.log_cb = _log` (raid_commander.gd ~dòng 662): `rear_guard_r`, `cover_points` (= `_camp.get_cover_points()`), `rooms` (= `_camp.get_rooms()`). Không có `_camp` → mảng rỗng.

### Drills.StackBreachDrill — thay đổi
Biến mới: `var rear_guard_r := 0.0`, `var cover_points: Array = []`, `var rooms: Array = []`, `var rear_guard: SquadBot = null`, `var _rg_picked := false`, `var _rg_cover: CoverPoint = null`, `var _rg_face_t := 0.0`, `var _rg_home := Vector3.ZERO` (tâm đội lúc bắt đầu drill = hướng sân phía sau).
Hằng số: `RG_MIN_TEAM := 3` (cần ≥ 3 người sống để tách gác hậu, giữ ≥ 2 người vào phòng), `RG_FACE_INTERVAL := 0.5`, `RG_BACK := 4.0`.

Trong `tick()`, ngay sau check DONE/empty và trước `match phase`:
1. **Chọn 1 lần** (`not _rg_picked`, phase == APPROACH): `_rg_picked = true`. Nếu `rear_guard_r > 0`, `combat == true`, `members.size() >= RG_MIN_TEAM` → `_rg_home` = tâm members; chọn `rear_guard` = member **xa `_entry_outside` nhất** (cuối hàng), nhưng không phải `_find_flasher(members)` nếu còn lựa chọn khác. Đặt `rear_guard.rear_guard_active = true` (biến mới SquadBot, mặc định false). `_count("rear_guard_count")`. Chọn cover (xem 3). Log `"%s REAR GUARD %s"`.
2. **Lọc members:** nếu `rear_guard` hợp lệ, còn sống, phase ∈ {APPROACH, STACK, BREACH_FLASH} → `team` = members trừ `rear_guard`; mọi logic cũ của các pha dùng `team` thay cho `members` (kể cả `dual`, smoke, `_measure_approach`). Nếu `team.size() < 2` → **thả** gác hậu (bước 4) và dùng members đầy đủ.
3. **Cover gác hậu:** ứng viên = `cover_points` hợp lệ, `cp.is_available(rear_guard)`, không nằm trong phòng nào của `rooms` (`r.contains_point(cp.global_position)`), khoảng cách phẳng tới `_entry_outside` ≤ `rear_guard_r`. Mối đe dọa = mối đe dọa gần nhất trong `known_threats(members)` mà **không** nằm trong `room` mục tiêu (`_in_room_2d`); không có → không có threat. Dùng `Drills.pick_hold_cover(_entry_outside, cands, rear_guard_r, 6.0 if has_threat else 0.0)` với `"protects": has_threat and cp.protects_from(threat)`. Không có cover → điểm `_snap(_entry_outside - _entry_normal * RG_BACK)` không cover. Chọn lại cover chỉ khi `_rg_cover` không còn available cho guard.
4. **Mỗi tick khi đang gác** (sau khi lọc, trước `match`): `_rg_face_t -= delta`; khi ≤ 0 (reset `RG_FACE_INTERVAL`) tính hướng nhìn: threat ngoài phòng mục tiêu gần guard nhất nếu có, nếu không → hướng từ `_entry_outside` về `_rg_home`. Gọi `rear_guard.set_task(SquadBot.TaskKind.HOLD, pos, _rg_cover, face_point, 1.0)` (cùng kiểu tham số như `_secure_assign` ở raid_commander: tham số face là vector hướng hay điểm — **làm theo đúng cách HOLD đang dùng trong `_secure_assign`**).
5. **Thả gác hậu** khi phase rời {APPROACH, STACK, BREACH_FLASH} (tức ENTER/CLEAR/DONE), khi guard chết, hoặc khi `team.size() < 2`: `rear_guard.rear_guard_active = false` (nếu còn hợp lệ), `rear_guard = null`. Không chọn lại lần 2 trong cùng drill. Sau khi thả, guard là member bình thường → các pha sau (ENTER/CLEAR) giao task cho nó như cũ.
6. Drill kết thúc bất thường (fireteam bỏ drill: `_active_drill = null` ở fireteam_leader.gd ~dòng 180 và ~276) → phải reset cờ: thêm hàm `release_rear_guard()` public trong drill và gọi ở cả 2 chỗ trước khi gán null.

### Đo (không đổi hành vi)
- Metric commander mới (khởi tạo 0 trong dict metrics, cộng vào `count_sum` của eval_doctrine): `rear_guard_count`, `rear_guard_kills`.
- `rear_guard_kills`: trong `RaidManager.record_kill(killer, victim)`: nếu `commander != null`, killer là SquadBot team 0 và `killer.rear_guard_active` → `commander.metrics["rear_guard_kills"] += 1`.
- `RaidCommander._bot_ctx(b)`: nếu `b.rear_guard_active` → nối `":RG"` sau tên pha drill (vd `CLEARING:APPROACH:RG_in`) để KIA của gác hậu tách riêng.

### Test (tools/test_tuning.gd, mục "== rear guard (P9.15)")
- Gene mặc định 0; `rear_guard_r` 99 clamp về 15; `dim() == 22` (sửa check cũ 21 → 22); vector 21 phần tử → `rear_guard_r == 0`.
- Nếu tách được thành hàm static thuần (vd `static func pick_rear_guard(dists: Array, flasher_idx: int) -> int` trả về index xa nhất, bỏ flasher khi còn lựa chọn khác; `-1` khi rỗng) thì test nó: xa nhất được chọn; flasher bị bỏ qua; chỉ có flasher → chọn flasher; rỗng → −1.

### Định nghĩa xong
- `run_tests.bat` ALL PASSED.
- Chạy 1 trận ép bật: `run_scenario.gd ... --set=rear_guard_r:10` (seed 2000–2002, preset 2) — log có `REAR GUARD`, metric `rear_guard_count > 0`, không lỗi script.
- Với gene = 0: không đổi hành vi (không tạo task mới, không đổi `members`).
- Eval (Opus làm): `--set=rear_guard_r:10` 60 seed dev so với `20261203_d0_measure.json` theo P9.2.

## P9.16 D4 — Dọn sân trước khi vào phòng (spec 2026-12-03)

*Bằng chứng:* D0/D2' (`training/evals/20261203_d0_measure.json`, `20261203_d2_rg*.json`): KIA pha `CLEARING:APPROACH` ≈ 2.1/trận, kẻ bắn ~74% ở **sân**. Drill phòng bắt đầu khi tâm đội cách cửa ≤ `ROOM_START_DIST` (45 m) rồi chạy nước rút ~26 m. SECURE hiện chỉ bật khi đội vào CLEAR lần đầu hoặc vừa xong phòng **và** đang giao tranh (`_in_contact`), và 1.8/3 lần kết thúc do hết giờ (`SECURE_MAX` 12 s).
*Ý tưởng:* ngay trước khi giao drill phòng mới, nếu đội **biết** có địch còn ở sân (ngoài mọi phòng) gần đó, đội vào một **yard SECURE** (núp, bắn trả cho tới khi sân hết mối đe dọa đã biết) rồi mới vào phòng.

### Gene (thêm cuối GENES, mặc định 0 = tắt)
- `yard_secure_max` ∈ [0, 30] giây: thời gian tối đa của 1 yard SECURE. **0 = tắt** (hành vi cũ y hệt, chỉ thêm metric đo). `dim()` → 23; vector 22 phần tử → gene = 0.

### RaidCommander — thay đổi
Hằng số: `YARD_THREAT_R := 40.0`, `YARD_CLEAR_T := 2.0`.
Biến: `var _yard_used := {}` (FireteamLeader → room_id đã dùng yard SECURE).

1. `func _yard_threats(alive: Array[SquadBot]) -> Array[Vector3]`: `Drills.StackBreachDrill.known_threats(alive)` lọc giữ điểm `t` thỏa: nằm trong `_camp_rect` (2D), **không** nằm trong phòng nào (`r.contains_point(Vector3(t.x, 1.0, t.z))` cho mọi `_camp.get_rooms()`), khoảng cách phẳng tới `_centroid(alive)` ≤ `YARD_THREAT_R`.
2. Trong `_tick_clear`, nhánh bắt đầu phòng (`if (d_entry <= ROOM_START_DIST and _any_inside_camp(alive)) or d_entry <= 6.0:`), **trước** `start_room_clear`:
   - Đo (luôn chạy, mọi giá trị gene): `var yt := _yard_threats(alive)`; nếu `not yt.is_empty()` → `metrics["room_start_yard_known"] += 1`.
   - Nếu `doctrine != null and doctrine.yard_secure_max > 0.0`, `not yt.is_empty()`, `alive.size() >= 2`, `_yard_used.get(ft, "") != room.room_id` → `_yard_used[ft] = room.room_id`; `_secure_begin(ft, alive, true)`; `continue` (không start phòng tick này).
   - Mỗi team chỉ 1 yard SECURE cho mỗi phòng mục tiêu → sau đó luôn vào phòng (tránh kẹt).
3. `_secure_begin(ft, alive, yard := false)`: lưu `"yard": yard` và `"clear": 0.0` vào dict `_team_secure[ft]`. Yard → metric `yard_secure_count` (không cộng `secure_count`), log `"SECURE start (yard, threats=%d)"`.
4. `_secure_tick`: với yard SECURE:
   - `st["clear"]` += `_dt` khi `_yard_threats(alive).is_empty()`, ngược lại = 0. `st["clear"] >= YARD_CLEAR_T` → why = `"yard_clear"`.
   - Timeout dùng `doctrine.yard_secure_max` thay `SECURE_MAX`.
   - Giữ nguyên điều kiện `"lone"` và `"quiet"`.
   Không phải yard → giữ nguyên logic cũ.
5. `_secure_end`: yard → cộng `yard_secure_time_sum`, `yard_secure_clear_exit` (why `yard_clear` hoặc `quiet`), `yard_secure_timeout`; **không** cộng vào các metric `secure_*` cũ. Không phải yard → như cũ. Cả hai vẫn gọi `ft.end_external(...)` và `_team_room.erase(ft)`.
6. Metric mới khởi tạo 0 trong dict metrics: `room_start_yard_known`, `yard_secure_count`, `yard_secure_clear_exit`, `yard_secure_timeout`, `yard_secure_time_sum`. `tools/eval_doctrine.gd`: thêm vào `count_sum` (time_sum như `secure_time_sum`); `get_metrics()` snapped `yard_secure_time_sum` như `secure_time_sum`.
7. `_bot_ctx`: khi team đang yard SECURE, mode là EXTERNAL/whatever hiện có — thêm hậu tố `":YARD"` vào chuỗi mode để KIA trong yard SECURE tách riêng (bot → fireteam → `_team_secure.get(ft, {}).get("yard", false)`).

### Test (tools/test_tuning.gd, mục "== yard secure (P9.16)")
- Gene mặc định 0; 99 clamp 30; `dim() == 23` (sửa check 22 cũ); vector 22 phần tử → 0.
- Nếu tách được phần lọc thành hàm static thuần (vd `static func filter_yard_threats(threats: Array, camp_rect: Rect2, room_boxes: Array[AABB], center: Vector3, max_r: float) -> Array`) thì test: điểm ngoài rect bị bỏ; điểm trong phòng bị bỏ; điểm xa > max_r bị bỏ; điểm hợp lệ giữ.

### Định nghĩa xong
- `run_tests.bat` ALL PASSED.
- Smoke: `run_scenario.gd` preset 2 seed 2000–2002 với `--set=yard_secure_max:15` → log có `SECURE start (yard`, metric `yard_secure_count > 0`, không lỗi script.
- Gene 0: không đổi hành vi (chỉ đo `room_start_yard_known`).
- Eval (Opus): 60 seed dev với `yard_secure_max` 10/20 so với `20261203_d0_measure.json` theo P9.2.

## P9.17 B2 — Chọn phòng theo mức phơi lộ (spec chi tiết 2026-12-03)

*Bằng chứng:* KIA `CLEARING:APPROACH` ≈ 2.1/trận (mốc gộp), kẻ bắn 74% ở sân, 18% từ phòng khác. `_pick_room_for()` (raid_commander.gd) chỉ chọn phòng chưa clear **gần nhất** theo khoảng cách tâm đội → cửa, không xét đường chạy có bị nhìn thấy không. D2'/D4 (dừng lại, gác) đều làm chậm đội; B2 chỉ đổi **thứ tự** phòng, không thêm thời gian chờ.

### Gene (thêm cuối GENES, mặc định 0 = tắt)
- `w_exposure` ∈ [0, 30] (m tương đương cho mỗi mối đe dọa nhìn thấy đường chạy). **0 = tắt**: không raycast, hành vi y hệt. `dim()` → 24; vector 23 phần tử → 0.

### Hàm thuần (static, trong RaidCommander)
- `static func room_score(d_entry: float, exposure: float, w: float) -> float` → `d_entry + w * exposure`.
- `static func pick_room_index(dists: Array, exposures: Array, w: float) -> int` → index có `room_score` nhỏ nhất (hòa → index nhỏ hơn); mảng rỗng → −1.

### Đo phơi lộ (chỉ khi `w_exposure > 0`)
Hằng số: `EXPOSE_MAX_R := 60.0`, `EXPOSE_SAMPLES := [0.25, 0.5, 0.75, 1.0]`, `EXPOSE_EYE := 1.5`, `EXPOSE_BODY := 1.2`.
- `func _room_exposure(c: Vector3, entry: Vector3, threats: Array[Vector3], rooms_r: RoomVolume, probe: SquadBot) -> int`:
  - Điểm mẫu `p_k = c.lerp(entry, k)` với k trong `EXPOSE_SAMPLES` (y = 0).
  - Với mỗi threat `t`: bỏ qua nếu `t` nằm trong phòng mục tiêu `rooms_r` (`rooms_r.contains_point(Vector3(t.x, 1.0, t.z))` — địch trong phòng mục tiêu là việc của drill). Đếm +1 nếu **có ít nhất 1** `p_k` với khoảng cách 2D `t`–`p_k` ≤ `EXPOSE_MAX_R` và `probe._point_has_los_to(t + Vector3(0, EXPOSE_EYE, 0), p_k + Vector3(0, EXPOSE_BODY, 0))` (ray chỉ va môi trường, khói chặn). Dừng kiểm tra các `p_k` còn lại khi đã thấy.
  - `probe` = bot còn sống đầu tiên trong `alive` (chỉ dùng để lấy world/physics). Không có → 0.
- `threats` = `Drills.StackBreachDrill.known_threats(all_alive_swat)` — intel của **cả đội SWAT** (radio), không dùng vị trí thật của địch. Tính **1 lần** mỗi lần gọi `_pick_room_for` (không tính lại cho từng phòng).

### Thay đổi `_pick_room_for()`
- Giữ nguyên: nhánh trả `cur` (phòng đang gán), logic `owner`/`fallback`.
- Trong vòng lặp ứng viên (phòng chưa clear, không bị team khác sở hữu): gom `dists`, `rooms`. Nếu `doctrine != null and doctrine.w_exposure > 0` → tính `exposures` bằng `_room_exposure`, ngược lại `exposures` = toàn 0. Chọn `best` = `rooms[pick_room_index(dists, exposures, w)]`.
- Với w = 0 kết quả phải trùng phòng gần nhất cũ (hòa → phòng xuất hiện trước trong `clear_queue`, như `<` cũ).

### Đo (metric commander, khởi tạo 0, cộng `count_sum` của eval)
- `room_pick_count`: số lần chọn phòng mới (khi `best != cur`).
- `room_pick_exposed`: tổng `exposure` của phòng được chọn (chỉ khi gene > 0).
- `room_pick_diverted`: số lần phòng được chọn **khác** phòng gần nhất (chỉ khi gene > 0).
- Log khi diverted: `"Commander: %s room pick %s (exp %d) over nearest %s (exp %d)"`.

### Test (tools/test_tuning.gd, mục "== room exposure (P9.17)")
- Gene mặc định 0; 99 → 30; `dim() == 24` (sửa check 23 cũ); vector 23 phần tử → 0.
- `room_score(20, 2, 10) == 40`.
- `pick_room_index([10, 20], [0, 0], 10) == 0`; `([10, 20], [2, 0], 10) == 1`; `([10, 20], [2, 0], 0) == 0`; hòa `([10, 10], [0, 0], 5) == 0`; rỗng → −1.

### Định nghĩa xong
- `run_tests.bat` ALL PASSED.
- Smoke: `run_scenario.gd` preset 2, seed 2000–2002, `--set=w_exposure:15` → không lỗi script; báo `room_pick_count`, `room_pick_exposed`, `room_pick_diverted` (có thể = 0 nếu không có intel lúc chọn — ghi lại).
- Gene 0 không đổi hành vi.
- Eval (Opus): `w_exposure` 10 và 25 vs mốc gộp 4 file (P9.2 cập nhật 2026-12-03).

## P9.18 Bước C — Doctrine v2 và sweep độ nhạy (spec chi tiết 2026-12-03, thay P9.5)
*Mục tiêu:* biến các hằng số chiến thuật hardcode thành gene, rồi đo gene nào thực sự ảnh hưởng kết quả. Gene không ảnh hưởng thì đóng băng, không đưa vào ES (Bước D).
Bỏ khỏi P9.5: `staging_max_dist` (B1 đã bỏ); `w_exposure` đã có sẵn (B2).

### 1. Doctrine v2 (`scripts/ai/swat/swat_doctrine.gd`)
- **Xóa 5 gene chết** khỏi `GENES` và xóa biến `@export`: `suppress_bias`, `frag_min_targets_x2`, `stealth_patience`, `prio_officer`, `prio_threat_ally`.
  Trước khi xóa, kiểm tra lại bằng grep: ngoài `swat_doctrine.gd` không file nào trong `scripts/` hay `tools/` đọc chúng. Xóa các dòng đó trong `training/baseline_doctrine.tres` và `training/best_doctrine.tres`.
- **Thêm 8 gene** vào cuối `GENES`, theo thứ tự dưới. Giá trị mặc định của biến bằng hằng số hiện tại, để hành vi không đổi:

  | Gene | Khoảng | Mặc định | Thay cho | Chỗ dùng |
  |---|---|---|---|---|
  | `room_start_dist` | 10–60 | 45.0 | `RaidCommander.ROOM_START_DIST` | `raid_commander.gd` (`d_entry <= ROOM_START_DIST`) |
  | `drill_trigger_dist` | 8–30 | 14.0 | `RaidCommander.DRILL_TRIGGER_DIST` | `raid_commander.gd` (gate drill) |
  | `secure_max` | 4–30 | 12.0 | `RaidCommander.SECURE_MAX` | `_secure_tick` (SECURE thường; yard vẫn dùng `yard_secure_max`) |
  | `secure_quiet` | 1–10 | 4.0 | `RaidCommander.SECURE_QUIET` | `_secure_tick` |
  | `screen_min_dist` | 4–16 | 8.0 | `StackBreachDrill.SCREEN_MIN_DIST` | `drills.gd` |
  | `resmoke_cd` | 1.5–8 | 3.0 | `StackBreachDrill.RESMOKE_CD` | `drills.gd` |
  | `bound_timeout` | 3–12 | 7.0 | `FireteamLeader.BOUND_TIMEOUT` | `fireteam_leader.gd` (chỉ nhánh không `press`; nhánh `press` giữ 3.5) |
  | `cohesion_factor` | 1.5–4 | 2.5 | `FireteamLeader.COHESION_FACTOR` | `fireteam_leader.gd` |

- Giữ các hằng số cũ làm fallback khi `doctrine == null`. Cách nối dây:
  - `RaidCommander`: đọc `doctrine.<gene> if doctrine != null else <CONST>` tại chỗ dùng. Có thể dùng hàm helper nhỏ.
  - `StackBreachDrill`: thêm biến instance `screen_min_dist := SCREEN_MIN_DIST` và `resmoke_cd_max := RESMOKE_CD`. Đặt tên khác `_resmoke_cd` đang có. Commander gán cạnh dòng `rear_guard_r`.
  - `FireteamLeader`: thêm biến `bound_timeout := BOUND_TIMEOUT` và `cohesion_factor := COHESION_FACTOR`, gán trong `apply_doctrine()`.
- `dim()` = 24 − 5 + 8 = **27**. Cập nhật mọi check `dim() == 24` trong `tools/test_tuning.gd`.
- Gene cũ có giá trị 0 = tắt (`elev_*`, `ammo_*`, `rear_guard_r`, `yard_secure_max`, `w_exposure`) giữ nguyên.

### 2. Sweep (`tools/analysis/sweep_doctrine.py`, Python stdlib)
- Gọi `tools/eval_doctrine.gd` cho từng giá trị gene:
  `--doctrine=res://training/baseline_doctrine.tres --seeds=<S> --start_seed=2000 --preset=2 --jobs=<J> --set=<gene>:<v> --out=res://training/evals/sweep/<gene>_<v>.json`
  - Godot exe lấy từ biến môi trường `GODOT`, nếu không có thì dùng đường dẫn mặc định giống `run_tests.bat`.
  - Format `<v>` bằng `%g`.
- **Bỏ qua lần chạy đã có file kết quả.** Nhờ đó có thể resume sau khi dừng; thêm `--force` để chạy lại.
- CLI:
  ```
  python tools/analysis/sweep_doctrine.py run --genes=room_start_dist,drill_trigger_dist --values=5 --seeds=30 --jobs=6 [--force] [--dry-run]
  python tools/analysis/sweep_doctrine.py report --base=<f1,f2,...> [--genes=...] [--out=docs/sweep-report.md]
  ```
  - `--genes` mặc định là danh sách ưu tiên `DEFAULT_GENES` (mục 3).
  - Danh sách khoảng gene và mặc định khai báo trong `GENE_SPACE` của script, khớp `swat_doctrine.gd`. Test so khớp 2 nơi này (mục 4).
- **Hàm thuần**, có test:
  - `value_grid(lo, hi, default, n) -> list[float]`:
    - Trả `n` giá trị đều trên [lo, hi], gồm 2 đầu mút, làm tròn 3 chữ số thập phân.
    - Bỏ giá trị cách `default` < 2% độ rộng khoảng, vì mặc định đã có trong mốc.
    - `n` < 2 → `[lo, hi]`.
  - `sweep_files(gene, values, root)` trả đường dẫn file theo quy ước trên.
  - `classify(rows, noise)`: `rows` = list `{value, fit_mean, fit_lo, fit_hi, kia_mean, kia_lo, kia_hi, win_mean, rooms_mean}` (delta so với mốc). Trả về:
    - `"CANDIDATE"` nếu có giá trị với `fit_lo > 0`, hoặc `kia_hi < 0` và `win_mean >= 0`;
    - `"HARMFUL_EDGE"` nếu có giá trị với `fit_hi < 0` nhưng không có giá trị nào CANDIDATE. Gene này có ảnh hưởng, giữ cho ES, khoảng có thể thu hẹp;
    - `"FREEZE"` nếu (max − min của `fit_mean`) < `noise`;
    - `"WEAK"` cho các trường hợp còn lại.
    - `noise` mặc định 15.0. [Inference] Gần mức lệch 11 fitness giữa 2 lần chạy 60 seed của cùng mốc, cộng thêm biên vì 30 seed nhiễu hơn.
- Lệnh `report`:
  - Mỗi gene: so mỗi file sweep với mốc gộp `--base` bằng `compare_evals.merge_runs`, `paired` và `analyse` (import module, không gọi subprocess). Ghép cặp theo các seed chung.
  - In bảng Markdown cho từng gene: `value | Δfitness [CI] | ΔKIA [CI] | Δwin | Δrooms`, rồi dòng `→ <CLASS>`.
  - Cuối báo cáo: bảng tổng `gene | class | best value (Δfitness lớn nhất)`.
  - File sweep chưa có thì ghi `missing` và bỏ qua; không báo lỗi.

### 3. Danh sách gene sweep (`DEFAULT_GENES`, theo thứ tự ưu tiên)
`room_start_dist, drill_trigger_dist, screen_min_dist, resmoke_cd, secure_max, secure_quiet, bound_timeout, cohesion_factor, bound_length, aggression, formation_spacing, abort_casualty_ratio, u_smoke, u_flash, u_frag`.
- Không sweep:
  - Gene "0 = tắt": đã eval riêng.
  - `peel_threshold`: B5, cơ chế chưa bao giờ kích hoạt.
  - `w_*` planner: để sau, chỉ làm nếu còn thời gian.
- [Inference] Ước tính: 5 giá trị × 30 seed = 150 trận ≈ 23 phút/gene. 15 gene ≈ 6 giờ (chạy qua đêm, có resume).

### 4. Tests
- `tools/test_tuning.gd`:
  - `dim() == 27`.
  - Round-trip vector vẫn PASS.
  - Doctrine mới tạo có 8 gene mới bằng đúng hằng số cũ. So trực tiếp với `RaidCommander.ROOM_START_DIST`, `Drills.StackBreachDrill.SCREEN_MIN_DIST`, `FireteamLeader.BOUND_TIMEOUT`, …
  - 5 gene chết không còn trong `GENES`.
  - `FireteamLeader.apply_doctrine` gán `bound_timeout` và `cohesion_factor`.
  - `--set=room_start_dist:20` qua `apply_overrides` → 20; giá trị 100 bị clamp về 60.
- `tools/analysis/test_sweep_doctrine.py` (unittest):
  - `value_grid`: đầu mút, bỏ giá trị gần mặc định, `n` = 1.
  - `classify`: đủ 4 nhánh.
  - `sweep_files`: tên file.
  - `GENE_SPACE` khớp `GENES` trong `swat_doctrine.gd`. Parse file `.gd` bằng regex `\["(\w+)", ([\d.]+), ([\d.]+)\]`; mọi gene trong `GENE_SPACE` có cùng khoảng.
- `run_tests.bat` ALL PASSED.

### 5. Kiểm chứng (Opus)
1. Hành vi không đổi:
   - Eval baseline 60 seed sau refactor (`--tag=v2_base`), so với mốc gộp 4 file. Kỳ vọng mọi CI chứa 0.
   - [Inference] Sim không tất định giữa các lần chạy, nên không so từng trận.
   - Nếu khác có ý nghĩa: tìm lỗi nối dây trước khi sweep.
   - Nếu không khác: `v2_base` thành file thứ 5 của mốc gộp.
2. `sweep_doctrine.py run` chạy nền, rồi chạy `report` với mốc gộp, ghi vào `docs/tuning-log.md`.
3. Gene CANDIDATE:
   - Eval lại 60 seed ở giá trị tốt nhất.
   - KEEP theo P9.2 → cập nhật `baseline_doctrine.tres`.
   - [Inference] Chọn giá trị tốt nhất trong 4–5 giá trị là chọn trên dữ liệu đã xem, nên phải kiểm chứng ở held-out (M3).

### Định nghĩa xong
- Tests PASS.
- `sweep_doctrine.py run --dry-run` in đúng lệnh và danh sách file.
- Smoke: `run --genes=resmoke_cd --values=2 --seeds=2 --jobs=2` tạo 2 file; `report` in bảng.
