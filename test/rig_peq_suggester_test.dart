import 'package:audiophile_toolkit/core/models/gear_models.dart';
import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/peq_dsp.dart';
import 'package:audiophile_toolkit/core/services/rig_peq_suggester.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const suggester = RigPeqSuggester();

  test(
    'findMatchingProfiles matches gearName case-insensitively and sorts newest first',
    () {
      const hd600 = GearItem(
        id: 'senn_hd600',
        category: GearCategory.transducer,
        brand: 'Sennheiser',
        model: 'HD 600',
      );
      final profiles = [
        PeqProfile(
          id: 'p_old',
          name: 'HD 600 Lama',
          bands: const [],
          gearName: 'hd 600',
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 2),
        ),
        PeqProfile(
          id: 'p_other',
          name: 'IEM Lain',
          bands: const [],
          gearName: 'Moondrop Chu II',
          createdAt: DateTime.utc(2026, 5, 1),
          updatedAt: DateTime.utc(2026, 5, 1),
        ),
        PeqProfile(
          id: 'p_new',
          name: 'Sennheiser HD 600 Harman',
          bands: const [],
          gearName: 'Sennheiser HD 600',
          createdAt: DateTime.utc(2026, 2, 1),
          updatedAt: DateTime.utc(2026, 6, 1),
        ),
      ];

      final matches = suggester.findMatchingProfiles(profiles, hd600);
      expect(matches.map((p) => p.id).toList(), ['p_new', 'p_old']);
    },
  );

  test(
    'suggestStarterProfile produces Auto-Preamp-safe curves tailored to tuning delta',
    () {
      const brightIem = GearItem(
        id: 'bright_1',
        category: GearCategory.transducer,
        brand: 'Simgot',
        model: 'EA500 LM',
        transducerSpecs: TransducerSpecs(
          formFactor: TransducerFormFactor.iem,
          connector: TransducerConnector.twoPin078,
          tuningProfile: TuningProfile.brightDetail,
        ),
      );
      const neutralIem = GearItem(
        id: 'neutral_1',
        category: GearCategory.transducer,
        brand: 'Truthear',
        model: 'Hexa',
        transducerSpecs: TransducerSpecs(
          formFactor: TransducerFormFactor.iem,
          connector: TransducerConnector.twoPin078,
          tuningProfile: TuningProfile.neutralHarman,
        ),
      );

      final warmDraft = suggester.suggestStarterProfile(
        transducer: brightIem,
        preference: SoundPreference.warmBassy,
        newProfileId: 'draft_warm',
      );
      expect(warmDraft.gearName, 'Simgot EA500 LM');
      expect(warmDraft.targetCurve, 'Warm / Bassy');
      expect(warmDraft.source, contains('Rig Advisor'));
      expect(warmDraft.bands.isNotEmpty, isTrue);
      expect(warmDraft.preampDb, lessThan(0.0));
      expect(PeqDsp.analyzeResponse(warmDraft).hasClippingRisk, isFalse);

      final flatDraft = suggester.suggestStarterProfile(
        transducer: neutralIem,
        preference: SoundPreference.neutralHarman,
        newProfileId: 'draft_flat',
      );
      expect(flatDraft.bands, isEmpty);
      expect(flatDraft.preampDb, 0.0);
    },
  );
}
