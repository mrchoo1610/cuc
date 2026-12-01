# Kế hoạch làm mượt animation cho unit

Nhãn: **[Đã xác minh]** = đọc từ code/chạy thử trong session này; **[Suy luận]** = suy ra từ code/ảnh chụp, chưa kiểm chứng trong game; **[Ước tính]** = công sức ước lượng, chưa có số đo.

## 1. Hiện trạng

**Kiến trúc hiện tại** [Đã xác minh] (`scripts/ai/bot_animator.gd`)
- Lớp thân dưới: `AnimationNodeStateMachine`, ~21 state rời rạc (Idle/Walk/Jog/Sprint/Crouch/Crawl/Death), crossfade cố định 0.18s, hướng chọn bằng trục trội nhất (`_pick_directional_anim`).
- Lớp hành động toàn thân: `OneShot` (Dodge, Hit_*, Crawl_Enter).
- Lớp thân trên (lọc xương): `Rifle_Aim` → `Rifle_Shoot` (OneShot) → `Rifle_Reload` (OneShot) → `Bandage` (Blend2).
- Animation thân dưới là mocap Quaternius (retarget qua `bonemap_quaternius.tres`); animation súng trường/băng bó vẽ trong Blender (`scripts/blender/build_unit_animations.py`).
- Súng gắn vào `Hand.R` bằng một offset cố định; tay trái chỉ "đứng đúng chỗ" nhờ animation, không bám súng.

**Vấn đề chính** (mọi mục [Suy luận] trừ khi ghi khác)
| # | Vấn đề | Dấu hiệu |
|---|---|---|
| 1 | Locomotion là state rời rạc, đổi hướng bị "giật" khi trục trội đổi | `_pick_directional_anim` |
| 2 | Tốc độ chân không khớp vận tốc thật → trượt chân | move_speed bị nhân 0.7/0.35/0.55/0.78 nhưng tốc độ phát anim không đổi *(đã scale bước đầu ở Quick win 3)* |
| 3 | Bot xoay thân bằng `lerp_angle`, không có animation xoay → trượt chân | `_face_towards` |
| 4 | Tay trái lệch khỏi ốp lót khi thân nghiêng khác tư thế đứng | Đã quan sát ở Blender vs Godot (tay phải lệch ~10cm) [Đã xác minh] |
| 5 | Reload dài cố định 1.75s, game thì ×2.2 khi tay bị thương | `reload_duration` vs animation *(đã scale theo `reload_total` ở Quick win 3)* |
| 6 | Hit flinch toàn thân ghi đè luôn animation ngắm; không phân biệt hướng đạn | `ActionOneShot` *(Quick win 2 giữ `0.35` aim khi trúng đạn; cần additive ở Phase 3)* |
| 7 | Băng bó: súng bị ẩn (`visible=false`) rồi hiện lại → "pop" | `bot_animator.gd` *(đã chuyển sang sling ngực 0.22s ở Quick win 1)* |
| 8 | Chết: chỉ Death01/02 ngẫu nhiên, không theo hướng đạn/bộ phận | `update()` |
| 9 | Chưa dùng Crouch_Enter/Exit, chưa có peek/lean khi nấp | không có trong tree *(đã xác nhận clip có sẵn trong `ANIM_CATALOG.md`)* |
| 10 | Ngón tay không curl, một offset súng cho cả AR và SMG | `attach_weapon` *(curl ngón tay dời Phase 6; rig chưa map xương ngón tay)* |

## 2. Ma trận hành động

