# Nhật ký tuning SWAT (Phase 9)

Mỗi thay đổi (code hoặc doctrine) đi theo quy trình P9.2 trong `PLAN.md`: giả thuyết, sửa, eval cùng seed (ghép cặp), so sánh, giữ hoặc bỏ.

**Quy tắc quyết định** (`tools/analysis/compare_evals.py`, bootstrap 95% CI, 10 000 lần, RNG cố định):
- Giữ khi cận dưới CI của Δfitness > 0, hoặc cận trên CI của ΔKIA < 0 mà Δwin trung bình >= 0.
- Ngược lại: bỏ, hoặc ghi "không kết luận" và chạy lại với 60 seed.
- Chỉ dựa vào fitness / KIA / win cho quyết định. Các metric chẩn đoán (approach_*, exposed_time, room_fail, elev_kills) dùng để giải thích, không dùng để quyết định (A/A test cho thấy 1/9 metric báo khác biệt giả).

**Bộ seed** (không chồng chéo): train 5000-5999, dev 2000-2059 (60 seed mặc định, 30 seed đầu để thử nhanh), held-out 3000-3099 (chỉ dùng ở M3).

**Nhiễu nền** (A/A, cùng code, cùng 30 seed, 2026-12-02): sim không cho kết quả giống nhau khi chạy lại cùng seed, nên ghép cặp giảm nhiễu ít.
Với 30 seed, độ rộng nửa CI ≈ ±38 fitness, ±1.1 KIA, ±0.18 win. Thay đổi nhỏ hơn mức đó không phát hiện được ở 30 seed.

File eval mới lưu ở `training/evals/<yyyymmdd>_<tag>.json` (tham số `--tag=`); file cũ trong `training/` giữ nguyên.

| Ngày | Thay đổi | File eval | Kết quả (Δ ± CI) | Quyết định |
|---|---|---|---|---|
| 2026-12-02 | P9.0 baseline sau Phase 7 (20 seed 2000–2019) | `training/eval20_p7_baseline.json` | win 5%, KIA 6.65, fitness −170.1 | mốc tham chiếu |
| 2026-12-02 | Bước A (chỉ đo, không đổi hành vi) — dev baseline lần A (30 seed 2000–2029) | `training/evals/20261202_dev_baseline_A.json` | win 13.3%, KIA 6.63, fitness −158.7, rooms 1.27, elev_kills 3.2, approach 27.2 m / 12.7 s | mốc dev chính thức |
| 2026-12-02 | A/A: cùng code, chạy lại 30 seed | `training/evals/20261202_dev_baseline_B.json` | B−A: fitness +13.9 [−24.7, +51.4], KIA −0.87 [−1.93, +0.20], win 0 [−0.20, +0.17] | INCONCLUSIVE (đúng kỳ vọng); dùng để đo nhiễu nền |
| 2026-12-02 | Dev baseline 60 seed (2000–2059), code `16bf6e7` | `training/evals/20261202_dev60_baseline.json` | win 3.3%, KIA 6.90, fitness −176.3, rooms 1.02, approach 29.3 m | mốc dev 60 seed |
| 2026-12-02 | B1: staging point có cover gần cửa trước drill (spec P9.4) | `training/evals/20261202_dev60_b1.json` | fitness −0.5 [−10.2, +8.4], KIA −0.28 [−0.68, +0.15], win −0.03, **rooms −0.55 [−0.92, −0.20]**; KIA APPROACH −2.43 nhưng KIA BOUNDING_in +2.15 | **BỎ** (code lưu ở branch `experiment/b1-staging`) |
| 2026-12-02 | B1 + hybrid: bắt đầu drill khi cách cửa ≤ 20 m | `training/evals/20261202_dev60_b1_hybrid20.json` | fitness +6.5 [−4.7, +18.2], KIA −0.43 [−0.92, +0.03], win 0, rooms −0.32 [−0.68, +0.05]; KIA APPROACH −2.03, BOUNDING_in +1.98 | **BỎ** (không kết luận, số chết chỉ chuyển chỗ) |

