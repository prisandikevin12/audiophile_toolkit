# Audiophile Toolkit (v0.1 Starter)

Aplikasi utilitas audio *open-source*, *offline-first*, dan lintas platform (**Android + Desktop**) untuk memeriksa keaslian file *lossless* dan mengonversi format audio dengan kontrol metadata.

## Prasyarat

- **Flutter SDK** (>= 3.22.0)
- **FFmpeg & FFprobe** tersedia di `PATH` sistem (untuk Desktop)

## Cara Menjalankan (Desktop)

```bash
flutter pub get
flutter test
flutter run -d windows   # atau macos / linux
```

Untuk panduan arsitektur dan aturan pengembangan AI agent, lihat `AGENTS.md` dan `SPEC.md`.
