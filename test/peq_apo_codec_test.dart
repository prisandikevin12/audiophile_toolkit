import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/peq_apo_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PeqApoCodec', () {
    test(
      'parses AutoEQ / Squiglink sample with BOM, comments, and OFF bands',
      () {
        const sample =
            '\uFEFF'
            '# AutoEQ Moondrop Blessing 3\n'
            'Preamp: -4.2 dB\n'
            'Filter 1: ON PK Fc 105 Hz Gain 4.2 dB Q 0.71\n'
            'Filter 2: ON LSC Fc 80 Hz Gain 2.5 dB Q 0.70\n'
            'Filter 3: OFF HSC Fc 10000 Hz Gain -1.5 dB Q 0.71\n'
            'Filter 4: OFF None\n';

        final parsed = PeqApoCodec.parse(sample);
        expect(parsed.warnings, isEmpty);
        expect(parsed.preampDb, closeTo(-4.2, 1e-6));
        expect(parsed.bands.length, 3);

        expect(parsed.bands[0].enabled, isTrue);
        expect(parsed.bands[0].type, PeqFilterType.pk);
        expect(parsed.bands[0].frequencyHz, 105.0);
        expect(parsed.bands[0].gainDb, 4.2);
        expect(parsed.bands[0].q, 0.71);

        expect(parsed.bands[1].type, PeqFilterType.lsc);
        expect(parsed.bands[2].enabled, isFalse);
        expect(parsed.bands[2].type, PeqFilterType.hsc);
      },
    );

    test(
      'handles PEQ alias, comma decimals, and defaults missing LS/HS Q to 0.7071',
      () {
        const text = '''
Preamp: -3,5 dB
Filter 1: ON PEQ Fc 1000 Hz Gain -2,5 dB Q 1,41
Filter 2: ON LS Fc 105 Hz Gain 3,0 dB
Filter 3: ON HS 12dB Fc 9500 Hz Gain 2,0 dB
''';

        final parsed = PeqApoCodec.parse(text);
        expect(parsed.warnings, isEmpty);
        expect(parsed.preampDb, closeTo(-3.5, 1e-6));
        expect(parsed.bands.length, 3);
        expect(parsed.bands[0].type, PeqFilterType.pk);
        expect(parsed.bands[0].q, closeTo(1.41, 1e-6));
        expect(parsed.bands[1].type, PeqFilterType.lsc);
        expect(parsed.bands[1].q, closeTo(PeqBand.defaultShelfQ, 1e-6));
        expect(parsed.bands[2].type, PeqFilterType.hsc);
        expect(parsed.bands[2].q, closeTo(PeqBand.defaultShelfQ, 1e-6));
      },
    );

    test(
      'reports unsupported directives and filter types as non-fatal warnings',
      () {
        const text = '''
Preamp: -2.0 dB
Channel: L
GraphicEQ: 25 0; 40 1.2
Filter 1: ON LPQ Fc 12000 Hz Q 0.7
Filter 2: ON PK Fc 1000 Hz Gain 2.0 dB Q 1.0
''';

        final parsed = PeqApoCodec.parse(text);
        expect(parsed.hasWarnings, isTrue);
        expect(parsed.warnings.length, 3);
        expect(parsed.bands.length, 1);
        expect(parsed.bands.single.frequencyHz, 1000.0);
      },
    );

    test('round-trips serialize -> parse cleanly', () {
      final now = DateTime.utc(2026, 12, 8);
      final profile = PeqProfile(
        id: 'p1',
        name: 'Round Trip',
        preampDb: -5.4,
        bands: const [
          PeqBand(
            id: 'b1',
            enabled: true,
            type: PeqFilterType.lsc,
            frequencyHz: 105.5,
            gainDb: 3.5,
            q: 0.7071,
          ),
          PeqBand(
            id: 'b2',
            enabled: false,
            type: PeqFilterType.pk,
            frequencyHz: 3200.0,
            gainDb: -4.0,
            q: 2.5,
          ),
          PeqBand(
            id: 'b3',
            enabled: true,
            type: PeqFilterType.hsc,
            frequencyHz: 9000.0,
            gainDb: 2.25,
            q: 0.71,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final exported = PeqApoCodec.serialize(profile);
      expect(exported, contains('Preamp: -5.4 dB'));
      expect(
        exported,
        contains('Filter 1: ON LSC Fc 105.5 Hz Gain 3.5 dB Q 0.7071'),
      );
      expect(
        exported,
        contains('Filter 2: OFF PK Fc 3200 Hz Gain -4.0 dB Q 2.50'),
      );

      final reimported = PeqApoCodec.parse(exported);
      expect(reimported.warnings, isEmpty);
      expect(reimported.preampDb, closeTo(profile.preampDb, 1e-6));
      expect(reimported.bands.length, profile.bands.length);
      for (var i = 0; i < profile.bands.length; i++) {
        expect(reimported.bands[i].enabled, profile.bands[i].enabled);
        expect(reimported.bands[i].type, profile.bands[i].type);
        expect(
          reimported.bands[i].frequencyHz,
          closeTo(profile.bands[i].frequencyHz, 1e-4),
        );
        expect(
          reimported.bands[i].gainDb,
          closeTo(profile.bands[i].gainDb, 1e-4),
        );
        expect(reimported.bands[i].q, closeTo(profile.bands[i].q, 1e-4));
      }
    });
  });
}
