# Combat Urban City (CUC)

Mô phỏng chiến đấu tổ đội chiến thuật góc nhìn trên cao (Low-Poly Tactical Urban Squad Auto-Combat Simulation) xây dựng bằng **Godot 4.7** (Forward Plus), kết hợp AI phối hợp theo đội hình, hệ thống cover thông minh, đạn đạo ngẫu nhiên (stochastic ballistics), sát thương theo vùng giải phẫu và pipeline animation chuyên sâu.

---

## Tính năng chính

- **Hai chế độ chiến đấu:**
  - **Demo Range (`scenes/demo_range.tscn` — scene mặc định):** Bãi tập đối kháng giúp quan sát chi tiết hành vi AI, cover, ngắm bắn, nạp đạn, băng bó và phản ứng trúng đạn.
  - **Urban 5v5 (`scenes/main.tscn`):** Giao tranh 5v5 giữa hai đội **Alpha (SWAT)** và **Bravo (Soldier)** trong môi trường đô thị với hệ thống sinh `CoverPoint` tự động (`UrbanArena`).
- **5 vai trò chiến thuật (`scripts/ai/swat_classes.gd`):**
  - **Assaulter (`RIFLEMAN`):** Tác chiến cơ bản, dùng Carbine `ar` (5.56x45), giữ đội hình.
  - **Breacher (`BREACHER`):** Áp sát nhanh, trang bị Shotgun (`12G Buck`), giáp ngực + mũ chống đạn cao, mang `2` flashbang, chủ động đánh tạt sườn (`flank_aggression`).
  - **Support (`SUPPORT`):** Hỏa lực áp chế (`ar_lmg` / SAW LMG 5.56x45, băng đạn 45/60 viên), tỷ lệ bắn áp chế cao (`suppress_fire_chance = 0.70`).
  - **Marksman (`MARKSMAN`):** Bắn tỉa chính xác tầm xa bằng DMR (`7.62x51`, xuyên giáp `0.60`), ưu tiên cover cao.
  - **Medic (`MEDIC`):** Cơ động với SMG (`9x19`), mang `3` medkit, rút ngắn thời gian băng bó (`0.55x`) và ưu tiên hộ tống/cứu đồng đội bị thương.
- **Hệ thống vũ khí & đạn đạo (`scripts/ai/weapon_specs.gd`, `scripts/combat/`):**
  - Hỗ trợ `ar`, `ar_lmg`, `dmr`, `shotgun`, `smg`, `smg_cqb` và súng phụ `pistol` (rút sidearm khi hết đạn hoặc cần đổi nhanh), cùng lựu đạn choáng (`flashbang.gd`), rơi vũ khí vật lý (`dropped_weapon.gd`) và nảy đạn/VFX (`impact_vfx.gd`).
  - Hitbox giải phẫu (`anatomical_hitbox.gd`) phân biệt đầu (giáp mũ có xác suất làm lệch đạn/choáng), ngực (giáp tấm), bụng, tay trái/phải (làm chậm nạp đạn hoặc rơi súng) và chân (vấp ngã, đi khập khiễng, bò).
- **Pipeline Animation mượt (`scripts/ai/bot_animator.gd`, `scripts/ai/upper_body_modifier.gd`):**
  - `AnimationNodeBlendSpace2D` cho 3 tư thế Đứng / Ngồi / Bò (`StandLoco`, `CrouchLoco`, `CrawlLoco`), khớp tốc độ theo vận tốc thật (`LocoScale`) và xoay tại chỗ (`Turn90_L/R_InPlace`).
  - `UpperBodyModifier` (`SkeletonModifier3D`) xử lý IK 2-bone tay trái bám ốp lót (`Foregrip`), Aim Offset 2D, giật súng cộng dồn (additive recoil), phản ứng trúng đạn theo hướng & bộ phận, nghiêng người ló cover (peek `LOW`/`HIGH`) và animation LOD 3 mức.
- **Ghi log & phân tích trận đấu (`scripts/core/match_logger.gd`):** Ghi thống kê trận đấu và chỉ số độ mượt animation (`avg_foot_slip_mps`, `max_pose_jump_deg_s`, `avg_state_changes_per_s`).

