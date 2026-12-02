# Danh mục Animation (`ANIM_CATALOG.md`)

Tài liệu kiểm kê toàn bộ clip hiện có trong hai thư viện `.glb` (đã xác minh bằng script dump trực tiếp từ Godot 4.7.2) cùng quy ước đặt tên và trạng thái sử dụng trong [`scripts/ai/bot_animator.gd`](../scripts/ai/bot_animator.gd).

---

## 1. Quy ước đặt tên & Import

| Tiền tố / Hậu tố | Ý nghĩa | Ghi chú kỹ thuật |
|---|---|---|
| `Rifle_*` | Động tác chiến đấu súng trường (thân trên) | Vẽ bằng [`scripts/blender/build_unit_animations.py`](../scripts/blender/build_unit_animations.py) → `RifleAnimations.glb`, lọc xương qua `UPPER_BODY_BONES`. |
| `Pistol_*` | Động tác súng ngắn từ gói mocap | Có sẵn `Pistol_Aim_Up/Neutral/Down` làm tham chiếu Aim Offset (Phase 2). |
| `Hit_*` | Phản ứng trúng đạn | Gồm `Head`, `Chest`, `Stomach`, `Shoulder_L`, `Shoulder_R`. |
| `Death*` | Hoạt ảnh chết | Hiện có `Death01`, `Death02`. |
| `Crouch_*` / `Crawl_*` | Di chuyển & chuyển tư thế ngồi / bò | `*_Enter` / `*_Exit` là one-shot chuyển stance. |
| `_Loop` | Hậu tố loop khi xuất từ Blender | Godot tự cắt hậu tố `_Loop` khi import (ví dụ `Bandage_Loop` trong Blender thành `Bandage` trong `RifleAnimations.glb`). |
| `_RM` | Biến thể Root Motion từ gói mocap | Không dùng cho `CharacterBody3D` điều khiển vận tốc bằng code; dùng bản in-place tương ứng. |

**Lưu ý xương thiếu:** Cả `swat.glb` và `soldier.glb` (retarget qua `bonemap_quaternius.tres`) không có xương ngón tay (`DEF-f_*`, `DEF-thumb*`) và xương ngón chân (`LeftToes`, `RightToes`).

---

## 2. Thư viện vẽ trong Blender (`assets/animations/RifleAnimations.glb` — 17 clips)

Tất cả đều 30 fps, key 12 xương thân trên (`Torso`→`Chest` tới `Hand.L/R`, 14 track sau retarget).

| Tên trong Godot | Tên trong Blender | Độ dài | Loop | Trạng thái dùng |
|---|---|---|---|---|
| `Rifle_Aim` | `Rifle_Aim` | 2.000s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`AimSpace` tâm) |
| `Rifle_Aim_SMG` | `Rifle_Aim_SMG` | 2.000s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`SmgAimMix` cho `soldier` / `smg`) |
| `Rifle_Aim_Up` | `Rifle_Aim_Up` | 0.200s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`AimSpace` +Y) |
| `Rifle_Aim_Down` | `Rifle_Aim_Down` | 0.200s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`AimSpace` -Y) |
| `Rifle_Aim_Left` | `Rifle_Aim_Left` | 0.200s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`AimSpace` -X) |
| `Rifle_Aim_Right` | `Rifle_Aim_Right` | 0.200s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`AimSpace` +X) |
| `Rifle_Aim_Crawl` | `Rifle_Aim_Crawl` | 0.200s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`CrawlAimMix` khi bò ngắm) |
| `Rifle_Sprint` | `Rifle_Sprint` | 0.667s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`SprintAimMix` ôm súng khi chạy nhanh) |
| `Rifle_Peek_L` | `Rifle_Peek_L` | 0.200s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`PeekSpace` nghiêng ló trái) |
| `Rifle_Peek_R` | `Rifle_Peek_R` | 0.200s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`PeekSpace` nghiêng ló phải) |
| `Rifle_Aim_Injured` | `Rifle_Aim_Injured` | 2.000s | Có (`LOOP_LINEAR` đặt bằng code) | Đang dùng (`InjuredAimMix`) |
| `Rifle_Shoot` | `Rifle_Shoot` | 0.300s | Không | Đang dùng (`UpperShoot` + additive recoil) |
| `Rifle_Reload` | `Rifle_Reload` | 1.733s | Không | Đang dùng (`ReloadStandAnim`, scale theo `reload_total`) |
| `Rifle_Reload_Crouch` | `Rifle_Reload_Crouch` | 1.733s | Không | Đang dùng (`ReloadCrouchAnim` qua `ReloadStanceMix`) |
| `Bandage_Enter` | `Bandage_Enter` | 0.467s | Không | Đang dùng (`BandageState` vào băng bó) |
| `Bandage` | `Bandage_Loop` | 1.400s | Có (`loop=1` khi import) | Đang dùng (`BandageState` loop) |
| `Bandage_Exit` | `Bandage_Exit` | 0.467s | Không | Đang dùng (`BandageState` nhấc súng lại) |

