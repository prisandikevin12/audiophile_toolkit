import 'dart:math' as math;
import '../models/peq_models.dart';

class PeqBiquadCoefficients {
  const PeqBiquadCoefficients({
    required this.b0,
    required this.b1,
    required this.b2,
    required this.a0,
    required this.a1,
    required this.a2,
  });

  const PeqBiquadCoefficients.identity()
    : b0 = 1.0,
      b1 = 0.0,
      b2 = 0.0,
      a0 = 1.0,
      a1 = 0.0,
      a2 = 0.0;

  final double b0;
  final double b1;
  final double b2;
  final double a0;
  final double a1;
  final double a2;
}

/// Pure Dart RBJ Audio EQ Cookbook biquad math for magnitude response & headroom.
class PeqDsp {
  static const double defaultSampleRateHz = 48000.0;

  static PeqBiquadCoefficients designBiquad(
    PeqBand band, {
    double sampleRateHz = defaultSampleRateHz,
  }) {
    if (!band.enabled ||
        band.gainDb.abs() < 1e-9 ||
        sampleRateHz <= 0 ||
        band.frequencyHz <= 0 ||
        band.frequencyHz >= sampleRateHz / 2 ||
        band.q <= 0) {
      return const PeqBiquadCoefficients.identity();
    }

    final a = math.pow(10.0, band.gainDb / 40.0).toDouble();
    final w0 = 2.0 * math.pi * band.frequencyHz / sampleRateHz;
    final cosW0 = math.cos(w0);
    final sinW0 = math.sin(w0);
    final alpha = sinW0 / (2.0 * band.q);

    switch (band.type) {
      case PeqFilterType.pk:
        final alphaMulA = alpha * a;
        final alphaDivA = alpha / a;
        return PeqBiquadCoefficients(
          b0: 1.0 + alphaMulA,
          b1: -2.0 * cosW0,
          b2: 1.0 - alphaMulA,
          a0: 1.0 + alphaDivA,
          a1: -2.0 * cosW0,
          a2: 1.0 - alphaDivA,
        );
      case PeqFilterType.lsc:
        final sqrtA2Alpha = 2.0 * math.sqrt(a) * alpha;
        final aPlus1 = a + 1.0;
        final aMinus1 = a - 1.0;
        return PeqBiquadCoefficients(
          b0: a * (aPlus1 - aMinus1 * cosW0 + sqrtA2Alpha),
          b1: 2.0 * a * (aMinus1 - aPlus1 * cosW0),
          b2: a * (aPlus1 - aMinus1 * cosW0 - sqrtA2Alpha),
          a0: aPlus1 + aMinus1 * cosW0 + sqrtA2Alpha,
          a1: -2.0 * (aMinus1 + aPlus1 * cosW0),
          a2: aPlus1 + aMinus1 * cosW0 - sqrtA2Alpha,
        );
      case PeqFilterType.hsc:
        final sqrtA2Alpha = 2.0 * math.sqrt(a) * alpha;
        final aPlus1 = a + 1.0;
        final aMinus1 = a - 1.0;
        return PeqBiquadCoefficients(
          b0: a * (aPlus1 + aMinus1 * cosW0 + sqrtA2Alpha),
          b1: -2.0 * a * (aMinus1 + aPlus1 * cosW0),
          b2: a * (aPlus1 + aMinus1 * cosW0 - sqrtA2Alpha),
          a0: aPlus1 - aMinus1 * cosW0 + sqrtA2Alpha,
          a1: 2.0 * (aMinus1 - aPlus1 * cosW0),
          a2: aPlus1 - aMinus1 * cosW0 - sqrtA2Alpha,
        );
    }
  }

  /// Numerically stable squared-magnitude evaluation using phi = sin^2(pi*f/fs).
  static double magnitudeDbAt(
    PeqBiquadCoefficients c,
    double frequencyHz, {
    double sampleRateHz = defaultSampleRateHz,
  }) {
    if (sampleRateHz <= 0 ||
        frequencyHz <= 0 ||
        frequencyHz >= sampleRateHz / 2) {
      return 0.0;
    }

    final sinHalfW = math.sin(math.pi * frequencyHz / sampleRateHz);
    final phi = sinHalfW * sinHalfW;

    final bSum = c.b0 + c.b1 + c.b2;
    final aSum = c.a0 + c.a1 + c.a2;

    final num =
        bSum * bSum -
        4.0 * (c.b0 * c.b1 + 4.0 * c.b0 * c.b2 + c.b1 * c.b2) * phi +
        16.0 * c.b0 * c.b2 * phi * phi;
    final den =
        aSum * aSum -
        4.0 * (c.a0 * c.a1 + 4.0 * c.a0 * c.a2 + c.a1 * c.a2) * phi +
        16.0 * c.a0 * c.a2 * phi * phi;

    if (num <= 0 || den <= 0) return 0.0;
    return 10.0 * (math.log(num / den) / math.ln10);
  }

