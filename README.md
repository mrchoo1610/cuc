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

## Chạy và kiểm thử (CLI / Headless)

Mở project trực tiếp bằng **Godot 4.7+**, hoặc chạy các script kiểm thử tự động trong `tools/` bằng dòng lệnh:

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

## Tài liệu tham khảo nội bộ

- [Kế hoạch & kiến trúc Animation (`docs/ANIMATION_PLAN.md`)](docs/ANIMATION_PLAN.md)
- [Danh mục Animation (`docs/ANIM_CATALOG.md`)](docs/ANIM_CATALOG.md)
- [Hướng dẫn thay model Sketchfab `.glb` (`assets/models/README_SKETCHFAB.md`)](assets/models/README_SKETCHFAB.md)
