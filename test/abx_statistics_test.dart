import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/abx_statistics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AbxStatistics.binomialPValue', () {
    test('matches exact one-tailed binomial reference values', () {
      expect(AbxStatistics.binomialPValue(5, 10), closeTo(638 / 1024, 1e-12));
      expect(AbxStatistics.binomialPValue(9, 10), closeTo(11 / 1024, 1e-12));
      expect(AbxStatistics.binomialPValue(10, 10), closeTo(1 / 1024, 1e-12));
      expect(
        AbxStatistics.binomialPValue(12, 16),
        closeTo(2517 / 65536, 1e-12),
      );
      expect(AbxStatistics.binomialPValue(13, 16), closeTo(697 / 65536, 1e-12));
      expect(AbxStatistics.binomialPValue(16, 16), closeTo(1 / 65536, 1e-12));
      expect(
        AbxStatistics.binomialPValue(15, 20),
        closeTo(21700 / 1048576, 1e-12),
      );
      expect(AbxStatistics.binomialPValue(0, 10), 1.0);
    });

    test('handles large n (> 1020) without BigInt-to-double overflow', () {
      final pHalf = AbxStatistics.binomialPValue(600, 1200);
      expect(pHalf.isFinite, isTrue);
      expect(pHalf, closeTo(0.5115, 0.005));

      final pPerfect = AbxStatistics.binomialPValue(1200, 1200);
      expect(pPerfect.isFinite, isTrue);
      expect(pPerfect, 0.0);
    });

    test('throws ArgumentError for invalid counts', () {
      expect(() => AbxStatistics.binomialPValue(0, 0), throwsArgumentError);
      expect(() => AbxStatistics.binomialPValue(-1, 10), throwsArgumentError);
      expect(() => AbxStatistics.binomialPValue(11, 10), throwsArgumentError);
    });
  });

  group('AbxStatistics formatting & interpretation', () {
    test('formats p-values conservatively', () {
      expect(AbxStatistics.formatPValue(1 / 65536), '< 0.0001');
      expect(AbxStatistics.formatPValue(697 / 65536), '0.0106');
      expect(AbxStatistics.formatPValue(0.5), '0.5000');
    });

    test(
      'maps significance tiers to conservative Indonesian interpretations',
      () {
        final strong = AbxStatistics.interpret(0.002);
        expect(strong.level, AbxSignificanceLevel.strong);
        expect(strong.headline, contains('p < 0,01'));
        expect(strong.disclaimer, AbxStatistics.scientificDisclaimer);

        final moderate = AbxStatistics.interpret(0.0384);
        expect(moderate.level, AbxSignificanceLevel.moderate);
        expect(moderate.headline, contains('p < 0,05'));

        final suggestive = AbxStatistics.interpret(0.075);
        expect(suggestive.level, AbxSignificanceLevel.suggestive);
        expect(suggestive.headline, contains('p >= 0,05'));

        final none = AbxStatistics.interpret(0.623);
        expect(none.level, AbxSignificanceLevel.none);
        expect(none.disclaimer, contains('tidak membuktikan'));
      },
    );

    test('formatAbxReport builds structured Indonesian report', () {
      final result = AbxResult(
        trials: const [
          AbxTrial(
            roundNumber: 1,
            actualX: AbxSource.a,
            guess: AbxSource.a,
            playedX: true,
          ),
          AbxTrial(
            roundNumber: 2,
            actualX: AbxSource.b,
            guess: AbxSource.a,
            playedX: true,
          ),
        ],
        correctCount: 1,
        totalCount: 2,
        pValue: 0.75,
        interpretation: AbxStatistics.interpret(0.75),
        revealedInfo: const AbxRevealedPairInfo(
          trackA: AudioFileInfo(
            path: '/music/master.flac',
            codec: 'flac',
            sampleRateHz: 48000,
            bitDepth: 24,
            channels: 2,
            durationMs: 120000,
          ),
          trackB: AudioFileInfo(
            path: '/tmp/quick_b.mp3',
            codec: 'mp3',
            sampleRateHz: 48000,
            bitrateBps: 128000,
            channels: 2,
            durationMs: 120000,
          ),
          mode: AbxSetupMode.quickCompare,
          quickComparePreset: AbxQuickComparePreset(
            format: AudioOutputFormat.mp3,
            bitrateKbps: 128,
          ),
          loudnessReport: AbxLoudnessReport(
            applied: true,
            sourceALufs: -14.2,
            sourceBLufs: -14.8,
            gainADb: -0.6,
            gainBDb: 0.0,
            initialDeltaLu: 0.6,
          ),
          loopSegment: AbxLoopSegment(startMs: 10000, endMs: 25000),
          targetSampleRateHz: 48000,
          effectiveDurationMs: 15000,
        ),
        completedAt: DateTime(2026, 12, 8),
      );

      final report = formatAbxReport(result);
      expect(report, contains('Skor: 1 / 2 (50.0%)'));
      expect(report, contains('0.7500'));
      expect(report, contains('Uji Cepat dari 1 File (MP3 128 kbps)'));
      expect(report, contains('Segmen Loop: 00:10 - 00:25'));
      expect(
        report,
        contains('Loudness Matching: Aktif (selisih awal 0.60 LU'),
      );
      expect(report, contains('Track A: master.flac | FLAC (Lossless)'));
      expect(report, contains('Track B: quick_b.mp3 | MP3 (Lossy)'));
      expect(report, contains('Ronde 1: X = A | Jawaban = A | Benar'));
      expect(report, contains('Ronde 2: X = B | Jawaban = A | Salah'));
    });
  });
}
