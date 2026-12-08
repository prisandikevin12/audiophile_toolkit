import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/peq_ffmpeg_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FfmpegPeqFilterBuilder', () {
    test(
      'returns null when preamp is 0 and no active non-zero bands exist',
      () {
        final now = DateTime.utc(2026, 12, 8);
        final flat = PeqProfile(
          id: 'flat',
          name: 'Flat',
          preampDb: 0.0,
          bands: const [
            PeqBand(
              id: 'b1',
              enabled: false,
              type: PeqFilterType.pk,
              frequencyHz: 1000.0,
              gainDb: 5.0,
              q: 1.0,
            ),
            PeqBand(
              id: 'b2',
              enabled: true,
              type: PeqFilterType.lsc,
              frequencyHz: 100.0,
              gainDb: 0.0,
              q: 0.71,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        );

        expect(FfmpegPeqFilterBuilder.buildFilterGraph(flat), isNull);
      },
    );

    test(
      'builds deterministic double-precision filter graph skipping disabled/0 dB bands',
      () {
        final now = DateTime.utc(2026, 12, 8);
        final profile = PeqProfile(
          id: 'peq1',
          name: 'Test',
          preampDb: -4.2,
          bands: const [
            PeqBand(
              id: 'b1',
              enabled: true,
              type: PeqFilterType.lsc,
              frequencyHz: 105.0,
              gainDb: 4.2,
              q: 0.71,
            ),
            PeqBand(
              id: 'b2',
              enabled: false,
              type: PeqFilterType.pk,
              frequencyHz: 500.0,
              gainDb: -3.0,
              q: 1.5,
            ),
            PeqBand(
              id: 'b3',
              enabled: true,
              type: PeqFilterType.pk,
              frequencyHz: 3000.0,
              gainDb: -2.5,
              q: 2.0,
            ),
            PeqBand(
              id: 'b4',
              enabled: true,
              type: PeqFilterType.hsc,
              frequencyHz: 9500.0,
              gainDb: 1.75,
              q: 0.7071,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        );

        final graph = FfmpegPeqFilterBuilder.buildFilterGraph(profile);
        expect(
          graph,
          'volume=-4.200dB:precision=double,'
          'lowshelf=f=105:t=q:w=0.71:g=4.2:p=2:r=f64,'
          'equalizer=f=3000:t=q:w=2:g=-2.5:r=f64,'
          'highshelf=f=9500:t=q:w=0.7071:g=1.75:p=2:r=f64',
        );
      },
    );
  });
}
