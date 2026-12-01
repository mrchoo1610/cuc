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