| 2026-12-02 | B7: SECURE (giữ cover, đấu súng tới khi yên, max 25 s) lúc vào CLEAR và sau mỗi phòng | `training/evals/20261202_dev60_b7.json` | fitness +4.3 [−7.0, +14.8], **KIA −0.50 [−0.92, −0.07]**, win −0.017, rooms −0.32, thời gian +24 s; 1.7/2.2 SECURE kết thúc do timeout | chưa đạt (win giảm 1 trận) → chỉnh thành B7b |
| 2026-12-02 | **B7b**: B7 + `SECURE_MAX` 12 s + quiet = không ai đang thấy địch và không bị bắn trong 1 s | `training/evals/20261202_dev60_b7b.json` | **fitness +24.6 [+5.8, +44.6]**, **KIA −0.83 [−1.43, −0.23]**, win 3.3% → 11.7% [−1.7, +18.3], rooms +0.02, thời gian +15 s | **GIỮ** (mốc mới cho các bước sau) |
| 2026-12-02 | E1 (phía địch): bỏ intel toàn trại; chỉ HQ/tháp/sĩ quan nhận vị trí SWAT **đã thấy** (snapshot), sai số 3 m + 1 m/s tuổi, tối đa 12 m, hết hạn 15 s | `training/evals/20261202_dev60_radio_net.json` | so B7b: **fitness −18.8 [−36.0, −2.5]**, KIA +0.43 [−0.08, +0.95], win 11.7% → 3.3% [−16.7, 0], **rooms −0.45 [−0.80, −0.12]**, enemy_killed 21.5 → 20.1 | **GIỮ** (thay đổi phía địch, không áp quy tắc tuning SWAT) → **mốc dev mới** cho các bước sau, thay B7b |
| 2026-12-02 | E2 (phía địch): bắn mù — lính bị ghìm sau cover (conscript 0.6 loạt/s, guard 0.3) giơ súng qua/quanh cover bắn 0.8–1.6 s về vị trí SWAT thấy trong 6 s, tản thêm 0.12 rad | `training/evals/20261202_dev60_blind_fire.json` | so radio_net: fitness +5.2 [−9.1, +19.6], KIA −0.25 [−0.75, +0.23], win 0 [−6.7, +6.7], rooms +0.57 [+0.20, +0.93] (chẩn đoán) | **GIỮ** (thay đổi phía địch, không làm SWAT kém đi) → **mốc dev mới** |
| 2026-12-02 | Thêm metric tỉ lệ trúng (`swat_shots/hits`, `*_ge30`, `enemy_shots/hits`), không đổi hành vi — chạy lại mốc với code mới | `training/evals/20261202_dev60_g1_off.json` | so blind_fire: fitness −6.2 [−21.1, +7.8], KIA +0.32 [−0.23, +0.85] (nhiễu); SWAT trúng 11.9% (≥ 30 m: 11.3%, 92% phát bắn ở ≥ 30 m), địch 2.9% | mốc cùng code cho G1/S1 |
| 2026-12-02 | G1: SWAT bắn đón đầu mục tiêu di chuyển (k 0.7–1.1 mỗi loạt, tối đa 6 m) | `training/evals/20261202_dev60_g1_lead.json` | so g1_off: fitness −1.9 [−11.7, +7.2], KIA −0.03 [−0.48, +0.42]; **tỉ lệ trúng 11.9% → 10.7%** (≥ 30 m 11.3% → 9.9%) | **BỎ** (không tăng tỉ lệ trúng; code đã gỡ) |
| 2026-12-02 | **S1** (quyết định thiết kế: SWAT luyện tập hằng ngày): profile `swat` `spread_mult` 0.80 → 0.55, `recoil_ctrl` 0.6 (nhân vào độ nở theo viên trong loạt) | `training/evals/20261202_dev60_s1_skill.json` | so g1_off: **fitness +18.2 [+1.2, +35.8]**, **KIA −0.70 [−1.32, −0.10]**, win 3.3% → 6.7% [−5.0, +11.7], rooms ≈ 0; tỉ lệ trúng 11.9% → 13.2% (≥ 30 m 11.3% → 12.4%), địch bắn ít hơn 10%. So blind_fire: fitness +12.0 [−5.7, +30.7] (không kết luận) | **GIỮ** → mốc dev mới |
| 2026-12-02 | G2: SWAT bắn loạt ngắn theo cự ly khi có LOS (< 12 m loạt đầy; 12–30 m carbine 2 viên; ≥ 30 m 1 viên), nghỉ ngắn hơn sau loạt ngắn | `training/evals/20261202_dev60_g2_burst.json` | so s1_skill: fitness −13.7 [−29.8, +1.3], KIA +0.23 [−0.37, +0.82], **win 6.7% → 0% [−13.3, −1.7]**; tỉ lệ trúng 13.2% → 14.6% nhưng SWAT bắn −13%, tổng phát trúng 114 → 110, địch bắn +8% | **BỎ** (code đã gỡ) |
| 2026-12-02 | G3: SWAT đang di chuyển ngoài trống (không về cover, không sprint) dừng 0.9 s để bắn mục tiêu ≥ 15 m, giãn cách 1.6 s | `training/evals/20261202_dev60_g3_stopfire.json` | so s1_skill: fitness −8.6 [−27.3, +8.6], KIA +0.52 [−0.12, +1.15], win +1.7%, rooms +0.43 [0.00, +0.85]; tỉ lệ trúng 13.2% → 13.1% (không đổi), enemy_killed 21.4 → 23.8; KIA `APPROACH_in` +0.73, `BOUNDING_out` −0.42 | **BỎ** (code đã gỡ) |
| 2026-12-02 | B3a: gene `elev_priority` = 15 (SWAT cộng điểm cho địch **đang thấy** ở y > 2.5) | `training/evals/20261202_dev60_b3a_elevprio.json` | so s1_skill: **fitness −16.6 [−32.9, −2.0]**, **KIA +0.67 [+0.17, +1.22]**, win −1 trận; KIA do tháp −0.40, elev_kills 3.18 → 3.48, gate_success 0.63 → 0.78, vào CLEAR 88% → 97%; KIA `APPROACH_in` +0.52 | **BỎ** (gene giữ mặc định 0) |
| 2026-12-02 | B3b: gene `elev_suppress_time` = 12 (phase `ELEV_SUPPRESS` trong gate drill: chờ hạ tháp đang thấy, thoát khi yên 3 s) | `training/evals/20261202_dev60_b3b_elevhold.json` | so s1_skill: fitness −12.0 [−30.6, +5.8], KIA +0.58 [0.00, +1.22], win 0; kích hoạt 0.58 lần/trận, TB 10 s/lần (0.25 yên, 0.33 timeout); KIA do tháp −0.42, `BREACH/BOUNDING_out` −0.32, gate_success 0.63 → 0.83, vào CLEAR 98%; KIA `APPROACH_in` +0.55 | **BỎ** (gene giữ mặc định 0) |
| 2026-12-02 | A0: số đo đạn cuối trận (`swat/enemy_sidearm_end`, `_out_end`, `_primary_left`) + code A1/A2 với gene = 0 — chạy lại mốc | `training/evals/20261202_dev60_a0_base.json` | so s1_skill: fitness +0.6 [−22.2, +24.1] (A/A, không đổi); cuối trận mỗi trận TB 0.25 SWAT dùng súng ngắn, 0.13 SWAT hết sạch đạn, súng chính còn 29% (địch 82%) | mốc cùng code cho A1/A2 |
| 2026-12-02 | A1: chia đạn — gene `ammo_share_range` = 5 (bot còn < 1 băng, an toàn, xin 1 băng từ đồng đội ≤ 5 m cùng cỡ đạn còn ≥ 2 băng dự phòng) | `training/evals/20261202_dev60_a1_share.json` | so a0_base: fitness +12.5 [−6.0, +31.7], KIA +0.05, win 8.3% → 18.3% [0.0, +20.0]; **chỉ 2 lần chia đạn / 60 trận** → khác biệt là nhiễu, không phải do A1; SWAT hết sạch đạn 0.13 → 0.07 | **BỎ / không kết luận** (cơ chế gần như không kích hoạt; gene giữ 0) |
| 2026-12-02 | A2: lấy đạn từ đồng đội đã chết — gene `ammo_scav_range` = 15 | `training/evals/20261202_dev60_a2_scav.json` | so a0_base: fitness −6.3 [−26.7, +12.9], KIA +0.32 [−0.25, +0.90]; 2 lần lấy đạn + 1 lần hủy / 60 trận | **BỎ / không kết luận** (gene giữ 0) |