---

## Điều khiển trong game

| Phím / Chuột | Chức năng |
|---|---|
| `W A S D` / Phím mũi tên | Di chuyển camera chiến thuật |
| `Q` / `E` hoặc Giữ chuột phải / giữa + kéo | Xoay camera |
| Cuộn chuột | Phóng to / thu nhỏ (`11.0` – `44.0`) |
| `Space` | Bắt đầu giao tranh (ở Demo Range) / Tạm dừng – Tiếp tục |
| `R` | Chơi lại trận mới |
| `1` / `2` / `3` | Đổi tốc độ mô phỏng (`0.5x` / `1.0x` / `2.0x`) |
| `T` | Bật / tắt overlay gỡ lỗi |
| `Tab` | Chuyển đổi qua lại giữa **Demo Range** và **Urban 5v5** |

---

## Cấu trúc thư mục

```text
├── project.godot               # Cấu hình Godot 4.7 (Forward Plus, 1600x900)
├── scenes/
│   ├── demo_range.tscn         # Scene bãi tập mặc định
│   ├── main.tscn               # Scene giao tranh đô thị 5v5
│   ├── anim_lab.tscn           # Scene kiểm tra animation trực quan
│   ├── combat/projectile.tscn  # Prefab đạn
│   └── units/squad_bot.tscn    # Prefab nhân vật bot
├── scripts/
│   ├── ai/                     # AI tổ đội, class, vũ khí, BotAnimator, UpperBodyModifier, AnimMetrics
│   ├── blender/                # Script Python tự động dựng/export animation & asset trong Blender
│   ├── combat/                 # Projectile, hitbox giải phẫu, flashbang, dropped weapon, VFX
│   ├── core/                   # BattleManager, DemoManager, TacticalCamera, MatchLogger
│   ├── tools/                  # Script điều khiển scene anim_lab
│   ├── ui/                     # BattleHUD
│   └── world/                  # UrbanArena, DemoRange, CoverPoint, PBR materials
├── assets/
│   ├── animations/             # Thư viện animation (.glb), bonemap (.tres), animation_tuning.tres
│   ├── blender/                # File nguồn .blend
│   └── models/                 # Model nhân vật, vũ khí, môi trường, props (.glb) & README_SKETCHFAB.md
├── tools/                      # Công cụ chạy CLI/headless để kiểm tra animation & cân bằng
└── docs/                       # Tài liệu ANIMATION_PLAN.md, ANIM_CATALOG.md và ảnh đối chiếu
```

---

## Môi trường phát triển

| Thành phần | Phiên bản / quy ước |
|---|---|
| Engine | **Godot 4.7.2-stable, bản thường (không .NET)**, chỉ GDScript |
| Biến môi trường | `GODOT` = đường dẫn tới `Godot_v4.7.2-stable_win64_console.exe` (các file `.bat` và lệnh test dùng biến này) |
| Git | `core.autocrlf=false`, xuống dòng do `.gitattributes` quyết định (LF; `.bat` là CRLF) |
| Git LFS | Bắt buộc cài (`git lfs install`). File nhị phân **mới hoặc sửa** (`.glb`, `.png`, `.blend`, âm thanh, font, `.onnx`) tự vào LFS |
| Editor | Tôn trọng `.editorconfig` (tab cho `.gd`, LF, UTF-8) |
| Python (RL, tùy chọn) | Python 3.12, venv `.venv-rl/`, `training/rl/requirements.txt` |

Thiết lập máy mới (một lần):

```powershell
git lfs install
git config core.autocrlf false
[Environment]::SetEnvironmentVariable("GODOT", "<đường dẫn>\Godot_v4.7.2-stable_win64_console.exe", "User")
```

Chạy toàn bộ test: `run_tests.bat` (headless, giống CI), `run_tests.bat --all` (thêm các test chạy có cửa sổ), hoặc `run_tests.bat test_camp test_room_entry` (chỉ test được chỉ định). Log nằm ở `tmp/test-logs/`. CI (GitHub Actions, `.github/workflows/tests.yml`) chạy bộ headless trên mỗi push/PR.