---

## 3. Thư viện Mocap (`assets/animations/AnimationLibrary_Godot.glb` — 127 clips)

Retarget từ Rig sang `SkeletonProfileHumanoid` qua `bonemap_animlib.tres` (54 track/clip).

### 3.1. Stand Idle & Locomotion (Đứng)
| Clip | Độ dài | Loop | Đang dùng | Ghi chú cho Phase sau |
|---|---|---|---|---|
| `Idle` | 2.500s | Có | Có | Base Idle |
| `Idle_LookAround` | 4.600s | Có | Có (`LookAroundMix`) | Trộn ngẫu nhiên theo cooldown khi đứng yên |
| `Idle_Tired` | 2.300s | Có | Có | Khi `bleeding` hoặc `limping` |
| `Walk` | 1.333s | Có | Có | `CLIP_SPEED ≈ 1.17 m/s` |
| `Limp_Walk` *(dẫn xuất)* | 1.333s | Có | Có (`LimpMix`) | Dẫn xuất từ `Walk` khi tải thư viện (`leg_hits`/`bleeding`) |
| `Walk_Formal` | 1.333s | Có | Không | — |
| `Jog_Fwd` | 0.933s | Có | Có (`StandLoco`) | Bộ 8 hướng đã nối vào `StandLoco` `BlendSpace2D` |
| `Jog_Fwd_L`, `Jog_Fwd_R` | 0.933s | Có | Có (`StandLoco`) | Đường chéo tiến |
| `Jog_Bwd` | 0.933s | Có | Có (`StandLoco`) | — |
| `Jog_Bwd_L`, `Jog_Bwd_R` | 0.933s | Có | Có (`StandLoco`) | Đường chéo lùi |
| `Jog_Left`, `Jog_Right` | 0.933s | Có | Có (`StandLoco`) | — |
| `Jog_Fwd_LeanL`, `Jog_Fwd_LeanR` | 0.933s | Có | **Chưa** | Có thể dùng cho Flank (Phase 4) |
| `Sprint` | 0.667s | Có | Có (`StandLoco`) | `SPRINT_SPEED = 3.50 m/s` (Flanker `3.85 m/s` vào Sprint) |
| `Sprint_Enter` | 0.867s | Không | **Chưa** | Chuyển vào Sprint |
| `Sprint_Exit` | 1.667s | Không | **Chưa** | Phanh dừng sau Sprint |
| `Turn90_L`, `Turn90_R` | 2.000s | Không | Có (`*_InPlace`) | Dẫn xuất `Turn90_L_InPlace` / `Turn90_R_InPlace` gỡ yaw `Hips` |

### 3.2. Crouch (Ngồi)
| Clip | Độ dài | Loop | Đang dùng | Ghi chú cho Phase sau |
|---|---|---|---|---|
| `Crouch_Idle` | 2.933s | Có | Có (`CrouchLoco`) | — |
| `Crouch_Fwd`, `Crouch_Bwd`, `Crouch_Left`, `Crouch_Right` | 2.000s | Có | Có (`CrouchLoco`) | — |
| `Crouch_Fwd_L`, `Crouch_Fwd_R`, `Crouch_Bwd_L`, `Crouch_Bwd_R` | 2.000s | Có | Có (`CrouchLoco`) | Đủ cả 8 hướng trong `CrouchLoco` `BlendSpace2D` |
| `Crouch_Enter`, `Crouch_Exit` | 0.833s | Không | Có (`ActionState 2.0x`) | Vào/ra cover (giữ ngắm thân trên) |

### 3.3. Crawl (Bò)
| Clip | Độ dài | Loop | Đang dùng | Ghi chú cho Phase sau |
|---|---|---|---|---|
| `Crawl_Idle` | 2.333s | Có | Có | — |
| `Crawl_Fwd` | 2.167s | Có | Có | — |
| `Crawl_Bwd` | 2.500s | Có | Có | — |
| `Crawl_Left`, `Crawl_Right` | 1.267s | Có | Có | **Thiếu 4 hướng chéo** (`Crawl_Fwd_L/R`, `Bwd_L/R`) |
| `Crawl_Enter` | 2.133s | Không | Có | OneShot khi gãy chân ngã bò |
| `Crawl_Exit` | 2.000s | Không | Có (`ActionState 1.8x`) | Đứng dậy khi thoát bò |

