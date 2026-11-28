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
      bytes.setFloat32((i * channels + ch) * 4,
          block[i % size] * (ch == 0 ? 1 : -1), Endian.little);
    }
  }
  return bytes.buffer.asUint8List();
}
