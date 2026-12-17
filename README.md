# ConkFrame

Ambil frame PNG/JPG + potong video. Flutter Windows.
Layout sidebar 7 page (v0.5.0): Beranda, Convert MP4→PNG, Potong Video, Potong Gambar, Antrian, Riwayat, Pengaturan. Logo no.3 **Crop Scissors** (mono hitam/putih).

## Fitur
- Buka video MP4/MOV/MKV/WEBM/AVI/M4V/TS/WMV/FLV/MPG (tombol / klik preview / drag & drop / Open with)
- Preview frame + play stepping (tanpa audio), timeline presisi 0,1 detik, preview cache
- Simpan frame PNG/JPG (kualitas 50–100%), PNG cepat lossless
- Batch tiap 0,1 / 0,5 / 1 / 2 / 5 detik, mode **Frame unik** (anti duplikat, ikut fps sumber) / **Sesuai interval**, rentang Mulai/Selesai, estimasi frame + ukuran disk, progress + batal
- Potong Cepat (tanpa re-encode, ikut keyframe) / Akurat (re-encode, GPU QuickSync atau CPU x264), progress + batal
- Akselerasi GPU QuickSync (Auto/On/Off, fallback CPU otomatis) — optimal buat Advan Workpro i5-1035G7
- Folder simpan default `Pictures\ConkFrame`, bisa diganti; setting kesimpen di `%APPDATA%\ConkFrame\settings.json`
- Potong Gambar: crop drag handles + grid, rasio Bebas/1:1/4:5/9:16/16:9, rotate/flip, dari file gambar atau frame video, simpan PNG/JPG
- Antrian job (progress/batal) + Riwayat ekspor persisten (`%APPDATA%\ConkFrame\history.json`)
- Pengaturan simple: tema Terang/Gelap/Sistem, folder output, versi
- Shortcut: Ctrl+O buka, Space play/pause, ←/→ seek 0,1 dtk (Shift 1 dtk), S simpan frame, Esc batal

## Syarat jalan
`ffmpeg.exe` wajib sebelahan `ConkFrame.exe`. Installer memasang keduanya
per-user ke `%LOCALAPPDATA%\Programs\ConkFrame` (ora perlu admin).
**Installer-only, ora ada versi portable.**

## Build
GitHub Actions (`.github/workflows/build-windows.yml`) di `windows-latest`:
analyze + test → build windows release → download ffmpeg essentials
(BtbN fallback) → installer Inno Setup → artifact installer exe + SHA256SUMS.
Tag `v*` = upload installer exe ke Release.

Lokal (Windows): `flutter build windows --release`, taruh `ffmpeg.exe`
di folder Release, compile `installer\ConkFrame.iss` pakai Inno Setup 6.
Asset logo/icon/font di-generate CI (`tool/make_assets.py` + download Inter),
jadi clone segar perlu jalanin itu dulu sebelum build lokal.