### 3.4. Combat Reactions, Dodge, Death & Pistol
| Clip | Độ dài | Loop | Đang dùng | Ghi chú |
|---|---|---|---|---|
| `Hit_Chest` | 0.333s | Không | Có | — |
| `Hit_Head` | 0.433s | Không | Có | — |
| `Hit_Shoulder_L` | 0.533s | Không | Có | — |
| `Hit_Shoulder_R` | 0.500s | Không | Có | — |
| `Hit_Stomach` | 0.667s | Không | Có | — |
| `Stumble_Leg` *(dẫn xuất)* | 0.650s | Không | Có (`ActionState`) | Khớp `stumble_timer = 0.65s` |
| `Stun_Helmet` *(dẫn xuất)* | 1.200s | Không | Có (`ActionState`) | Khớp `stun_timer = 1.20s` |
| `Disarm_Drop` *(dẫn xuất)* | 0.550s | Không | Có (`ActionState`) | Rơi súng (`disarmed`) |
| `Disarm_Idle` *(dẫn xuất)* | 2.300s | Có | Có (`DisarmMix`) | Tư thế phòng thủ ôm tay khi mất súng |
| `Crouch_Idle` + lớp `hands_up` *(thủ tục)* | — | Có | Có (`SurrenderMix`) | Đầu hàng: quỳ, thả súng trước, sau 0.6 s giơ hai tay (UpperBodyModifier) |
| `Dodge_Left`, `Dodge_Right` | 1.300s | Không | Có (`ActionScale 2.0x`) | Phát `2.0x` khớp `_dodge_timer` (`0.65s`) |
| `Dodge_Left_RM`, `Dodge_Right_RM` | 1.300s | Không | Không | Bản Root Motion |
| `Roll`, `Roll_RM` | 1.467s | Không | Không | — |
| `Death01`, `Death02` | 2.400s / 2.467s | Không | Có | Fallback Death |
| `Death_Head` *(dẫn xuất)* | 1.150s | Không | Có (`BaseState`) | Headshot gục nhanh |
| `Death_Chest` *(dẫn xuất)* | 2.400s | Không | Có (`BaseState`) | Trúng ngực |
| `Death_Abdomen` *(dẫn xuất)* | 2.200s | Không | Có (`BaseState`) | Ôm bụng ngã |
| `Death_Bleedout` *(dẫn xuất)* | 3.200s | Không | Có (`BaseState`) | Mất máu gục chậm |
| `Death_Crawl` *(dẫn xuất)* | 0.950s | Không | Có (`BaseState`) | Chết nằm sấp khi đang bò |
| `Pistol_Aim_Up`, `Pistol_Aim_Neutral`, `Pistol_Aim_Down` | 0.167s | Không | `Neutral` (preload) | Có thể lấy làm mẫu aim pitch |
| `Pistol_Idle`, `Pistol_Reload`, `Pistol_Shoot` | 1.667s / 1.667s / 0.633s | Có / Không / Không | Preload loop/oneshot | Không dùng cho rifle |
| `Celebration` | 4.000s | Không | Có (`BaseState/Victory`) | Thắng trận, sau đó tự về `Locomotion` (`SWITCH_MODE_AT_END`) |

### 3.5. Các clip môi trường / hành động khác (không dùng trong combat hiện tại)
`A_Tpose`, `BackFlip`, `Climb_Enter/Exit/Idle/Up/Down/Left/Right(+_RM)`, `ClimbLedge(+_RM)`, `Counter_*`, `Crying`, `Dance`, `Drink`, `Driving`, `Fixing_Kneeling`, `GroundSit_*`, `Idle_Paper/Rock/Scissors/Talking/Torch`, `Interact`, `Jump/Jump_Start/Jump_Land`, `Kick`, `PickUp_Kneeling/Table`, `Punch_*`, `Push*`, `Sitting_*`, `Spell_*`, `Swim_*`, `Sword_*`.

---

## 4. Khoảng trống cần bổ sung ở Phase 1–4
* **Phase 1:** Bộ chạy/đi khập khiễng khi `leg_hits` / `abdomen_injured`; đồng bộ `CLIP_SPEED` cho Jog/Sprint; cân nhắc thêm hoặc nội suy 4 hướng chéo cho `Crawl` trong `BlendSpace2D`.
* **Phase 2:** Đã bổ sung `Rifle_Aim_Up/Down/Left/Right`, `Rifle_Reload_Crouch`; còn lại `Rifle_Aim_Crawl` (nếu cho bắn khi đang bò) ở Phase 4.
* **Phase 3:** Hit reaction trái/phải/trước/sau dạng additive, clip `Stun` (choáng mũ), `Stumble` → `Fall`, `Disarm`, biến thể `Death` theo nguyên nhân (đầu / ngực-bụng / mất máu / đang bò).
* **Phase 4:** `Peek_Left/Right/Top`, `Bandage_Enter` / `Bandage_Exit`.