| Hành động trong game | Kích hoạt (code) | Hiện trạng | Mục tiêu | Phase |
|---|---|---|---|---|
| Đứng chờ / ready-hold | `ready_hold_mode` | Idle + Rifle_Aim | Idle thở, nhìn quanh, aim offset theo mục tiêu | 2 |
| Đi/chạy/chạy nước rút | `velocity`, `move_speed` | State rời | BlendSpace2D + khớp tốc độ + xoay tại chỗ | 1 |
| Chạy khi bị thương (khập khiễng, chảy máu, đau bụng) | `leg_hits`, `bleeding`, `abdomen_injured` | Idle_Tired / bỏ Sprint | Bộ anim riêng, blend theo mức thương | 1, 3 |
| Chuyển đứng↔ngồi↔bò | `crouching`, `crawling` | Nhảy state | Tham số `stance` blend + Crouch_Enter/Exit | 1, 4 |
| Vào cover / strafe trong cover | `is_in_cover`, `_strafe_offset` | Dùng locomotion | Vào cover mượt, strafe thấp, bám hướng bảo vệ | 4 |
| Ló ra bắn / lean / bắn qua cover thấp | `CoverType`, `_process_combat` | Chưa có | Peek trái/phải/trên theo `protection_dir` | 4 |
| Bắn loạt | `_fire_one_round` | `Rifle_Shoot` OneShot | Recoil cộng dồn (additive), theo weapon, theo stance | 2 |
| Ngắm lên/xuống/trái/phải | `_face_towards` | Chỉ xoay thân | Aim offset 2D (pitch/yaw) | 2 |
| Nạp đạn | `_start_reload` | 1 anim, 1.75s | Đứng/ngồi, tốc độ theo `reload_duration` | 2 |
| Bị suppress / cúi né | `apply_suppression` | Chỉ chuyển ngồi | Flinch nhẹ/duck additive | 3 |
| Né đạn ngang | `_dodge_timer` | Dodge_L/R OneShot | Dodge theo hướng + hồi phục về ngắm | 3 |
| Trúng đạn (đầu/ngực/bụng/vai/chân) | `take_anatomical_hit` | Hit_* toàn thân | Phản ứng additive theo hướng + bộ phận | 3 |
| Choáng mũ (stun) | `stun_timer` | Crouch_Idle | Anim choáng riêng | 3 |
| Vấp chân / què / bò | `leg_hits` | Hit_Stomach / Crawl_Enter | Chuỗi vấp → khập khiễng → ngã → bò | 3 |
| Rơi súng / mất vũ khí | `_drop_weapon_with_physics` | Hạ tay, súng rơi | Anim tuột súng + tư thế phòng thủ | 3 |
| Băng bó | `bandaging` | Loop + ẩn súng | Enter → loop → exit, đeo súng (sling) | 4 |
| Chết (đầu/ngực/bụng/mất máu/đang bò) | `_die` | Death01/02 | Biến thể theo nguyên nhân + hướng, tùy chọn ragdoll | 3 |
| Chiến thắng / hết trận | `round_ended` | Không có | Idle thắng/thua nhẹ | 5 |

## 3. Các phase

### Phase 0 — Nền tảng đo & công cụ [Đã xong]
**Mục tiêu:** có cách *nhìn* và *đo* độ mượt trước khi sửa.
- Scene [`scenes/anim_lab.tscn`](../scenes/anim_lab.tscn) + [`scripts/tools/anim_lab_scene.gd`](../scripts/tools/anim_lab_scene.gd): chọn unit/vũ khí, phát từng clip hoặc tổ hợp (stance × tốc độ × hướng × thương tích), camera 3 góc + orbit, chụp ảnh; [`tools/anim_lab.gd`](../tools/anim_lab.gd) hỗ trợ `--golden` xuất bộ ảnh chuẩn.
- Script validator headless [`tools/validate_anims.gd`](../tools/validate_anims.gd): kiểm tra tên animation + `AnimationTree` leaf nodes, loop mode, track vs skeleton, độ dài clip vs timer gameplay (reload, stumble, stun, dodge).
- Chỉ số mượt ([`scripts/ai/anim_metrics.gd`](../scripts/ai/anim_metrics.gd)): trượt chân (`LeftFoot`/`RightFoot` khi chạm đất), độ giật tư thế (`pose_jump_max_deg_s`, `pose_jerk_rms_deg_s2`), số lần đổi state/giây; ghi vào [`MatchLogger`](../scripts/core/match_logger.gd) (mục `animation` ở `summary` và từng bot).
- Lệnh đo baseline 1 phát: [`tools/anim_metrics_report.gd`](../tools/anim_metrics_report.gd) (xuất bảng toàn bộ state + kịch bản chuyển hướng/stance/combat, tùy chọn `--csv`).
- Danh mục animation [`docs/ANIM_CATALOG.md`](./ANIM_CATALOG.md) + quy ước đặt tên (`Rifle_`, `Hit_`, `Death_`, `_Loop`, `_RM`).
- **Hoàn thành khi:** chạy 1 lệnh ra bảng chỉ số cho mọi state; ảnh chuẩn (golden) lưu lại để so sánh. [Đã đạt]