**Bài học B1:** đổi cách đi tới cửa (chạy hàng dọc ↔ bounding có cover) chỉ chuyển chỗ chết; kẻ bắn chính vẫn là địch dưới đất trong trại < 30 m. Hướng tiếp theo phải giảm **số địch đang bắn vào sân** (chế áp / dọn sân / overwatch giữa hai đội), không phải tối ưu đường đi.

**Bài học G1/S1:** 92% phát bắn của SWAT ở ≥ 30 m và tỉ lệ trúng chỉ ~12%; đón đầu không giúp (mục tiêu chủ yếu đứng sau cover). Giảm độ tản (kỹ năng) có tác dụng nhưng tỉ lệ trúng chỉ tăng ~11% tương đối, vì các khoản phạt cover / bị ghìm / loạt vẫn lớn.

**Bài học G2/G3:** khối lượng hỏa lực quan trọng hơn độ chính xác từng phát (G2: trúng/phát tăng nhưng tổng phát trúng giảm). Dừng lại bắn không tăng tỉ lệ trúng ([Inference] phần lớn phát bắn vốn đã ở tư thế đứng yên/trong cover) và làm đội đứng lâu hơn trong sân.

**Bài học B3:** cả hai cách đều đạt mục tiêu phụ (KIA do tháp −0.4, đánh cổng thành công nhiều hơn, gần như trận nào cũng vào được sân) nhưng tổng KIA **tăng**: đội vào sân nhiều hơn rồi chết ở `CLEAR/CLEARING:APPROACH_in`. Nút thắt hiện là **đi từ sân tới cửa phòng**, không phải tháp hay cổng. Gene `elev_priority`, `elev_suppress_time` giữ trong code (mặc định 0) để sweep/ES ở Bước C–D khi sân đã được xử lý.

