# SPEC.md — Audiophile Toolkit (Working Title)

## 1. Ringkasan Proyek

Aplikasi utilitas audio *open-source*, *offline-first*, dan lintas platform (**Android + Desktop**) yang dirancang untuk kebutuhan *audiophile*: memverifikasi keaslian kualitas file *lossless*, mengonversi format audio dengan kontrol penuh atas metadata, serta menyediakan alat uji dengar dan EQ di fase berikutnya.

- **Target Platform:** Android, Windows, macOS, Linux
- **Prinsip Utama:** Bebas iklan, bebas telemetri, 100% pemrosesan lokal, antarmuka bersih dan teknis tanpa gimik.
- **Lisensi:** Open Source (direkomendasikan MIT atau GPLv3 jika membundel binary FFmpeg GPL).

## 2. Rekomendasi Tech Stack

| Lapisan | Teknologi | Catatan |
| :--- | :--- | :--- |
| UI & State | Flutter + Riverpod | Satu basis kode UI untuk Android dan Desktop |
| Audio Engine (Desktop) | `ffmpeg` & `ffprobe` (CLI) | Dipanggil via `Process.run` / `Process.start` |
| Audio Engine (Android) | Native bridge / `ffmpeg-kit` | Disesuaikan lewat abstraksi `AudioEngineService` |
| Penyimpanan Lokal | SQLite / JSON lokal | Menyimpan riwayat inspeksi dan antrean konversi |

## 3. Ruang Lingkup MVP (v0.1)

Versi **v0.1** berfokus pada dua modul inti agar cepat selesai, stabil, dan langsung berguna.

### Modul 1: Audio Inspector (Fake-FLAC & Technical Checker)

Membantu pengguna memeriksa apakah file *lossless* (`FLAC`, `WAV`, `ALAC`) benar-benar asli atau hasil *upscale* dari file *lossy* (misalnya MP3 128/320kbps yang dikonversi ulang ke FLAC).

- **Input:** Satu file audio atau pemindaian satu folder (*batch scan*).
- **Data yang Diekstrak (`ffprobe`):**
  - Codec & kontainer (`FLAC`, `PCM`, `AAC`, `Opus`, `MP3`)
  - *Sample rate* (mis. `44.1 kHz`, `96 kHz`, `192 kHz`)
  - *Bit depth* (mis. `16-bit`, `24-bit`) & *bitrate*
  - Jumlah *channel*, durasi, ukuran file
- **Analisis Spektrum:**
  - Generate spektrogram (*frequency vs time*) untuk melihat batas atas frekuensi (*cutoff*).
  - Heuristik estimasi status: `Likely True Lossless` (energi frekuensi terjaga hingga mendekati Nyquist), `Suspected Transcode` (terdeteksi *hard cutoff* di kisaran 16–20 kHz), atau `Lossy Source`.
  - Tampilkan catatan bahwa analisis spektrum bersifat indikatif (beberapa rekaman analog/mastering lama memang memiliki *roll-off* alami).

### Modul 2: Lossless-Aware Converter & Tagger

Mengonversi file audio antar format sekaligus menjaga kerapian tag dan *cover art*.

- **Format Output yang Didukung:** `FLAC` (compression level 0–8), `WAV` (PCM 16/24-bit), `ALAC` (`.m4a`), `OPUS` (64–320 kbps), `MP3` (V0 / 320 kbps CBR).
- **Guardrail Kualitas:**
  - Deteksi otomatis jika input adalah *lossy* dan target adalah *lossless* (`FLAC`/`WAV`), lalu tampilkan peringatan informatif.
- **Metadata & Cover Art:**
  - Salin otomatis tag existing (`Title`, `Artist`, `Album`, `Album Artist`, `Track`, `Year`, `Genre`) dan *embedded cover art*.
  - Sediakan form edit cepat sebelum konversi dimulai.
- **Antrean (Queue):**
  - Mendukung pemilihan banyak file sekaligus dengan indikator progres per file dan status selesai/gagal.

## 4. Roadmap Pengembangan Lanjutan

| Versi | Modul | Deskripsi Singkat |
| :--- | :--- | :--- |
| **v0.2** | Blind ABX Test | Uji dengar buta (A/B/X) berbasis file lokal dengan *loudness matching* (EBU R128) dan skor statistik (*p-value*) |
| **v0.3** | Parametric EQ Manager | Kelola preset EQ (impor kurva AutoEQ/Squiglink) dan ekspor ke format EqualizerAPO, Wavelet, Poweramp, dan EasyEffects |

## 5. Model Data Dasar (v0.1)

### `AudioFileInfo`

| Field | Tipe | Keterangan |
| :--- | :--- | :--- |
| `path` | `String` | Lokasi file lokal |
| `codec` | `String` | Nama codec dari `ffprobe` |
| `sampleRateHz` | `int` | Contoh: `44100`, `96000` |
| `bitDepth` | `int?` | Contoh: `16`, `24` (null untuk beberapa format lossy) |
| `bitrateBps` | `int?` | Bitrate dalam bps |
| `channels` | `int` | Jumlah channel (mis. `2` untuk stereo) |
| `durationMs` | `int` | Durasi dalam milidetik |

### `InspectionResult`

| Field | Tipe | Keterangan |
| :--- | :--- | :--- |
| `fileInfo` | `AudioFileInfo` | Metadata teknis file |
| `estimatedCutoffHz` | `int?` | Estimasi titik *frequency cutoff* |
| `verdict` | `Enum` | `trueLossless`, `suspectedTranscode`, `lossy`, `inconclusive` |
| `spectrogramPath` | `String?` | Path gambar spektrogram hasil render |

## 6. Kriteria Penerimaan (Acceptance Criteria v0.1)

1. Pengguna dapat memilih file atau folder di Desktop dan Android, lalu melihat seluruh metadata teknis secara akurat.
2. Aplikasi mampu menghasilkan spektrogram dan menampilkan estimasi status *lossless* vs *suspected transcode* tanpa membekukan UI.
3. Pengguna dapat mengonversi file audio ke minimal 5 format (`FLAC`, `WAV`, `ALAC`, `OPUS`, `MP3`) dengan tag dan *cover art* tetap terjaga.
4. Peringatan muncul saat pengguna mencoba mengonversi file *lossy* ke *lossless*.
5. Seluruh `flutter analyze` dan *unit test* untuk *parser* serta *command builder* lulus tanpa error.
