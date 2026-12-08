# Audiophile Toolkit

An open-source, offline-first, privacy-focused desktop audio inspector and lossless-aware converter built with Flutter. All inspection, spectrogram rendering, spectral analysis, and audio conversion run locally via FFmpeg/FFprobe with no ads, telemetry, or cloud uploads.

**Current release:** `v0.1.0` (Windows Desktop)

## Features (Desktop v0.1.0)

### Audio Inspector
- **Technical metadata via `ffprobe`:** codec, sample rate, bit depth, bitrate, channel count, duration, and file size across `FLAC`, `WAV`, `M4A`, `ALAC`, `AAC`, `MP3`, `OGG`, `OPUS`, `AIF`, and `AIFF`.
- **Zoomable & exportable spectrogram:** renders a frequency-vs-time spectrogram via `ffmpeg`, supports interactive zoom inspection, and exports the spectrogram as PNG.
- **Conservative spectral cutoff heuristic:** analyzes sampled PCM windows asynchronously in a Dart isolate and presents plain-language explanatory notes alongside the detected edge or `Inconclusive` status.
- **7-tag UTF-8 metadata viewer:** displays `Title`, `Artist`, `Album`, `Album Artist`, `Track`, `Year`, and `Genre` tags read from the file.
- **Summary copy & Converter handoff:** copy a formatted inspection summary to the clipboard, or send the inspected file (and its metadata) directly to the Converter tab.

### Lossless-Aware Converter
- **Single File & Batch Queue modes:** convert individual files with editable metadata or process multiple files sequentially with per-item status tracking and cancellation.
- **Output formats:** `FLAC`, `WAV (PCM)`, `ALAC (.m4a)`, `Opus`, and `MP3`.
- **Lossy bitrate selection:** configurable bitrates for `MP3` (`128`, `192`, `256`, `320` kbps; default `320`) and `Opus` (`96`, `128`, `192`, `256` kbps; default `192`).
- **7-tag UTF-8 metadata editor:** auto-fills `Title`, `Artist`, `Album`, `Album Artist`, `Track`, `Year`, and `Genre` from the source file before single-file conversion.
- **Lossy-to-lossless warning:** displays a non-blocking warning when converting a lossy source into a lossless container (`FLAC`, `WAV`, or `ALAC`), since transcoding cannot recover discarded audio frequencies.
- **Safe overwrite protection:** blocks overwriting the source file in place, confirms before replacing an existing file in single-file mode, supports `Skip` and `Auto-Rename` collision policies in batch mode, and lets you reveal the resulting file or folder in File Explorer.

## Requirements (Windows)

- **OS:** Windows 10 or Windows 11 (64-bit)
- **External binaries:** `ffmpeg` and `ffprobe` must be installed and available on your system `PATH` (they are not bundled in the portable ZIP).

Quick install with WinGet:

```powershell
winget install Gyan.FFmpeg
```

After installation, open a new terminal (or restart Audiophile Toolkit) so the updated `PATH` takes effect.

## Spectral Cutoff Heuristic Disclaimer

The spectral cutoff estimate in Audio Inspector is a **conservative heuristic**, not a calibrated bandwidth measurement or definitive proof of lossless/lossy provenance.

- Mastering low-pass filters, analog tape roll-off, or mellow instrumentation can produce steep high-frequency cutoffs on genuine lossless masters.
- Short tracks (< 8 s), sparse/tonal passages, gradual roll-off, or cutoffs near Nyquist often evaluate to **`Inconclusive`**.
- An **`Inconclusive`** result does **not** prove a file is true lossless—always review the spectrogram alongside the technical metadata.

For full algorithmic details, thresholds, and validation notes, see [`docs/cutoff-estimation.md`](docs/cutoff-estimation.md).

## Building from Source & Running Tests

### Prerequisites
- Flutter SDK (`>= 3.22.0`, Dart SDK `>= 3.4.0`) with Windows desktop support enabled
- Visual Studio C++ desktop build tools (for `flutter build windows`)
- `ffmpeg` and `ffprobe` on `PATH`

### Commands

```powershell
# Install Dart/Flutter dependencies
flutter pub get

# Run in debug mode on Windows
flutter run -d windows

# Build Windows release bundle
flutter build windows --release

# Run unit and widget tests (no external FFmpeg binary required)
flutter test

# Run full test suite including real FFmpeg/FFprobe integration tests
$env:RUN_FFMPEG_TESTS = "1"
flutter test
```

## Roadmap

Planned phases from [`SPEC.md`](SPEC.md):
- **Android native audio bridge:** implement `AudioEngineService` for Android using the shared Flutter UI and domain layer.
- **v0.2 — Blind ABX Test:** local file A/B/X listening test with EBU R128 loudness matching and statistical *p*-value scoring.
- **v0.3 — Parametric EQ Manager:** AutoEQ/Squiglink curve import and preset export for EqualizerAPO, Wavelet, Poweramp, and EasyEffects.

## License

MIT License — see [`LICENSE`](LICENSE).