**Bài học A0–A2:** trong trận 240 s, thiếu đạn chưa phải nút thắt: SWAT thường chết trước khi cạn đạn, và điều kiện "còn < 1 băng + đang an toàn" rất hiếm khi đúng (≈ 2 lần / 60 trận). Code và gene giữ (mặc định 0) cho trận dài hơn hoặc khi SWAT sống lâu hơn.
Lưu ý nhiễu: A1 win +10% mà chỉ có 2 lần chia đạn → biên độ dao động thuần nhiễu của win trên 60 seed có thể tới ~10%.

**D0 (2026-12-03, chỉ đo):** thêm `kia_ctx` key `x:<phase/ctx>|<where>_<elev>_<dist>_<seen>` (where: tgt = phòng mục tiêu, room = phòng khác, camp = sân, out = ngoài trại; seen = nạn nhân đang ngắm đúng kẻ bắn mình). Eval `training/evals/20261203_d0_measure.json` so với a0_base: fitness −9.9 [−28.4, +7.7], hành vi không đổi (nhiễu).
- `CLEAR/CLEARING:APPROACH_in` 2.08/trận: kẻ bắn **74% đứng ở sân**, 18% phòng khác, **2% phòng mục tiêu**; **78% nạn nhân không ngắm kẻ bắn mình**.
- `CLEAR/DRILL_in` 0.92/trận: 87% từ sân, 87% unseen. `CLEAR/CLEARING:STACK_in` 0.67: 50% từ phòng khác (cửa sổ/cửa phòng bên cạnh).
- **D2' gác hậu (`rear_guard_r=10`, `20261203_d2_rg10.json`) vs d0:** fitness +10.4 [−9.0, +29.3], KIA −0.50 [−1.12, +0.12], win 6.7→8.3% → **INCONCLUSIVE, gene giữ 0**. Gác hậu 2.33 lần/trận, hạ 0.68 địch/trận. KIA pha STACK 0.69→0.42 (gồm gác hậu), APPROACH gần như không đổi (2.16→2.06 gồm `:RG`): gác hậu chỉ vào vị trí khi đội đã chạy, nên không che được quãng chạy dài ~26 m.
- **Sweep D2' vs d0:** r=5 fitness +4.2 [−14.4, +22.6], KIA −0.32; r=15 fitness −10.9 [−26.3, +3.0], KIA +0.17, win 1.7%. Không đơn điệu theo r (5 → 10 → 15: +4 / +10 / −11) → r=10 nhiều khả năng là nhiễu. STACK KIA giảm ở r=5/10 (0.69 → 0.42) nhưng APPROACH không đổi ở mọi r. **D2' không giữ, gene `rear_guard_r` = 0.** Nút thắt APPROACH cần xử lý trước khi đội chạy (D4: dọn sân).
- **D4 yard SECURE (`yard_secure_max`) vs d0:**
  - ys10: fitness +1.0 [−17.5, +18.6], KIA −0.28 [−0.83, +0.28], win 5.0%.
  - ys20: fitness +7.6 [−9.2, +23.4], **KIA −0.65 [−1.17, −0.12]**, win 6.7→5.0%.
  - Yard SECURE 1.6–1.7 lần/trận; ys20 kết thúc vì sân sạch 0.83, hết giờ 0.57.
  - KIA APPROACH 2.16 → 1.57, STACK 0.69 → 0.23, nhưng chết trong yard SECURE 0.57.
  - Đổi lại tiến độ chậm: phòng dọn được 1.42 → 1.02, địch bị hạ 25.1 → 23.2.
  - Theo P9.2: KIA CI < 0 nhưng win thấp hơn 1 trận → **chưa KEEP**, gene giữ 0. SWAT sống lâu hơn nhưng làm được ít hơn trong 240 s.
  - **Chạy lại ys20 (`20261203_d4_ys20b.json`):**
    - So với d0: KIA −0.70 [−1.37, −0.03], win bằng → compare_evals báo KEEP.
    - Nhưng so với mốc gene-0 khác `a0_base`: KIA −0.20 [−0.90, +0.50], fitness +0.4 → không có tác dụng.
    - d0 (KIA 6.42) và a0 (5.92) là cùng code gene 0, mà chênh 0.5 KIA → "KEEP" so với d0 phần lớn do mốc d0 xấu ngẫu nhiên.
  - **Gộp 2 lần chạy mỗi bên (trung bình theo seed, paired bootstrap):** fitness +4.0 [−11.3, +19.4], KIA −0.43 [−0.90, +0.06], win 7.5 → 5.8%, phòng dọn được 1.38 → 0.85.
  - **D4 không giữ, gene `yard_secure_max` = 0.**
  - Bài học:
    - Một mốc 60 seed lẻ có thể lệch ~0.5 KIA. Quyết định nên so với mốc gộp ≥ 2 lần chạy.
    - Dọn sân kiểu phòng thủ đổi tiến độ lấy sống sót, không tăng thắng.
