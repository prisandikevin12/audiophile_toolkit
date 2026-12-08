import 'dart:math' as math;
import 'dart:typed_data';

// Independent additive synthesis: equally spaced tones with random phases.
Uint8List signal(int cutoff, {int rate = 48000, int channels = 1}) {
  const size = 2048;
  final block = Float64List(size);
  final random = math.Random(42);
  for (var bin = 1; bin * rate / size < cutoff - 30; bin++) {
    final phase = random.nextDouble() * 2 * math.pi;
    final step = 2 * math.pi * bin / size;
    for (var i = 0; i < size; i++) {
      block[i] += math.cos(step * i + phase) * 0.005;
    }
  }
  final bytes = ByteData(rate * 2 * channels * 4);
  for (var i = 0; i < rate * 2; i++) {
    for (var ch = 0; ch < channels; ch++) {
      bytes.setFloat32(
        (i * channels + ch) * 4,
        block[i % size] * (ch == 0 ? 1 : -1),
        Endian.little,
      );
    }
  }
  return bytes.buffer.asUint8List();
}

// Deterministic 2-channel broadband multitone with independent L/R phases.
// Supports optional -3 dB/oct pink spectral tilt and optional sharp cutoff.
Uint8List broadbandStereoSignal({
  int rate = 48000,
  int seconds = 2,
  int? cutoffHz,
  bool pinkTilt = false,
  int? transitionBandHz,
}) {
  const size = 2048;
  final blockL = Float64List(size);
  final blockR = Float64List(size);
  final rngL = math.Random(42);
  final rngR = math.Random(99);
  final maxFreq = cutoffHz != null ? cutoffHz - 30.0 : (rate / 2) - 30.0;
  for (var bin = 1; bin * rate / size < maxFreq; bin++) {
    final freq = bin * rate / size;
    var amp = pinkTilt ? (0.04 / math.sqrt(freq / 100.0)) : 0.005;
    if (cutoffHz != null &&
        transitionBandHz != null &&
        freq >= cutoffHz - transitionBandHz) {
      // Simulate a -16 dB single-band encoder low-pass transition shoulder.
      amp *= 0.1585;
    }
    final phaseL = rngL.nextDouble() * 2 * math.pi;
    final phaseR = rngR.nextDouble() * 2 * math.pi;
    final step = 2 * math.pi * bin / size;
    for (var i = 0; i < size; i++) {
      blockL[i] += math.cos(step * i + phaseL) * amp;
      blockR[i] += math.cos(step * i + phaseR) * amp;
    }
  }
  final totalSamples = rate * seconds;
  final bytes = ByteData(totalSamples * 2 * 4);
  for (var i = 0; i < totalSamples; i++) {
    bytes.setFloat32((i * 2) * 4, blockL[i % size], Endian.little);
    bytes.setFloat32((i * 2 + 1) * 4, blockR[i % size], Endian.little);
  }
  return bytes.buffer.asUint8List();
}

// Deterministic broadband signal shaped by a gentle Butterworth-like roll-off.
Uint8List gradualRolloffSignal({
  required double cornerHz,
  required int order,
  int rate = 48000,
  int seconds = 2,
}) {
  const size = 2048;
  final blockL = Float64List(size);
  final blockR = Float64List(size);
  final rngL = math.Random(42);
  final rngR = math.Random(99);
  for (var bin = 1; bin * rate / size < (rate / 2) - 30; bin++) {
    final freq = bin * rate / size;
    final ratio = freq / cornerHz;
    final amp = 0.005 / math.sqrt(1 + math.pow(ratio, order * 2));
    final phaseL = rngL.nextDouble() * 2 * math.pi;
    final phaseR = rngR.nextDouble() * 2 * math.pi;
    final step = 2 * math.pi * bin / size;
    for (var i = 0; i < size; i++) {
      blockL[i] += math.cos(step * i + phaseL) * amp;
      blockR[i] += math.cos(step * i + phaseR) * amp;
    }
  }
  final totalSamples = rate * seconds;
  final bytes = ByteData(totalSamples * 2 * 4);
  for (var i = 0; i < totalSamples; i++) {
    bytes.setFloat32((i * 2) * 4, blockL[i % size], Endian.little);
    bytes.setFloat32((i * 2 + 1) * 4, blockR[i % size], Endian.little);
  }
  return bytes.buffer.asUint8List();
}

// Sparse harmonic comb stopping at cutoffHz; must stay Inconclusive.
Uint8List sparseTonalSignal({
  int cutoffHz = 16000,
  int rate = 48000,
  int seconds = 2,
}) {
  const size = 2048;
  final block = Float64List(size);
  final rng = math.Random(7);
  for (var bin = 20; bin * rate / size < cutoffHz; bin += 20) {
    final phase = rng.nextDouble() * 2 * math.pi;
    final step = 2 * math.pi * bin / size;
    for (var i = 0; i < size; i++) {
      block[i] += math.cos(step * i + phase) * 0.03;
    }
  }
  final totalSamples = rate * seconds;
  final bytes = ByteData(totalSamples * 4);
  for (var i = 0; i < totalSamples; i++) {
    bytes.setFloat32(i * 4, block[i % size], Endian.little);
  }
  return bytes.buffer.asUint8List();
}
