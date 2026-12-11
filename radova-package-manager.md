# Radova Package Manager

## Langkah

1. Letakkan `build-radova-pkgmgr.sh`, `radova-rebrand.patch`, dan folder `radova-icons/` dalam satu direktori.
2. Jalankan sebagai pengguna biasa:

   ```sh
   chmod +x build-radova-pkgmgr.sh
   ./build-radova-pkgmgr.sh
   ```

Skrip menyiapkan `PKGBUILD` dari resep upstream, lalu membangun dan memasang
paket dengan `makepkg`. Dua hasil build disimpan di direktori skrip dengan
nama pendek:

- `radova-pkgmgr.pkg.tar.zst`
- `radova-pkgmgr-flatpak.pkg.tar.zst`

Ekstensi `.pkg.tar.zst` dipertahankan agar sesuai dengan format paket Arch.