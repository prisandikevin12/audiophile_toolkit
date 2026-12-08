# Audiophile Toolkit

An open-source, offline-first, privacy-focused desktop audio inspector, lossless-aware converter, and Blind ABX testing tool built with Flutter. All inspection, spectrogram rendering, spectral analysis, audio conversion, and Blind ABX preparation run locally via FFmpeg/FFprobe and `flutter_soloud` with no ads, telemetry, or cloud uploads.

**Current release:** `v0.2.0` (Windows Desktop)

## Features (Desktop v0.2.0)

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

### Blind ABX Test *(New in v0.2.0)*
- **Two setup modes:** **Bandingkan 2 File** (compare two existing audio files) and **Uji Cepat dari 1 File** (pick a lossless source as A and auto-generate a local temporary `MP3` `128`/`192`/`320` kbps or `Opus` `96`/`128`/`192` kbps comparison track B via FFmpeg, cleaned up automatically).
- **Lockstep gapless switching (`flutter_soloud`):** decodes both tracks to uniform 24-bit stereo PCM WAVs (`max(srA, srB)` capped at `96000 Hz`), plays both voices in lockstep inside a single `VoiceGroup`, and crossfades (`6 ms`) smoothly among **A**, **B**, and **X** at the exact same playback position. Built with `no_xiph_libs: true` and `enable_vst3: false` to stay MIT/Zlib and lean.
- **EBU R128 attenuation-only loudness matching:** optional pass-1 integrated loudness measurement and constant linear attenuation (respecting a `-1.0 dBTP` headroom ceiling, with zero dynamic compression or limiting) so volume differences do not bias listening.
- **Loop segment & desktop shortcuts:** optional sample-accurate trimmed loop segment (`start`–`end` seconds), desktop keyboard shortcuts (`Space` Play/Pause, `A`/`1`, `B`/`2`, `X`/`3`), and automatic pause when switching to another tab.
- **Scientific integrity & exact statistics:** `Random.secure()` per-trial assignment, strict anti-spoiler UI (no filenames, codecs, bitrates, or loudness deltas shown during active trials), play-`X`-first guard before submitting a guess, discarding partial scores/p-values on abort, exact one-tailed binomial *p*-value ($H_0: p = 0.5$) via `BigInt`, conservative plain-Indonesian interpretation, per-trial breakdown, and clipboard report copy.
- For architecture and design rationale, see [`docs/v0.2-blind-abx-design.md`](docs/v0.2-blind-abx-design.md).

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
- Flutter SDK (`>= 3.41.0`, Dart SDK `>= 3.11.0`) with Windows desktop support enabled
- Windows **Developer Mode** enabled (required by Flutter for Windows plugin symlinks)
- Visual Studio C++ desktop build tools (MSVC & CMake, for `flutter build windows` and `flutter_soloud` native build hooks)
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
- **v0.1 — Audio Inspector & Lossless-Aware Converter:** released for Windows Desktop.
- **v0.2 — Blind ABX Test:** released for Windows Desktop (see [`docs/v0.2-blind-abx-design.md`](docs/v0.2-blind-abx-design.md)).
- **Android native audio bridge:** implement `AudioEngineService` for Android using the shared Flutter UI and domain layer.
- **v0.3 — Parametric EQ Manager:** AutoEQ/Squiglink curve import and preset export for EqualizerAPO, Wavelet, Poweramp, and EasyEffects.

## License

MIT License — see [`LICENSE`](LICENSE).
