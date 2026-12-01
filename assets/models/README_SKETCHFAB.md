# Hướng dẫn nhập Model Sketchfab (.glb) vào Project

Project này được thiết kế theo phong cách **Low-Poly / Stylized 3D (Option A)** và hỗ trợ kéo thả trực tiếp file `.glb` tải từ Sketchfab vào.

## Cấu trúc thư mục Assets
- `assets/models/units/` — Model nhân vật lính / SWAT (`.glb`, ưu tiên loại đã Rigged)
- `assets/models/environment/` — Tòa nhà, đường phố, vỉa hè mô-đun (`.glb`)
- `assets/models/props/` — Rào chắn bê tông, bao cát, xe hơi, thùng hàng (`.glb`)
- `assets/models/weapons/` — Súng trường, tiểu liên (`.glb`)

## Cách thay model placeholder bằng model Sketchfab

### 1. Thay model Lính (`scenes/units/squad_bot.tscn`)
1. Copy file `.glb` nhân vật từ Sketchfab vào `res://assets/models/units/`.
2. Mở `res://scenes/units/squad_bot.tscn`.
3. Kéo file `.glb` vào làm con của node `VisualRoot`, sau đó ẩn hoặc xóa node `PlaceholderRig`.
4. Căn chỉnh tỷ lệ (`Scale`) sao cho chiều cao nhân vật khoảng **1.8m** (bằng chiều cao CapsuleCollider).
5. Đặt lại vị trí `MuzzlePoint` ngay đầu nòng súng của model mới.

### 2. Thay Vật cản / Tòa nhà (`scripts/world/urban_arena.gd`)
1. Copy `.glb` tòa nhà / xe hơi / rào chắn vào `res://assets/models/environment/` hoặc `props/`.
2. Trong Godot, kéo vào scene `scenes/main.tscn` dưới node `UrbanArena/Props` hoặc `Buildings`, gắn `StaticBody3D` + `CollisionShape3D` (layer 1: `Environment`).
3. Với vật cản núp bắn (cao ~1.1m - 1.3m), thêm vào group `"cover_obstacle"` để hệ thống tự sinh `CoverPoint` xung quanh.