- Kết luận: chết khi tiếp cận cửa **không do phòng mục tiêu** mà do địch còn sống trong sân bắn vào lưng/sườn. Hướng D1 (flash/stack trước cửa) gần như không tác động; ưu tiên **an ninh sân trước khi vào phòng** (D4) và **người gác hậu hướng ra sân** khi APPROACH/STACK (D2').

**Mốc gộp (2026-12-03, code `0e9be9c`, mọi gene mới = 0):** 4 lần chạy 60 seed cùng code.

| File | win | KIA | fitness | rooms |
|---|---|---|---|---|
| `20261202_dev60_a0_base.json` | 8.3% | 5.92 | −152.7 | 1.35 |
| `20261203_d0_measure.json` | 6.7% | 6.42 | −162.6 | 1.42 |
| `20261203_base_c.json` | 6.7% | 6.13 | −158.6 | 1.13 |
| `20261203_base_d.json` | 5.0% | 6.32 | −164.0 | 1.32 |
| **Gộp (TB theo seed)** | **6.7%** | **6.20** | **−159.5** | **1.30** |

- A/A gộp (a0+d0 vs c+d): fitness −3.6 [−18.2, +10.1], KIA +0.06 [−0.35, +0.48], win −1.7%, rooms −0.16 [−0.46, +0.14]. Gộp 2 lần chạy thu hẹp CI KIA từ ~±0.6 còn ~±0.4.
- Kiểm tra lại với mốc gộp 4:
  - D4 ys20 ×2: KIA −0.45 [−0.84, −0.08], win −0.8%, rooms −0.45 [−0.72, −0.19] → vẫn **không giữ**: win không cao hơn, tiến độ kém rõ.
  - D2' rg10: fitness +7.3 [−8.1, +23.9], KIA −0.28 [−0.83, +0.23] → vẫn không kết luận.

**B2 chọn phòng theo phơi lộ (`w_exposure`, P9.17) vs mốc gộp 4:**
- we10 (`20261203_b2_we10.json`): fitness −1.0 [−15.4, +14.9], KIA +0.04 [−0.42, +0.48], win bằng, rooms −0.20 [−0.55, +0.15].
- we25 (`20261203_b2_we25.json`): fitness −7.9 [−18.6, +4.0], KIA +0.20 [−0.23, +0.61], win 6.7 → 3.3%, rooms −0.04.
- Chẩn đoán:
  - Mỗi trận chọn phòng 2.7 lần, đổi khỏi phòng gần nhất 0.8–0.95 lần.
  - Phòng được chọn vẫn bị ~1 mối đe dọa nhìn thấy đường chạy (exposed 2.65 / 2.7 lần chọn).
  - KIA APPROACH không giảm (1.92 / 2.18).
- **B2 không giữ, gene `w_exposure` = 0.**
- Bài học [Inference]: sân trống nên gần như mọi đường tới cửa đều bị nhìn thấy; chọn phòng khác không né được. Cần giảm thời gian phơi (quãng chạy ~30 m), không phải đổi đích.

**Bước C — Doctrine v2 (P9.18):**
- 2026-12-03. `dim()` 24 → 27: bỏ 5 gene chết, thêm 8 gene từ hằng số.
- Kiểm tra hành vi không đổi: `20261203_v2_base.json` (60 seed) so với mốc gộp 4:
  - fitness +3.9 [−9.7, +18.7]
  - KIA −0.18 [−0.63, +0.25]
  - win bằng
  - rooms +0.23 [−0.11, +0.56]
  - → không khác biệt; v2_base thành **file thứ 5 của mốc gộp**.
- Sửa lỗi test: `test_tuning.gd` gọi `free()` trên `FireteamLeader` (RefCounted) → lỗi script, test treo không `quit()`.

**Sweep độ nhạy (P9.18):**
- Thiết lập:
  - 15 gene × 4–5 giá trị × 30 seed (2000–2029), 72 file trong `training/evals/sweep/`.
  - So với mốc gộp 5 file (paired 30 seed).
  - Báo cáo: `python tools/analysis/sweep_doctrine.py report --base=<5 file>`.

| Gene | Lớp | Ghi chú |
|---|---|---|
| `abort_casualty_ratio` | CANDIDATE (giả) | 0 → fitness +124, KIA −5.77, rooms −1.29, win −5%. 0.25 → KIA −1.40, rooms −0.69. **Khai thác fitness**: abort ngay = không đánh = không chết. |
| `room_start_dist` | HARMFUL_EDGE | 10 → KIA −0.83 [−1.55, −0.14], nhưng rooms −1.05: đứng ngoài lâu hơn, không đánh tốt hơn. |
| `bound_length` | HARMFUL_EDGE | 12 → fitness −20.7 [−28.4, −13.9], KIA +0.83. Các giá trị khác ≈ 0. |
| `bound_timeout` | HARMFUL_EDGE | 9.75 xấu (−13.1), nhưng 7.5 / 12 tốt: không đơn điệu → nhiễu. |
| `u_flash` | HARMFUL_EDGE | 2.25 → −14.7; các giá trị khác ≈ 0. |
| `secure_max` | WEAK | 10.5–23.5: fitness +10, KIA −0.4…−0.47 (CI chứa 0). |
| `aggression` | WEAK | 0.25 và 1 tốt (+15…+18), 0.75 (= mốc) ≈ 0, 0 xấu: không đơn điệu. |
| `u_frag` | WEAK | 3 → fitness +19.9 [−1.6, +45.0], KIA −0.70 [−1.48, +0.01]. |
| `u_smoke` | WEAK | 0 → KIA +0.50: tắt khói hại; > 1 không khác. |
| `drill_trigger_dist`, `screen_min_dist`, `resmoke_cd`, `secure_quiet`, `cohesion_factor`, `formation_spacing` | FREEZE | Chênh lệch < nhiễu. |

- Lưu ý:
  - Cột "default" trong report là mặc định của class, không phải giá trị trong `baseline_doctrine.tres` (`aggression` 0.75, `u_flash`/`u_frag` 1.5, `u_smoke` 1.6, `bound_length` 8.5).
  - Các điểm sweep trùng giá trị mốc cho thấy nhiễu khoảng ±10 fitness ở 30 seed: `aggression` 0.75 → −1.4, `u_flash` 1.5 → +10.6, `u_frag` 1.5 → +0.5.
- Kết luận [Inference]:
  - Không gene nào cho cải thiện thật ở 30 seed. Một điểm lẻ (dù có CI tách 0) là nhiễu nếu không theo xu hướng.
  - `abort_casualty_ratio` cho thấy fitness v1 thưởng việc rút lui sớm. Trước ES (Bước D), cần:
    - fitness có thưởng tiến độ, hoặc
    - giới hạn `abort_casualty_ratio` ≥ 0.5.

**Mốc dev hiện tại:** mốc gộp 5 file (4 file trên + `20261203_v2_base.json`). Quy trình so sánh mới ở PLAN.md P9.2 (cập nhật 2026-12-03).