### Phase 1 — Locomotion mượt [Đã xong]
- Thay state rời bằng `AnimationNodeBlendSpace2D` (`StandLoco` 11 điểm gồm `Idle`/`Walk`/8 hướng `Jog`/`Sprint`; `CrouchLoco` 9 điểm; `CrawlLoco` 5 điểm), blend qua `StandCrouchMix` & `CrouchCrawlMix` theo tham số `_stance` (0 đứng, 0.5 ngồi, 1 bò).
- Khớp tốc độ (`LocoScale`): tính tốc độ gốc theo hướng/tư thế từ `CLIP_SPEED`, clamp `[0.60, 1.60]` và blend về `1.0` khi dừng hẳn; hạ `SPRINT_SPEED = 3.5` để Flanker (`3.85 m/s`) vào `Sprint`.
- Làm mượt hướng & hysteresis: lọc bất đối xứng tăng/giảm tốc + hysteresis `MOVE_ENTER_SPEED=0.22` / `MOVE_EXIT_SPEED=0.12`.
- Xoay tại chỗ (`TurnOneShot`): dẫn xuất `Turn90_L_InPlace` / `Turn90_R_InPlace` (gỡ yaw tích lũy trên `Hips` để bước chân tại chỗ), kích hoạt khi đứng yên xoay quá `36°`; bổ sung transition `-> End` cho cả `TurnState` và `ActionState`.
- Chân bị thương: dẫn xuất `Limp_Walk` từ mocap `Walk` (hạ hông, khom lưng, lê chân phải), blend mượt qua `LimpMix` và `TiredMix`.
- Bảng cấu hình chuyển trạng thái theo cặp (`TRANSITION_TUNING`: `stand_to_crouch`, `crouch_to_stand`, `to_crawl`, `from_crawl`, `to_death`).
- **Hoàn thành khi:** trượt chân giảm so với baseline Phase 0; không còn "pop" khi đổi hướng trong test 8 hướng. [Đã đạt]

### Phase 2 — Thân trên & vũ khí [Đã xong]
- IK tay trái bám marker `Foregrip` (`Marker3D` gắn trên mỗi súng): kiểm tra `TwoBoneIK3D` ở Godot 4.7.2 không tự giải trên rig retarget này nên dùng [`UpperBodyModifier`](../scripts/ai/upper_body_modifier.gd) (`extends SkeletonModifier3D`, chạy sau `AnimationTree` với `_tree.process_priority = -10`); IK 2-bone giải tích giữ tay trái bám ốp ở đứng/ngồi/bò và tắt mượt khi reload, băng bó, bị thương nặng hoặc mất súng.
- Điểm cầm riêng cho `ar` và `smg` qua `WEAPON_PROFILES` (`scale`, `hand_pos`, `hand_rot_deg`, `foregrip_local`, `sling_pos`, `recoil_deg`).
- Aim offset 2D: thêm `Rifle_Aim_Up/Down/Left/Right` trong [`build_unit_animations.py`](../scripts/blender/build_unit_animations.py) → `AimSpace` (`BlendSpace2D`), điều khiển theo `aim_pitch_deg` / `aim_yaw_deg` tới mục tiêu từ [`squad_bot.gd`](../scripts/ai/squad_bot.gd).
- Recoil dạng additive cộng dồn trong `UpperBodyModifier` (tỉ lệ theo loại súng `ar` > `smg` và stance `1.0 / 0.68 / 0.45`).
- Reload: thêm `Rifle_Reload_Crouch`, trộn qua `ReloadStanceMix` theo tư thế và scale theo `RELOAD_CLIP_LENGTH / reload_total` (khớp cả khi ×2.2).
- ~~Curl ngón tay~~ → dời sang Phase 6 (camera trên cao, xem mục 6).
- Chuyển tay bị thương: `InjuredAimMix` blend mượt theo `arm_injury_level` (`arm_r_hits * 0.65 + arm_l_hits * 0.45`).
- **Hoàn thành khi:** tay trái không lệch ốp ở đứng/ngồi/bò trong ảnh kiểm tra 3 góc; reload kết thúc đúng lúc đạn nạp xong. [Đã đạt]

