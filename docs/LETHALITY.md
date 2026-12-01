# LETHALITY - Phase 2a (giáp & hồ sơ bất đối xứng)

Công cụ: `tools/lethality_report.gd` (headless, `--fixed-fps 60`, game-time = tick vật lý / 60, seed cố định `1000 + round`).
Lệnh: `Godot --headless --path . --fixed-fps 60 --script res://tools/lethality_report.gd -- --rounds=12 --cap=240 --profiles=0|1 [--mode=raid|5v5]`
- BEFORE = `--profiles=0` (hành vi trước 2a: giáp theo vai trò, mũ +0.10 cho SWAT, HQ có SUPPORT, ngưỡng tấm 0.50, coverage 100%).
- AFTER = `--profiles=1` (SWAT `swat*`, địch theo `profile` của EnemyCamp; HQ chỉ veteran là SUPPORT).
- "Hits-to-death" = mọi phát trúng bot nhận được (kể cả tấm giáp chặn, mũ sượt) trước khi chết, trung bình trên bot đã chết.
- Camp raid dùng AI hiện có, **chưa có AI chiến dịch**: SWAT lao vào trại và bị xóa sổ trong cả hai điều kiện (12/12 và 11/12 + 1 timeout), nên cột "win" không có ý nghĩa cân bằng; chỉ số tử vong mới là thước đo.
- Mẫu nhỏ (12 trận, 96 SWAT, 48-100 địch chết), có nhiễu ngẫu nhiên (physics/thread không tái lập tuyệt đối).

## Camp Raid l3 Garrison, 12 trận, cap 240 s

| | BEFORE (profiles off) | AFTER (profiles on) |
|---|---|---|
| Kết cục | swat_win 0, enemy_win 12, timeout 0 | swat_win 0, enemy_win 11, timeout 1 |
| Thời lượng TB | 54.0 s | 84.8 s |
| Địch bị hạ TB | 8% | 17% |
| **Tỉ lệ hits-to-death SWAT / địch** | **1.60x** | **1.96x** (tham chiếu 1.8-2.5x) |

### SWAT

| | BEFORE | AFTER |
|---|---|---|
| Bot / chết | 96 / 96 | 96 / 95 |
| Tổng phát trúng nhận | 779 | 1030 |
| Theo bộ phận (HEAD / TORSO / ABD / ARM_R / ARM_L / LEG) | 68 / 178 / 116 / 62 / 88 / 267 | 67 / 215 / 150 / 88 / 118 / 392 |
| Tấm giáp: chặn / lọt khe (coverage) / xuyên (pen) | 44 / 0 / 5 (chặn 90%) | 116 / 46 / 5 (chặn 69% trên 167 phát ngực có giáp) |
| Mũ sượt (stun) | 22 | 23 |
| Nguyên nhân chết | HEAD 46, CHEST 27, ABDOMEN 20, BLEEDOUT 3 | HEAD 44, CHEST 16, ABDOMEN 29, BLEEDOUT 6 |
| Hits-to-death TB | 8.11 | 10.78 |
| Sống TB (bot đã chết) | 35.3 s | 45.6 s |

### Địch (50 bot/trận, 600 bot)

| | BEFORE | AFTER |
|---|---|---|
| Bot / chết | 600 / 48 | 600 / 100 |
| Tổng phát trúng nhận | 496 | 833 |
| Theo bộ phận (HEAD / TORSO / ABD / ARM_R / ARM_L / LEG) | 24 / 90 / 57 / 48 / 42 / 235 | 51 / 167 / 141 / 70 / 108 / 296 |
| Tấm giáp: chặn / lọt khe / xuyên | 0 / 0 / 0 | 12 / 3 / 1 (chặn 75% trên 16 phát; chỉ veteran/officer có tấm) |
| Mũ sượt | 1 | 6 |
| Nguyên nhân chết | HEAD 23, BLEEDOUT 16, CHEST 5, ABDOMEN 4 | HEAD 45, BLEEDOUT 24, CHEST 19, ABDOMEN 12 |
| Hits-to-death TB | 5.06 | 5.49 |
| Sống TB (bot đã chết) | 27.5 s | 35.5 s |

Nhận xét: tấm giáp SWAT chặn ~70% phát ngực (đúng `plate_coverage` 0.70 nhờ DMR 0.60 < rating 0.70), phần còn lại lọt khe thành chấn thương ngực. Chỉ 5 phát xuyên (AP của sĩ quan / tương đương) ở cả hai điều kiện. Địch conscript/guard không có tấm nên phát ngực đầu tiên luôn gây chảy máu. Vì SWAT bị xóa sổ trong mọi trận và số địch chết nhỏ, tỉ lệ 1.96x có sai số đáng kể; Phase 5 cần hiệu chỉnh lại khi có AI chiến dịch.

## 5v5 (`main.tscn`), 10 trận, cap 150 s (mode `5v5`: AFTER = SWAT profiles vs `guard`)

| | BEFORE | AFTER |
|---|---|---|
| Kết cục (alpha / bravo / timeout) | 6 / 4 / 0 | 8 / 1 / 1 |
| Hits-to-death alpha (SWAT) | 7.08 | 5.69 |
| Hits-to-death bravo | 6.36 | 5.49 |
| Tấm giáp alpha chặn / lọt khe / xuyên | 20 / 0 / 6 | 32 / 11 / 0 |
| Tấm giáp bravo | 23 / 0 / 3 | không có (guard) |

Ghi chú: ở 5v5 AFTER chỉ là thử nghiệm bất đối xứng (guard = không giáp); tỉ lệ hits-to-death bị lệch vì số bot chết khác nhau giữa hai đội. Chế độ mặc định của `main.tscn` vẫn là `armor_profile == ""` (không đổi).
