# AGENTS.md

Panduan kerja untuk AI coding agent (*vibecoding*) dalam membangun **Audiophile Toolkit** (*open-source*, Android & Desktop).

## 1. Sumber Kebenaran Utama

- Selalu baca `SPEC.md` sebelum menulis kode baru atau mengubah arsitektur.
- Kerjakan fitur secara bertahap sesuai fase di `SPEC.md` (utamakan **v0.1 MVP** sebelum menyentuh fitur v0.2+).
- Jangan menambahkan fitur di luar ruang lingkup fase aktif tanpa persetujuan pengguna.

## 2. Prinsip Arsitektur & Kode

- **Cross-Platform Separation:** UI dan *business logic* berada di lapisan bersama (Flutter/Dart). Eksekusi *engine* audio (`ffmpeg`/`ffprobe`) wajib dipisahkan melalui *interface* abstrak (`AudioEngineService`) agar implementasi Desktop (CLI subprocess) dan Android (native bridge) tetap bersih.
- **Non-Blocking Processing:** Semua proses berat (pembacaan `ffprobe`, perhitungan FFT/spektrogram, konversi `ffmpeg`) wajib berjalan secara asinkron di luar UI thread (gunakan Dart `Isolate` atau *background worker*) dan melaporkan progres.
- **Clean-Room Open Source:** Dilarang menyalin kode *decompile* atau aset berhak cipta dari aplikasi pihak ketiga. Gunakan library berlisensi permisif (MIT, Apache 2.0, BSD) atau perhatikan kepatuhan lisensi jika membundel `ffmpeg` (LGPL/GPL).
- **Audio Integrity First:**
  - Jangan pernah memalsukan atau menebak metadata audio (`sample_rate`, `bit_depth`, `codec`). Selalu baca dari output aktual decoder/`ffprobe`.
  - Selalu tampilkan peringatan non-blokir jika pengguna mengonversi file *lossy* ke kontainer *lossless* (`FLAC`/`WAV`), karena proses tersebut tidak memulihkan frekuensi yang hilang.

## 3. Struktur Direktori yang Diharapkan

```text
lib/
├── core/
│   ├── constants/        # Preset format, konstanta FFT, batas frekuensi
│   ├── models/           # AudioFileInfo, InspectionResult, ConversionJob
│   ├── services/         # Interface AudioEngineService + implementasi platform
│   └── utils/            # Formatter durasi, ukuran file, validasi path
├── features/
│   ├── inspector/        # Audio Inspector & Fake-FLAC / Spectrogram checker
│   ├── converter/        # Format converter, queue, & metadata tagger
│   └── settings/         # Preferensi path output, binary path, tema
└── main.dart
```

## 4. Aturan Pengembangan untuk Agent

1. **Satu Tugas Satu Fokus:** Kerjakan satu modul atau komponen per iterasi. Jangan melakukan *refactor* besar-besaran pada modul lain yang sudah berjalan.
2. **Test untuk Logic Kritis:** Setiap kali membuat atau mengubah *parser* output `ffprobe`, *builder* argumen `ffmpeg`, atau algoritma estimasi *frequency cutoff*, wajib sertakan *unit test* di folder `test/`.
3. **Tangani Error dengan Jelas:** Tangani kasus file korup, format tidak didukung, izin penyimpanan ditolak (Android), atau binary `ffmpeg`/`ffprobe` belum ditemukan dengan pesan error yang ramah pengguna.
4. **Konfirmasi Sebelum Perubahan Besar:** Minta konfirmasi pengguna sebelum menambah *package* eksternal baru, mengubah skema database/penyimpanan lokal, atau mengubah arsitektur *platform bridge*.

## 5. Perintah Verifikasi Standar

Sebelum menyatakan sebuah tugas selesai, jalankan pengecekan berikut:

| Tujuan | Perintah |
| :--- | :--- |
| Analisis statis & lint | `flutter analyze` |
| Jalankan semua unit test | `flutter test` |
| Format kode otomatis | `dart format .` |
| Jalankan di desktop (dev) | `flutter run -d windows` / `macos` / `linux` |
