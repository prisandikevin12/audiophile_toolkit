import 'dart:math' as math;
import 'dart:typed_data';
import '../models/cutoff_estimate.dart';

class CutoffSection {
  const CutoffSection({required this.active, this.cutoffHz});
  final bool active;
  final int? cutoffHz;
}

/// Conservative, bounded spectral heuristic. Call analyzeSection in an isolate.
/// Bands are 250 Hz wide; estimates must not be interpreted as exact frequencies.
class CutoffAnalyzer {
  static const minimumDurationMs = 8000;
  static const sectionSeconds = 2;
  static const maximumSections = 7;
  static const bandHz = 250;
  static const consistencyHz = 500;

  static List<double> sectionStarts(int durationMs) {
    if (durationMs < minimumDurationMs) return const [];
    final seconds = durationMs / 1000;
    final count = math.min(maximumSections, seconds ~/ sectionSeconds);
    return List.generate(
      count,
      (i) => i * (seconds - sectionSeconds) / (count - 1),
    );
  }

  static CutoffEstimate summarize(List<CutoffSection> sections) {
    final active = sections.where((s) => s.active).toList();
    CutoffEstimate unknown(String reason) => CutoffEstimate(
      reason: reason,
      activeSections: active.length,
      sampledSections: sections.length,
    );
    if (active.length < 3) {
      return unknown(
        'Bagian audio yang cukup keras terlalu sedikit '
        '(hanya ${active.length} dari ${sections.length} cuplikan; minimal 3). '
        'Audio mungkin terlalu singkat atau banyak bagian hening.',
      );
    }
    if (active.any((s) => s.cutoffHz == null)) {
      return unknown(
        'Tidak ditemukan batas potong tajam di semua ${active.length} bagian lagu yang diperiksa. '
        'Spektrum audio tampak mengalir alami hingga frekuensi atas atau hanya menurun perlahan, '
        'sehingga titik cutoff tidak bisa disimpulkan.',
      );
    }
    final cutoffs = active.map((s) => s.cutoffHz!).toList()..sort();
    if (cutoffs.last - cutoffs.first > consistencyHz) {
      return unknown(
        'Batas frekuensi tinggi berubah-ubah di bagian lagu yang berbeda '
        '(${cutoffs.first} sampai ${cutoffs.last} Hz, selisih melebihi $consistencyHz Hz), '
        'sehingga tidak cukup konsisten untuk menyimpulkan cutoff.',
      );
    }
    final estimatedHz = cutoffs[cutoffs.length ~/ 2];
    return CutoffEstimate(
      estimatedCutoffHz: estimatedHz,
      reason:
          'Frekuensi tinggi turun tajam di sekitar $estimatedHz Hz secara konsisten '
          'di ${active.length} dari ${sections.length} bagian lagu yang diperiksa '
          '(selisih maksimal $consistencyHz Hz, langkah pelaporan $bandHz Hz). '
          'Pola seperti ini sering muncul pada audio yang pernah dikompresi (misalnya MP3), '
          'tetapi juga bisa berasal dari proses mastering atau filter rekaman.',
      activeSections: active.length,
      sampledSections: sections.length,
    );
  }

  static CutoffSection analyzeSection(
    Uint8List pcm,
    int sampleRate,
    int channels,
  ) {
    if (sampleRate < 8000 ||
        sampleRate > 192000 ||
        channels < 1 ||
        channels > 8 ||
        pcm.length % (4 * channels) != 0) {
      return const CutoffSection(active: false);
    }
    final samples = pcm.length ~/ (4 * channels);
    if (samples < sampleRate) return const CutoffSection(active: false);
    final data = ByteData.sublistView(pcm);
    var fftSize = 1024;
    while (fftSize < sampleRate / 10) {
      fftSize *= 2;
    }
    final hop = fftSize ~/ 2;
    final availableFrames = (samples - fftSize) ~/ hop + 1;
    final frameCount = math.min(32, availableFrames);
    if (frameCount < 4) return const CutoffSection(active: false);
    final starts = List.generate(
      frameCount,
      (i) => ((availableFrames - 1) * i / (frameCount - 1)).round() * hop,
    );
    final rms = <double>[];
    for (final start in starts) {
      var energy = 0.0;
      for (var i = 0; i < fftSize; i++) {
        for (var ch = 0; ch < channels; ch++) {
          final value = data.getFloat32(
            ((start + i) * channels + ch) * 4,
            Endian.little,
          );
          if (!value.isFinite) return const CutoffSection(active: false);
          energy += value * value;
        }
      }
      rms.add(math.sqrt(energy / (fftSize * channels)));
    }
    final peakRms = rms.reduce(math.max);
    // -70 dBFS absolute gate plus a relative gate 20 dB below the loudest frame.
    final gate = math.max(0.00031623, peakRms * 0.1);
    final activeFrames = List.generate(
      frameCount,
      (i) => i,
    ).where((i) => rms[i] >= gate).toList();
    if (activeFrames.length < math.max(4, frameCount ~/ 2)) {
      return const CutoffSection(active: false);
    }
    final window = Float64List.fromList(
      List.generate(
        fftSize,
        (i) => 0.5 - 0.5 * math.cos(2 * math.pi * i / (fftSize - 1)),
      ),
    );
    final edges = <int>[];
    for (final frame in activeFrames) {
      final power = Float64List(fftSize ~/ 2 + 1);
      // Sum channel power, not samples: antiphase stereo must not cancel.
      for (var ch = 0; ch < channels; ch++) {
        final real = Float64List(fftSize);
        final imaginary = Float64List(fftSize);
        var mean = 0.0;
        for (var i = 0; i < fftSize; i++) {
          real[i] = data.getFloat32(
            ((starts[frame] + i) * channels + ch) * 4,
            Endian.little,
          );
          mean += real[i];
        }
        mean /= fftSize;
        for (var i = 0; i < fftSize; i++) {
          real[i] = (real[i] - mean) * window[i];
        }
        _fft(real, imaginary);
        for (var i = 0; i < power.length; i++) {
          power[i] += real[i] * real[i] + imaginary[i] * imaginary[i];
        }
      }
      final edge = _edge(power, sampleRate, fftSize);
      if (edge != null) edges.add(edge);
    }
    if (edges.length < (activeFrames.length * 0.9).ceil()) {
      return const CutoffSection(active: true);
    }
    edges.sort();
    if (edges.last - edges.first > consistencyHz) {
      return const CutoffSection(active: true);
    }
    return CutoffSection(active: true, cutoffHz: edges[edges.length ~/ 2]);
  }

