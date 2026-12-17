# ConkFrame

Ambil frame PNG/JPG + potong video MP4. Flutter Windows.
Layout no.5 **Dark Filmstrip**, logo no.3 **Crop Scissors** (mono hitam/putih).

## Fitur
- Buka MP4/MOV/MKV/WEBM/AVI/M4V (tombol / klik preview / drag & drop)
- Preview frame + play stepping, timeline presisi 0,1 detik
- Filmstrip 10 thumbnail asli + playhead, klik buat seek
- Simpan frame PNG/JPG (kualitas 50–100%)
- Batch full video tiap 0,1 / 0,5 / 1 / 2 / 5 detik + estimasi
- Potong video Cepat (tanpa re-encode) / Akurat (re-encode)
- Folder simpan default `Pictures\ConkFrame`, bisa diganti
- Tema gelap (default) / terang, kesimpen di `%APPDATA%\ConkFrame\theme.txt`
- Updater: cek `https://conk-ecosystem.vercel.app/conkframe/version.json`,
  download installer + install dari dalam app

## Syarat jalan
`ffmpeg.exe` wajib sebelahan `ConkFrame.exe`. Installer memasang keduanya
ke `C:\Program Files\ConkFrame`.

## Build
GitHub Actions (`.github/workflows/build-windows.yml`) di `windows-latest`:
analyze → build windows release → download ffmpeg essentials →
zip portable + installer Inno Setup → artifacts. Tag `v*` = Release.

Lokal (Windows): `flutter build windows --release`, lalu taruh `ffmpeg.exe`
di folder Release, compile `installer\ConkFrame.iss` pakai Inno Setup 6.