### Phase 3 — Phản ứng chiến đấu [Đã xong]
- Hit reaction dạng additive trên lớp thân trên ([`UpperBodyModifier`](../scripts/ai/upper_body_modifier.gd)): phân biệt `HEAD`/`TORSO`/`ABDOMEN`/`ARM_L`/`ARM_R`, theo hướng đạn `local_hit_dir` (trái/phải/trước/sau) và khuếch đại theo `suppression` mà không ghi đè ngắm.
- Vấp chân/què/bò thành chuỗi: `Stumble_Leg` (`0.65s`, khớp `stumble_timer`) → `Limp_Walk` → `Crawl_Enter` (`2.13s`) → `Crawl`.
- Stun (mũ bị sượt): `Stun_Helmet` (`1.20s`, khớp `stun_timer`).
- Dodge: gắn `ActionScale` (`2.0x`) để `Dodge_Left/Right` (`1.30s`) khớp `_dodge_timer` (`0.65s`) và hồi phục mượt về ngắm.
- Suppress: `trigger_suppress_duck` + khom vai liên tục theo `suppression_level` trong `UpperBodyModifier`.
- Disarm: `Disarm_Drop` (`0.55s`) đồng bộ rơi súng + `Disarm_Idle` tư thế phòng thủ ôm tay.
- Death: 5 biến thể theo `death_cause` & trạng thái (`Death_Head`, `Death_Chest`, `Death_Abdomen`, `Death_Bleedout`, `Death_Crawl` nằm sấp tại chỗ) + xoay hướng ngã theo hướng đạn (không dùng ragdoll theo mục 6.1).
- **Hoàn thành khi:** mỗi nguyên nhân chết/thương tích có animation riêng, không có trường hợp rơi về pose mặc định (kiểm bằng validator + log). [Đã đạt]

### Phase 4 — Cover & hành động chiến thuật [Đã xong]
- Vào/ra cover: tự động phát `Crouch_Enter` / `Crouch_Exit` (`2.0x` = `0.42s`) ở lớp thân dưới khi vào/ra cover (vẫn giữ ngắm thân trên).
- Strafe trong cover ở tư thế thấp (`strafing_in_cover` giữ crouch), bám hướng `protection_dir` khi nạp đạn, băng bó, bị kìm hãm hoặc chưa có LOS.
- Peek: [`UpperBodyModifier`](../scripts/ai/upper_body_modifier.gd) nhận `peek_vec` từ [`squad_bot.gd`](../scripts/ai/squad_bot.gd) (`(0, 1)` nhô lên bắn qua `CoverType.LOW`; `(±1, 0)` nghiêng người ló cạnh `CoverType.HIGH` theo `_strafe_offset`), tự thu về khi nạp đạn hoặc suppression > `0.65`.
- Flank: `flank_lean` nghiêng thân khi `State.FLANKING` + xoay đầu (`flank_head_yaw_deg` tối đa `±40°`) liếc về phía địch.
- Băng bó đầy đủ: `Bandage_Enter` (`0.45s`) → `Bandage` (loop) → `Bandage_Exit` (`0.45s`) trong `BandageState`, đồng bộ đeo/tháo súng trên sling `UpperChest` không còn ẩn súng.
- Bò: thêm `Rifle_Aim_Crawl` trong [`build_unit_animations.py`](../scripts/blender/build_unit_animations.py) (`CrawlAimMix`), làm mượt xoay khi bò (`turn_rate = 6.0`).
- **Hoàn thành khi:** quan sát một trận 5v5 không thấy "teleport" tư thế khi vào/ra cover; băng bó không còn ẩn súng. [Đã đạt]