  static int? _edge(Float64List power, int sampleRate, int fftSize) {
    final bands = Float64List((sampleRate / 2 / bandHz).floor());
    final counts = List.filled(bands.length, 0);
    for (var bin = 1; bin < power.length; bin++) {
      final band = (bin * sampleRate / fftSize / bandHz).floor();
      if (band >= bands.length) break;
      bands[band] += power[bin];
      counts[band]++;
    }
    for (var i = 0; i < bands.length; i++) {
      if (counts[i] > 0) bands[i] /= counts[i];
    }
    final peak = bands.reduce(math.max);
    if (peak <= 0) return null;
    // Search above 2 kHz, leaving >= 1 kHz of observable tail below Nyquist.
    for (var edge = 8; edge + 4 < bands.length; edge++) {
      final pre =
          (bands[edge - 1] +
              bands[edge - 2] +
              bands[edge - 3] +
              bands[edge - 4]) /
          4;
      final post =
          (bands[edge] + bands[edge + 1] + bands[edge + 2] + bands[edge + 3]) /
          4;
      if (pre < peak * 0.001 || pre <= 0 || post > pre / 251.1886) continue;
      // Require an abrupt boundary, allowing at most one 250 Hz filter
      // transition band (-20 dB) when the preceding band stays within -10 dB.
      if (bands[edge] > bands[edge - 1] / 15.8489 ||
          bands[edge - 1] < pre * 0.01 ||
          bands[edge - 2] < pre * 0.1) {
        continue;
      }
      var supported = 0;
      for (var i = 2; i < edge; i++) {
        if (bands[i] > peak * 0.001) supported++;
      }
      if (supported < (edge - 2) * 0.7) continue;
      var tailReturns = false;
      for (var i = edge; i < bands.length - 1; i++) {
        if (bands[i] > pre * 0.01) {
          tailReturns = true;
          break;
        }
      }
      if (!tailReturns) return edge * bandHz;
    }
    return null;
  }

  // Iterative radix-2 Cooley–Tukey FFT, implemented locally without dependencies.
  static void _fft(Float64List real, Float64List imaginary) {
    final n = real.length;
    var j = 0;
    for (var i = 1; i < n; i++) {
      var bit = n >> 1;
      while ((j & bit) != 0) {
        j ^= bit;
        bit >>= 1;
      }
      j ^= bit;
      if (i < j) {
        final value = real[i];
        real[i] = real[j];
        real[j] = value;
      }
    }
    for (var length = 2; length <= n; length <<= 1) {
      final angle = -2 * math.pi / length;
      final stepReal = math.cos(angle);
      final stepImaginary = math.sin(angle);
      for (var start = 0; start < n; start += length) {
        var wr = 1.0;
        var wi = 0.0;
        for (var k = 0; k < length ~/ 2; k++) {
          final a = start + k;
          final b = a + length ~/ 2;
          final tr = wr * real[b] - wi * imaginary[b];
          final ti = wr * imaginary[b] + wi * real[b];
          real[b] = real[a] - tr;
          imaginary[b] = imaginary[a] - ti;
          real[a] += tr;
          imaginary[a] += ti;
          final next = wr * stepReal - wi * stepImaginary;
          wi = wr * stepImaginary + wi * stepReal;
          wr = next;
        }
      }
    }
  }
}