  static List<double> sampleLogFrequencies({
    double minHz = PeqBand.minFrequencyHz,
    double maxHz = PeqBand.maxFrequencyHz,
    int count = 256,
  }) {
    if (count < 2) {
      throw ArgumentError.value(count, 'count', 'Minimal 2 titik frekuensi.');
    }
    if (minHz <= 0 || maxHz <= minHz) {
      throw ArgumentError('Rentang frekuensi harus positif dengan min < max.');
    }
    final logMin = math.log(minHz);
    final logSpan = math.log(maxHz) - logMin;
    return List<double>.generate(
      count,
      (i) => math.exp(logMin + logSpan * (i / (count - 1))),
      growable: false,
    );
  }

  static double evaluateEqGainAt(
    List<PeqBand> bands,
    double frequencyHz, {
    double sampleRateHz = defaultSampleRateHz,
  }) {
    var totalDb = 0.0;
    for (final band in bands) {
      if (!band.enabled || band.gainDb.abs() < 1e-9) continue;
      final coeffs = designBiquad(band, sampleRateHz: sampleRateHz);
      totalDb += magnitudeDbAt(coeffs, frequencyHz, sampleRateHz: sampleRateHz);
    }
    return totalDb;
  }

  static List<PeqCurvePoint> evaluateCurve(
    PeqProfile profile, {
    double sampleRateHz = defaultSampleRateHz,
    int pointCount = 256,
  }) {
    final freqs = sampleLogFrequencies(count: pointCount);
    final coeffsList = <PeqBiquadCoefficients>[
      for (final band in profile.bands)
        if (band.enabled && band.gainDb.abs() >= 1e-9)
          designBiquad(band, sampleRateHz: sampleRateHz),
    ];

    return List<PeqCurvePoint>.generate(freqs.length, (i) {
      final f = freqs[i];
      var eqDb = 0.0;
      for (final coeffs in coeffsList) {
        eqDb += magnitudeDbAt(coeffs, f, sampleRateHz: sampleRateHz);
      }
      return PeqCurvePoint(
        frequencyHz: f,
        eqGainDb: eqDb,
        combinedGainDb: eqDb + profile.preampDb,
      );
    }, growable: false);
  }

  static PeqResponseMetrics analyzeResponse(
    PeqProfile profile, {
    double sampleRateHz = defaultSampleRateHz,
    int pointCount = 256,
  }) {
    final coeffsList = <PeqBiquadCoefficients>[
      for (final band in profile.bands)
        if (band.enabled && band.gainDb.abs() >= 1e-9)
          designBiquad(band, sampleRateHz: sampleRateHz),
    ];

    // Evaluate both the log grid and each active band's center frequency so
    // narrow high-Q peaks falling between grid samples are always captured.
    final probeFreqs = <double>[
      ...sampleLogFrequencies(count: pointCount),
      for (final band in profile.bands)
        if (band.isActive)
          band.frequencyHz.clamp(
            PeqBand.minFrequencyHz,
            PeqBand.maxFrequencyHz,
          ),
    ];

    var peakEqDb = 0.0;
    var peakCombinedDb = profile.preampDb;
    var minCombinedDb = profile.preampDb;

    for (final f in probeFreqs) {
      var eqDb = 0.0;
      for (final coeffs in coeffsList) {
        eqDb += magnitudeDbAt(coeffs, f, sampleRateHz: sampleRateHz);
      }
      if (eqDb > peakEqDb) peakEqDb = eqDb;
      final combined = eqDb + profile.preampDb;
      if (combined > peakCombinedDb) peakCombinedDb = combined;
      if (combined < minCombinedDb) minCombinedDb = combined;
    }

    return PeqResponseMetrics(
      peakEqBoostDb: peakEqDb,
      peakCombinedDb: peakCombinedDb,
      minCombinedDb: minCombinedDb,
      recommendedPreampDb: computeAutoPreampDb(peakEqDb),
    );
  }

  static double computeAutoPreampDb(double peakEqBoostDb) {
    if (peakEqBoostDb <= 0.0) return 0.0;
    final roundedTenths = (peakEqBoostDb * 10.0 - 1e-9).ceil() / 10.0;
    return -roundedTenths;
  }
}