### Phase 5 — Tối ưu, tự động hóa, đánh bóng [Đã xong]
- Animation LOD: [`BotAnimator.set_lod_distance()`](../scripts/ai/bot_animator.gd) theo khoảng cách tới camera (`lod_mid_dist = 24m` cập nhật 1/2 khung, `lod_far_dist = 34m` cập nhật 1/4 khung và tắt `UpperBodyModifier` IK/additive); đo thực tế 10 unit bằng `--disable-vsync`: FPS tăng từ `681–798 FPS` lên `1013–1401 FPS` (frame time giảm từ `1.25–1.47 ms` xuống `0.71–0.99 ms`).
- Cấu hình blend dạng Resource ([`animation_tuning.gd`](../scripts/ai/animation_tuning.gd) + [`animation_tuning.tres`](../assets/animations/animation_tuning.tres)): gom toàn bộ `clip_speed`, `transition_tuning`, `weapon_profiles`, ngưỡng tốc độ, hệ số `UpperBodyModifier` và ngưỡng LOD để chỉnh trong Inspector không cần sửa code.
- Audit `AnimationTree.callback_mode_process` & `Engine.time_scale` / pause: chuyển `callback_mode_process` sang `ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS` ở LOD 0 (khớp `_physics_process` & `AnimMetrics`) và `MANUAL` + `_tree.advance(dt)` ở LOD 1/2; xác minh chuyển động bình thường ở `0.25x` / `2.0x` và đóng băng hoàn toàn (`pause_drift = 0.000000`) khi `paused = true` hoặc `Engine.time_scale = 0.0`.
- Chuỗi test tự động ([`test_anim_suite.gd`](../tools/test_anim_suite.gd)): chạy ma trận stance × thương tích × hành động (10 tổ hợp locomotion/crouch/crawl/limp/arm/bandage/reload/reactions/disarm), 5 kiểu chết, Victory/Defeat và audit Tuning/LOD/TimeScale/Pause — thoát mã `1` nếu vượt ngưỡng, hiện `0 failure(s)`.
- Ghi chỉ số animation vào `MatchLogger` ([`match_logger.gd`](../scripts/core/match_logger.gd)): bổ sung cột `avg_foot_slip_mps, max_pose_jump_deg_s, avg_state_changes_per_s` vào `summary.csv` (kèm tự nâng cấp header CSV cũ) bên cạnh JSON `summary.animation`.
- Animation kết thúc trận: bổ sung trạng thái `Victory` (`Celebration`, đeo súng ngực rồi quay về `Locomotion`) và `Defeat` (`Idle_Tired`) trong `BaseState`, kích hoạt qua `SquadBot.set_match_outcome()` từ `BattleManager` / `DemoManager`.
- **Hoàn thành khi:** tất cả test tự động đạt; FPS với 10 unit không thấp hơn baseline. [Đã đạt]

