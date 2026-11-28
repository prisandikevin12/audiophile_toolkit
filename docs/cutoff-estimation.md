# Estimasi cutoff Inspector Windows

Baseline: `f8c4739`. Tidak ada dependency baru; Converter tidak diubah.

## Metode dan batasan

- FFmpeg mendekode 4–7 cuplikan PCM float32 little-endian, masing-masing 2 detik, tersebar dari awal sampai akhir lagu. Sample rate dan channel asli dipertahankan.
- FFT Hann berjalan dalam isolate, maksimal 32 frame per cuplikan. Daya channel dijumlahkan agar stereo berlawanan fase tidak saling membatalkan.
- Frame aktif harus melampaui -70 dBFS dan berada dalam 20 dB dari frame terkeras dalam cuplikan. Minimal separuh frame harus aktif dan minimal 3 cuplikan harus memenuhi syarat.
- Kandidat tepi dicari mulai 2 kHz, dengan setidaknya 1 kHz spektrum yang masih dapat diamati di bawah Nyquist. Band pelaporan 250 Hz. Perbandingan daya 1 kHz sebelum/sesudah tepi harus turun minimal 24 dB, band bersebelahan minimal 12 dB, paling banyak satu band transisi 250 Hz (-20 dB) tepat sebelum tebing dengan band sebelumnya tetap dalam -10 dB dari `pre`, dan energi tidak boleh kembali meningkat di atas tepi.
- Diperlukan dukungan spektral luas di bawah tepi (minimal 70% band di atas -30 dB dari puncak, selaras dengan ambang `pre`). Minimal 90% frame aktif harus mempunyai tepi konsisten; semua cuplikan aktif harus mendukungnya, dengan rentang maksimal 500 Hz. Hasil merupakan median perkiraan antarcuplikan.
- Durasi kurang dari 8 detik, sedikit bagian aktif, broadband tanpa tepi, materi tonal, atau penurunan tidak konsisten menghasilkan **Inconclusive**. Analisis dibatasi pada 8–192 kHz dan 1–8 channel.
- Ini heuristik konservatif, bukan pengukuran bandwidth terkalibrasi atau deteksi asal encoding. Filter mastering dapat menghasilkan tepi serupa. Sampling dapat melewatkan bagian lagu; cutoff dekat Nyquist, gradual roll-off, dan musik dengan spektrum tidak merata sering tidak dapat disimpulkan. Inconclusive tidak membuktikan lossless.

## Uji manual

1. Pastikan `ffmpeg` dan `ffprobe` dapat dipanggil dari PATH. Jalankan `flutter run -d windows`, atau executable release dari `build/windows/x64/runner/Release` bersama seluruh file pendampingnya.
2. Buka **Inspector → Pilih File Audio**, pilih satu FLAC/WAV/format yang didukung. Tunggu metadata, spektrogram, lalu progres analisis PCM selesai.
3. Untuk audio broadband dengan low-pass tajam yang diketahui, periksa **Perkiraan cutoff: … Hz** dan alasan konsistensi. Angka dilaporkan dengan resolusi 250 Hz, bukan frekuensi presisi.
4. Pilih broadband tanpa cutoff, file kurang dari 8 detik, atau hening: periksa **Inconclusive** beserta alasannya. Pilih rekaman dengan cutoff berbeda antarbagian untuk memeriksa penolakan bukti tidak konsisten.
5. Pindah ke Converter dan kembali: hasil Inspector tetap ada. Kecilkan jendela; header membungkus dan hasil dapat digulir tanpa overflow.

Tes otomatis menggunakan sintesis multitone dengan fase acak, cutoff 8/16/20 kHz, broadband, stereo berlawanan fase, perubahan cutoff dalam cuplikan, sampel pendek/hening, kegagalan decoder, progres engine, dan widget hasil.

## Regresi Windows: round trip FLAC dan header

Jalankan pengujian dengan FFmpeg/ffprobe nyata dari PowerShell:

```powershell
$env:RUN_FFMPEG_TESTS='1'
flutter test
```