## Chạy và kiểm thử (CLI / Headless)

Mở project trực tiếp bằng **Godot 4.7.2**, hoặc chạy các script kiểm thử tự động trong `tools/` bằng dòng lệnh:

```powershell
# Kiểm tra toàn bộ clip, AnimationTree, track xương và khớp timer gameplay
Godot --headless --path . --script tools/validate_anims.gd

# Chạy bộ test hồi quy animation (stance x thương tích x hành động, LOD, time_scale/pause, 5 kiểu chết)
Godot --headless --path . --fixed-fps 60 --script tools/test_anim_suite.gd

# Đo chỉ số độ mượt animation (foot slip, pose jump, pose jerk, state switch/s)
Godot --headless --path . --script tools/anim_metrics_report.gd -- --csv anim_metrics.csv

# Mô phỏng N trận 5v5 headless để thống kê cân bằng vai trò & sự kiện chiến thuật
Godot --headless --path . --fixed-fps 60 --script res://tools/balance_report.gd -- --rounds=50

# Render ảnh kiểm tra góc Front / Right / Top vào user://anim_lab/ (cần cửa sổ, không dùng --headless)
Godot --path . --script tools/anim_lab.gd -- --golden
```

---

## Camp Raid (Phase 1 — thao trường)

Thao trường đột kích trại địch (`scenes/camp_raid.tscn`, **không** phải scene mặc định): map 120×100m với trại địch (hàng rào `wall`/`chainlink`, cổng + chòi gác, tháp canh có ramp, barrack 2 phòng, HQ 4 phòng + hành lang, kho đạn/bãi xe/bao cát), vùng tiếp cận (cây, bụi, đá, mương, xe hỏng) và đồi overwatch. Mọi thứ dựng từ `CampConfig` (deterministic theo `seed`), chưa có AI chiến dịch (Phase 2+); chế độ **Live test** dùng AI `SquadBot` hiện có để kiểm tra navmesh/cover/hiệu năng.

- `scripts/world/enemy_camp.gd` (`EnemyCamp`): dựng trại + navmesh + `CoverPoint`, sinh spawn địch / insertion SWAT / patrol route / `RoomVolume` / overwatch. `build_camp()` là coroutine (chờ navmap đồng bộ): dùng `await camp.build_camp(cfg)` hoặc nghe signal `camp_ready`.
- `scripts/world/room_volume.gd` (`RoomVolume`): `room_id`, `building_id`, `entry_points`, `bounds` (AABB).
- `scripts/core/camp_config.gd` (`CampConfig`) + 4 preset trong `data/scenarios/`: `l1_outpost` (10 địch), `l2_camp` (25), `l3_garrison` (50, mặc định), `l4_fortress` (50, 1 cổng, ít cover).
- `scripts/core/raid_manager.gd` (`RaidManager`) + `scripts/ui/raid_hud.gd`: điều khiển scene, spawn 8 SWAT vs N địch, HUD.

| Phím | Chức năng |
|---|---|
| `R` | Seed mới (dựng lại trại) |
| `1` – `4` | Đổi preset L1…L4 |
| `T` | Overlay (cover, điểm spawn, route, AABB phòng) |
| `H` | Ẩn/hiện mái |
| `P` | Preview: spawn đủ địch + SWAT, đứng yên (`ready_hold`) |
| `Space` | Live test: bỏ `ready_hold`, AI hiện có đánh nhau |
| `G` | Debug: tăng alert level của trại (CALM → SUSPICIOUS → ALERT → COMBAT → CALM) |
| `Tab` | Về `demo_range.tscn` |
| `W A S D` / `Q E` / cuộn chuột | Camera chiến thuật |

