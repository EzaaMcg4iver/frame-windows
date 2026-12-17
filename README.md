# ConkFrame

Ambil frame PNG/JPG + potong video MP4. Flutter Windows.
Layout no.4 **Split Inspector** (preview kiri, panel kartu kanan), logo no.3 **Crop Scissors** (mono hitam/putih).

## Fitur
- Buka MP4/MOV/MKV/WEBM/AVI/M4V (tombol / klik preview / drag & drop)
- Preview frame + play stepping, timeline presisi 0,1 detik
- Simpan frame PNG/JPG (kualitas 50–100%)
- Batch tiap 0,1 / 0,5 / 1 / 2 / 5 detik, rentang Mulai/Selesai + estimasi, progress + batal
- Potong video Cepat (tanpa re-encode) / Akurat (re-encode), progress + batal
- Folder simpan default `Pictures\ConkFrame`, bisa diganti
- Tema terang (default) / gelap + setting lain kesimpen di `%APPDATA%\ConkFrame\settings.json`
- Shortcut: Ctrl+O buka, Space play/pause, ←/→ seek 0,1 dtk (Shift 1 dtk), S simpan frame

## Syarat jalan
`ffmpeg.exe` wajib sebelahan `ConkFrame.exe`. Installer memasang keduanya
ke `C:\Program Files\ConkFrame`.

## Build
GitHub Actions (`.github/workflows/build-windows.yml`) di `windows-latest`:
analyze → build windows release → download ffmpeg essentials →
zip portable + installer Inno Setup → artifacts. Tag `v*` = Release.

Lokal (Windows): `flutter build windows --release`, lalu taruh `ffmpeg.exe`
di folder Release, compile `installer\ConkFrame.iss` pakai Inno Setup 6.