`test/cutoff_ffmpeg_test.dart` memakai generator sinyal yang sama dengan unit test, menulis PCM 16 detik ke direktori sementara, mengenkode FLAC, lalu memanggil `DesktopAudioEngineService.inspectFile` dan `estimateCutoff`. File sementara dihapus setelah tes. Tanpa variabel tersebut tes integrasi dilewati supaya unit test tidak mensyaratkan binary eksternal.

Hasil verifikasi Windows: analyzer langsung **16000 Hz**; tujuh hasil dekode masing-masing **16000 Hz**; engine **16000 Hz**, 7/7 cuplikan aktif. Format: 48 kHz, mono, f32le, 384000 byte per dua detik. Seek: 0, 2.333, 4.667, 7, 9.333, 11.667, dan 14 detik. Pemilihan FLAC yang sama melalui widget Inspector dengan engine nyata juga menampilkan **Perkiraan cutoff: 16000 Hz**. Ambang analyzer tidak diubah. Hasil ini belum menjelaskan file eksternal yang dilaporkan Inconclusive; file tersebut perlu diperiksa langsung, karena tujuh cuplikan aktif belum berarti tujuh tepi yang konsisten.

Bug header ditangani terpisah: sebelumnya header ikut ListView hasil dan dapat keluar viewport ketika digulir. Header kini berada di luar area gulir. Tes regresi memuat hasil panjang, menggulir, lalu mengubah jendela dari 500×600 menjadi 420×500; tombol tetap dapat ditekan dan judul tetap terlihat.

## Validasi realistis lossy-ke-FLAC (Phase 1)

Pengujian FFmpeg nyata (`test/cutoff_ffmpeg_test.dart` dengan `RUN_FFMPEG_TESTS=1`) menguji sinyal broadband stereo 48 kHz deterministik (baik spektrum datar maupun miring pink -3 dB/oktaf) melalui tiga jalur:

- **Case A (True broadband lossless FLAC):** tetap **Inconclusive** (0 false positive, 7/7 cuplikan aktif).
- **Case B (MP3 128 kbps `libmp3lame` → FLAC):** mendeteksi tepi low-pass encoder di kisaran **16500–16750 Hz** (7/7 cuplikan aktif konsisten).
- **Case C (MP3 192 kbps `libmp3lame` → FLAC):** mendeteksi tepi low-pass encoder di **19000 Hz** (7/7 cuplikan aktif konsisten).

### Alasan teknis penyempurnaan analyzer

1. **Bahu transisi 1 band (250 Hz) pada filter low-pass nyata:** Filter polyphase `libmp3lame` 128 kbps melemahkan satu band transisi 250 Hz tepat sebelum tebing sebesar sekitar -11 hingga -19 dB terhadap `pre`, sebelum jatuh >27 dB ke lantai stopband (-45 hingga -100 dB). Ambang lama `bands[edge - 1] >= pre * 0.1` (-10 dB) menolak batas asli ini pada seluruh cuplikan 128 kbps. Penyempurnaan membatasi transisi menjadi maksimal satu band (`bands[edge - 1] >= pre * 0.01`, -20 dB) dengan syarat band sebelumnya tetap kuat (`bands[edge - 2] >= pre * 0.1`, -10 dB), sambil mempertahankan syarat penurunan 1 kHz minimal 24 dB, lonjakan antarband minimal 12 dB, dan tidak ada energi kembali di atas tepi.
2. **Keselarasan lantai dukungan spektral (-30 dB):** Pemeriksaan `pre` sudah menerima energi hingga -30 dB dari puncak (`peak * 0.001`), tetapi penghitungan dukungan luas di bawah tepi sebelumnya memaksa -20 dB (`peak * 0.01`). Pada spektrum broadband miring pink (-3 dB/oktaf, mendekati distribusi musik nyata), pita 8–16 kHz berada pada -21 hingga -24 dB dari puncak bass sehingga gagal secara kontradiktif. Menyelaraskan dukungan ke `peak * 0.001` (-30 dB) memperbaiki deteksi pada broadband miring pink sementara tetap menolak materi tonal jarang dan roll-off bertahap (orde 2, 4, dan 8) sebagai **Inconclusive**.