**Garrison (Phase 2):** địch trong trại không còn lang thang. Tháp/cổng/HQ đứng post, tuần tra đi theo route, barrack ngủ (dormant). `scripts/ai/camp_garrison.gd` giữ **alert level** toàn trại (`CALM → SUSPICIOUS → ALERT → COMBAT`), nâng theo tiếng súng (súng giảm thanh chỉ nghe được trong `noise_radius`), thấy xác, bị bắn, tuần tra mất liên lạc; `scripts/ai/enemy_morale.gd` cho morale / rout / đầu hàng. Win khi ≥ 90% địch chết hoặc đầu hàng. HUD có dòng `Alert: ... | Morale avg | Rout | Surr | Neutralized`, nhãn trên đầu địch: `zZ` ngủ, `?` điều tra, `!` có intel, `RUN` rout, `SURR` đầu hàng. Luật + số đo: `docs/GARRISON.md`. Tắt bằng `RaidManager.use_garrison = false`.

Chạy test (headless, thoát mã 0 nếu đạt; in thêm số đo hiệu năng l3 live 600 physics frame):

```powershell
Godot --headless --path . --script res://tools/test_camp.gd
```

Test garrison (nên chạy windowed; mô phỏng dài chạy ở `Engine.time_scale = 2`):

```powershell
Godot --path . --script res://tools/test_garrison.gd
```

**Fireteam (Phase 3):** 2 đội SWAT (`Red` = S1-*, `Blue` = S2-*) không còn tự chạy AI 5v5 riêng. `scripts/ai/swat/formation.gd` (`Formation`, toán đội hình WEDGE/FILE/LINE/STACK) và `scripts/ai/swat/fireteam_leader.gd` (`FireteamLeader`, tick 4 Hz) giao **task** (`SquadBot.set_task`: MOVE_TO / FOLLOW_SLOT / BOUND / OVERWATCH / HOLD) trên một route cố định (insertion → cổng → HQ). Chưa chạm địch: đi đội hình (WEDGE ngoài trại, FILE gần cổng / trong trại), point chờ khi thành viên tụt xa. Chạm địch / bị bắn: bounding overwatch (2 cặp luân phiên, một cặp BOUND tới cover phía trước, cặp kia OVERWATCH). SWAT ưu tiên bắn địch đang nhắm đồng đội > sĩ quan > súng máy. HUD có dòng `Red: BOUNDING swaps 3 prog 42m | Blue: TRAVEL prog 30m`; phím **T** vẽ thêm route, slot đội hình (đội đang TRAVEL), bound target (vàng) và marker overwatch (xanh lá) của mỗi đội; log đổi mode `Red: TRAVEL -> BOUNDING (contact)`. Luật + số đo: `docs/FIRETEAM.md`. Tắt bằng `RaidManager.use_fireteams = false` (hoặc `--fireteam=0` trong `lethality_report`); bot có `fireteam == null` (địch, 5v5, demo) giữ nguyên hành vi cũ.

Test fireteam (nên chạy windowed; mô phỏng dài chạy ở `Engine.time_scale = 2`):

```powershell
Godot --path . --script res://tools/test_fireteam.gd
```

## Giáp & hồ sơ bất đối xứng (Phase 2a)

- `scripts/ai/armor_profiles.gd` (`ArmorProfiles`): hồ sơ `swat` / `swat_breacher` / `swat_marksman` / `conscript` / `guard` / `veteran` / `officer` (mũ, số tấm giáp, vùng che, ngưỡng xuyên, spread, phản xạ, chịu áp chế, băng bó, đạn AP).
- `SquadBot.armor_profile` rỗng = hành vi cũ (5v5, demo range). `RaidManager` gán hồ sơ cho SWAT theo vai trò và cho địch theo meta `profile` của `EnemyCamp` (`RaidManager.use_armor_profiles = false` để tắt).
- Số liệu thống kê tử vong: `docs/LETHALITY.md`.

```powershell
Godot --path . --script res://tools/test_armor.gd
Godot --headless --path . --fixed-fps 60 --script res://tools/lethality_report.gd -- --rounds=12 --profiles=1 --cap=240
```

---

## Tài liệu tham khảo nội bộ

- [Kế hoạch & kiến trúc Animation (`docs/ANIMATION_PLAN.md`)](docs/ANIMATION_PLAN.md)
- [Danh mục Animation (`docs/ANIM_CATALOG.md`)](docs/ANIM_CATALOG.md)
- [Hướng dẫn thay model Sketchfab `.glb` (`assets/models/README_SKETCHFAB.md`)](assets/models/README_SKETCHFAB.md)
