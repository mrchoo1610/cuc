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