### Phase 6 — Mở rộng nội dung [Đã xong]
- Soldier + SMG: bổ sung profile `"soldier:smg"` và `"soldier:ar"` trong [`animation_tuning.gd`](../scripts/ai/animation_tuning.gd) (`hand_pos`, `foregrip_local`, `sling_pos`/`sling_rot_deg`), truyền `unit_kind` từ [`squad_bot.gd`](../scripts/ai/squad_bot.gd) qua `BotAnimator.bind()`, và trộn [`Rifle_Aim_SMG`](../scripts/blender/build_unit_animations.py) (`SmgAimMix`) để tay Soldier gập khuỷu tự nhiên theo sải tay dài hơn SWAT.
- Mở rộng [`build_unit_animations.py`](../scripts/blender/build_unit_animations.py) lên **17 clip**: thêm `Rifle_Aim_SMG`, `Rifle_Sprint` (`SprintAimMix` hạ súng ngang ngực khi chạy nước rút), `Rifle_Peek_L` / `Rifle_Peek_R` (`PeekSpace` + `PeekMix`), đồng thời nối `Crawl_Exit` (`ActionState`) và mở rộng `render_previews()` + bộ regression `GOLDEN_SHOTS` trong [`anim_lab.gd`](../tools/anim_lab.gd) (23 bộ × 3 góc = 69 ảnh kiểm tra Soldier+SMG, Sprint, Peek, Crawl Aim, Victory).
- Biến thể ngẫu nhiên giảm lặp: `LookAroundMix` trộn định kỳ `Idle_LookAround` theo cooldown ngẫu nhiên từng unit khi đứng yên bình tĩnh, kết hợp dao động nhịp thở ngẫu nhiên (`breathe_rate`, `breathe_phase`) trong [`UpperBodyModifier`](../scripts/ai/upper_body_modifier.gd).
- Ghi chú về curl ngón tay: giữ nguyên trạng thái đã khóa ở mục 1 & `ANIM_CATALOG.md` (cả `swat.glb` và `soldier.glb` không có xương ngón tay `DEF-f_*`/`DEF-thumb*` sau retarget nên không thể curl bằng xương mà không sửa rig nguồn).
- **Hoàn thành khi:** Soldier + SMG ngắm/đeo sling đúng tỷ lệ, clip mới mở rộng qua validator/golden regression và test suite `0 failure`. [Đã đạt]

## 4. Thứ tự và phụ thuộc
`0 → 1 → 2` là chuỗi chính; `3` và `4` phụ thuộc `1` và `2` (cần locomotion và lớp thân trên ổn định); `5` chạy xuyên suốt sau Phase 1; `6` cuối cùng.
Có thể song song: vẽ clip Blender cho Phase 3/4 trong lúc code Phase 1/2.

## 5. Công sức [Ước tính, chưa đo]
| Phase | Ước tính |
|---|---|
| 0 | 1–2 ngày |
| 1 | 2–4 ngày |
| 2 | 3–5 ngày |
| 3 | 4–6 ngày |
| 4 | 3–5 ngày |
| 5 | 2–3 ngày |
| 6 | theo nhu cầu |

## 6. Quyết định đã chốt (từ người dùng)
1. **Ragdoll:** không dùng. Giữ animation chết có hướng theo nguyên nhân (đầu/ngực/bụng/đang bò). Lý do: xác văng xuyên cover, tốn CPU với 10+ unit, khó test ảnh.
2. **Thứ tự:** Phase 0 rút gọn (lab + validator) → Phase 1. Trước đó làm 3 quick win (xem mục 7).
3. **Camera:** giữ camera chiến thuật trên cao → bỏ curl ngón tay khỏi Phase 2 (dời sang Phase 6). Dồn sức vào silhouette lớn: nghiêng thân khi chạy/bò, khập khiễng rõ, giật vai theo hướng đạn, peek ở cover.

