import 'dart:math' as math;
import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/peq_dsp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PeqDsp RBJ biquad math', () {
    test(
      'PK band hits exact gain at Fc, ~0 dB far away, and +3 dB at BW edges',
      () {
        const band = PeqBand(
          id: 'b1',
          type: PeqFilterType.pk,
          frequencyHz: 1000.0,
          gainDb: 6.0,
          q: 1.414,
        );
        final coeffs = PeqDsp.designBiquad(band);
        expect(PeqDsp.magnitudeDbAt(coeffs, 1000.0), closeTo(6.0, 1e-4));
        expect(PeqDsp.magnitudeDbAt(coeffs, 20.0), closeTo(0.0, 0.02));
        expect(PeqDsp.magnitudeDbAt(coeffs, 20000.0), closeTo(0.0, 0.05));

        // Half-gain (-3 dB from +6 dB peak) bandwidth around Fc = 1 kHz, Q = sqrt(2):
        // f_low ~ 707 Hz, f_high ~ 1414 Hz (slightly bilinear-warped at 48 kHz).
        final lowEdge = PeqDsp.magnitudeDbAt(coeffs, 707.1);
        final highEdge = PeqDsp.magnitudeDbAt(coeffs, 1414.2);
        expect(lowEdge, closeTo(3.0, 0.35));
        expect(highEdge, closeTo(3.0, 0.35));
      },
    );

    test(
      'LSC band approaches full gain at sub-bass, half gain at Fc, 0 dB high',
      () {
        const band = PeqBand(
          id: 'b1',
          type: PeqFilterType.lsc,
          frequencyHz: 105.0,
          gainDb: 5.5,
          q: PeqBand.defaultShelfQ,
        );
        final coeffs = PeqDsp.designBiquad(band);
        expect(PeqDsp.magnitudeDbAt(coeffs, 20.0), closeTo(5.5, 0.25));
        expect(PeqDsp.magnitudeDbAt(coeffs, 105.0), closeTo(2.75, 0.05));
        expect(PeqDsp.magnitudeDbAt(coeffs, 10000.0), closeTo(0.0, 0.02));
      },
    );

    test(
      'HSC band stays flat low, half gain at Fc, and approaches gain high',
      () {
        const band = PeqBand(
          id: 'b1',
          type: PeqFilterType.hsc,
          frequencyHz: 8000.0,
          gainDb: -4.0,
          q: PeqBand.defaultShelfQ,
        );
        final coeffs = PeqDsp.designBiquad(band);
        expect(PeqDsp.magnitudeDbAt(coeffs, 100.0), closeTo(0.0, 0.02));
        expect(PeqDsp.magnitudeDbAt(coeffs, 8000.0), closeTo(-2.0, 0.1));
        expect(PeqDsp.magnitudeDbAt(coeffs, 20000.0), closeTo(-3.9, 0.35));
      },
    );

    test('disabled bands contribute 0.0 dB', () {
      const band = PeqBand(
        id: 'b1',
        enabled: false,
        type: PeqFilterType.pk,
        frequencyHz: 1000.0,
        gainDb: 8.0,
        q: 1.0,
      );
      expect(PeqDsp.evaluateEqGainAt([band], 1000.0), 0.0);
    });

    test(
      'detects clipping risk including narrow high-Q peaks and computes auto-preamp',
      () {
        final now = DateTime.utc(2026, 12, 8);
        final profile = PeqProfile(
          id: 'p1',
          name: 'Narrow Boost',
          preampDb: 0.0,
          bands: const [
            PeqBand(
              id: 'b1',
              type: PeqFilterType.pk,
              frequencyHz: 3127.0,
              gainDb: 5.33,
              q: 15.0,
            ),
            PeqBand(
              id: 'b2',
              type: PeqFilterType.lsc,
              frequencyHz: 90.0,
              gainDb: 2.0,
              q: 0.71,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        );

        final metrics = PeqDsp.analyzeResponse(profile);
        expect(metrics.hasClippingRisk, isTrue);
        expect(metrics.peakEqBoostDb, greaterThanOrEqualTo(5.33 - 1e-3));
        expect(metrics.clippingExcessDb, closeTo(metrics.peakCombinedDb, 1e-9));
        expect(metrics.recommendedPreampDb, lessThanOrEqualTo(-5.4));

        final safeProfile = profile.copyWith(
          preampDb: metrics.recommendedPreampDb,
        );
        final safeMetrics = PeqDsp.analyzeResponse(safeProfile);
        expect(safeMetrics.hasClippingRisk, isFalse);
        expect(safeMetrics.peakCombinedDb, lessThanOrEqualTo(0.0));

        final curve = PeqDsp.evaluateCurve(safeProfile, pointCount: 256);
        expect(curve.length, 256);
        expect(curve.first.frequencyHz, closeTo(20.0, 1e-6));
        expect(curve.last.frequencyHz, closeTo(20000.0, 1e-6));
        for (final pt in curve) {
          expect(
            pt.combinedGainDb,
            closeTo(pt.eqGainDb + safeProfile.preampDb, 1e-9),
          );
        }
        expect(math.log(curve[128].frequencyHz), greaterThan(math.log(20.0)));
      },
    );
  });
}