## 7. Tiến độ
| Mục | Trạng thái |
|---|---|
| Quick win 1: tên `Bandage`, thôi ẩn súng khi băng bó (đeo súng lên ngực, chuyển mượt 0.22s; fix không hút lại súng khi `disarmed`) | Xong, đã xem ảnh trong lab; chưa xem trong trận |
| Quick win 2: trúng đạn (`Hit_*`) không kéo `UpperBlend` về 0, chỉ còn 0.35; Dodge/Crawl_Enter vẫn kéo về 0 | Xong, chưa xem trong trận |
| Quick win 3: `reload` scale theo `reload_duration`; locomotion scale theo vận tốc | Xong. Hằng số `CLIP_SPEED` của jog/sprint là ước lượng, **chưa đo chắc** (xem ghi chú) |
| Phase 0 đầy đủ: `scenes/anim_lab.tscn`, `anim_metrics.gd` + `MatchLogger`, `anim_metrics_report.gd`, `validate_anims.gd` (tree + timer), `ANIM_CATALOG.md`, bộ ảnh golden | Xong (`validate_anims` 0 lỗi; baseline CSV + ảnh golden đã tạo) |
| Phase 1: `BlendSpace2D` (Stand/Crouch/Crawl), `LocoScale`, hysteresis, `Turn90_*_InPlace`, `Limp_Walk`, `TRANSITION_TUNING`, fix `-> End` cho `ActionState`/`TurnState` | Xong (`validate_anims` 45 clips, 0 lỗi; xem số liệu so sánh bên dưới) |
| Phase 2: `UpperBodyModifier` (Foregrip IK + additive recoil), `WEAPON_PROFILES` (`ar`/`smg`), `AimSpace` 2D, `Rifle_Reload_Crouch`, `InjuredAimMix` | Xong (`validate_anims` 50 clips, 0 lỗi; đã kiểm ảnh 3 góc AR/SMG/Đứng/Ngồi/Bò/Ngắm lên) |
| Phase 3: Additive hit & suppress duck, `Stumble_Leg`, `Stun_Helmet`, `Disarm_Drop`/`Disarm_Idle`, Dodge 2.0x (`0.65s`), 5 biến thể Death có hướng | Xong (`validate_anims` 54 clips, 0 lỗi; mọi tỉ lệ timer `1.00x`; `Combat_ShootHitDodge` JumpMax giảm 45%) |
| Phase 4: `Crouch_Enter/Exit` cover, Peek (`LOW`/`HIGH`), Flank lean + head look, `Bandage_Enter/Exit` + sling, `Rifle_Aim_Crawl` | Xong (`validate_anims` 59 clips, 0 lỗi; chạy 5v5 urban `15s` không lỗi, `avg_state_changes_per_s = 0.03`) |
| Phase 5: `AnimationTuning.tres`, Animation LOD, audit `PHYSICS`/`MANUAL` + `time_scale`/pause, `test_anim_suite.gd`, CSV anim metrics, `Victory`/`Defeat` | Xong (`validate_anims` 60 clips, 0 lỗi; `test_anim_suite` 0 thất bại; 10-unit FPS `798 → 1401`) |
| Phase 6: Soldier+SMG grip/pose (`Rifle_Aim_SMG`), `Rifle_Sprint`, `Rifle_Peek_L/R`, `Crawl_Exit`, `Idle_LookAround` + breathing, 69 golden previews | Xong (`validate_anims` 65 clips, 0 lỗi; `test_anim_suite` 0 thất bại; đã kiểm ảnh Soldier+SMG / Sprint / Peek / Victory) |

**So sánh Phase 1 vs Baseline Phase 0 (`anim_metrics_report.gd`):**
- `Jog_Fwd`: SlipAvg `3.117 → 1.431 m/s` (-54%), JumpMax `1113.2 → 726.0 deg/s` (-35%), JerkRMS `4435.9 → 1941.6 deg/s²` (-56%).
- `Jog_Bwd`: SlipAvg `2.152 → 1.396 m/s` (-35%); `Sprint`: SlipAvg `3.733 → 2.638 m/s` (-29%), JumpMax `1626.4 → 1208.0 deg/s`.
- `Sweep_8Way_Jog`: SlipAvg `3.524 → 3.225 m/s`, SlipMax `7.586 → 6.681 m/s`, JumpMax `1022.7 → 695.2 deg/s` (-32%), `Switch/s` `2.00 → 0.00`.
- `StartStop_Hysteresis`: SlipAvg `0.011 m/s`, `Switch/s = 0.00`; `Injured_Limp_Blend`: SlipAvg `0.984 m/s`, JumpMax `398.5 deg/s`.
- `Combat_ShootHitDodge`: JumpMax `2913.6 → 1741.2 deg/s` (-40%) sau khi bổ sung transition `-> End` cho `ActionState`.

**Phát hiện từ validator & baseline:**
- Clip `Dodge_Left/Right` dài 1.30s trong khi timer né trong game là 0.65s → animation dài gấp đôi chuyển động (việc của Phase 3).
- `SPRINT_SPEED` đã hạ xuống `3.50 m/s` để Flanker (`3.85 m/s`) chạm được `Sprint`; đường chéo `Crawl` được nội suy mượt qua `CrawlLoco` `BlendSpace2D` (chưa cần vẽ thêm clip riêng).
