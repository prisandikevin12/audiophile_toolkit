import '../models/gear_models.dart';
import '../models/peq_models.dart';
import 'peq_dsp.dart';

class RigPeqSuggester {
  const RigPeqSuggester();

  List<PeqProfile> findMatchingProfiles(
    List<PeqProfile> existingProfiles,
    GearItem transducer,
  ) {
    final fullKey = transducer.displayName.trim().toLowerCase();
    final modelKey = transducer.model.trim().toLowerCase();
    final matches = [
      for (final profile in existingProfiles)
        if (_matchesGear(profile.gearName, fullKey, modelKey)) profile,
    ];
    matches.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return List<PeqProfile>.unmodifiable(matches);
  }

  bool _matchesGear(String? gearName, String fullKey, String modelKey) {
    final normalized = gearName?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return false;
    return normalized == fullKey ||
        normalized == modelKey ||
        normalized.contains(fullKey) ||
        fullKey.contains(normalized);
  }

  PeqProfile suggestStarterProfile({
    required GearItem transducer,
    GearItem? eartipFilter,
    required SoundPreference preference,
    required String newProfileId,
    DateTime? now,
  }) {
    final ts = (now ?? DateTime.now()).toUtc();
    final effectiveTuning = _inferBaseTuning(transducer);
    final tipTendency = eartipFilter?.eartipFilterSpecs?.acousticTendency;

    final bands = _buildTargetDeltaBands(
      baseTuning: effectiveTuning,
      preference: preference,
      tipTendency: tipTendency,
    );

    final draft = PeqProfile(
      id: newProfileId,
      name: '${transducer.displayName} — ${preference.label}',
      preampDb: 0.0,
      bands: bands,
      gearName: transducer.displayName,
      targetCurve: preference.label,
      source: 'Rig Advisor (Saran Awal)',
      notes:
          'Saran awal ringan berbasis karakter "${effectiveTuning?.label ?? 'Umum'}". '
          'Sesuaikan selera Anda atau impor kurva presisi AutoEQ/Squiglink (.txt).',
      createdAt: ts,
      updatedAt: ts,
    );

    final metrics = PeqDsp.analyzeResponse(draft);
    final autoPreamp = PeqDsp.computeAutoPreampDb(metrics.peakEqBoostDb);
    return draft.copyWith(preampDb: autoPreamp);
  }

  TuningProfile? _inferBaseTuning(GearItem transducer) {
    final explicit = transducer.transducerSpecs?.tuningProfile;
    if (explicit != null) return explicit;
    return switch (transducer.archetype) {
      GearArchetype.planarHeadphone ||
      GearArchetype.highZDynamicHeadphone => TuningProfile.neutralHarman,
      GearArchetype.singleDdIem ||
      GearArchetype.lowZDynamicHeadphone => TuningProfile.warmBassy,
      _ => null,
    };
  }

  List<PeqBand> _buildTargetDeltaBands({
    TuningProfile? baseTuning,
    required SoundPreference preference,
    AcousticTendency? tipTendency,
  }) {
    final bands = <PeqBand>[];
    var idx = 1;
    void addBand(PeqFilterType type, double fc, double gain, double q) {
      bands.add(
        PeqBand(
          id: 'band_${idx++}',
          enabled: true,
          type: type,
          frequencyHz: fc,
          gainDb: gain,
          q: q,
        ),
      );
    }

    switch (preference) {
      case SoundPreference.neutralHarman:
        switch (baseTuning) {
          case TuningProfile.warmBassy || TuningProfile.dark:
            addBand(PeqFilterType.lsc, 110.0, -2.5, 0.71);
            addBand(PeqFilterType.pk, 2800.0, 2.0, 1.20);
            if (baseTuning == TuningProfile.dark) {
              addBand(PeqFilterType.hsc, 8500.0, 2.0, 0.71);
            }
          case TuningProfile.brightDetail:
            addBand(PeqFilterType.lsc, 100.0, 2.0, 0.71);
            addBand(PeqFilterType.hsc, 7500.0, -2.5, 0.71);
          case TuningProfile.vShape || TuningProfile.uShape:
            addBand(PeqFilterType.lsc, 105.0, -2.0, 0.71);
            addBand(PeqFilterType.pk, 1600.0, 2.5, 1.00);
          case TuningProfile.vocalForward:
            addBand(PeqFilterType.pk, 2000.0, -2.0, 1.10);
            addBand(PeqFilterType.lsc, 90.0, 1.5, 0.71);
          case TuningProfile.neutralHarman || null:
            break;
        }
      case SoundPreference.warmBassy:
        switch (baseTuning) {
          case TuningProfile.warmBassy || TuningProfile.dark:
            break;
          case TuningProfile.brightDetail:
            addBand(PeqFilterType.lsc, 105.0, 3.5, 0.71);
            addBand(PeqFilterType.pk, 3500.0, -2.0, 1.40);
            addBand(PeqFilterType.hsc, 8000.0, -2.5, 0.71);
          case TuningProfile.neutralHarman || TuningProfile.vocalForward:
            addBand(PeqFilterType.lsc, 105.0, 3.0, 0.71);
            addBand(PeqFilterType.hsc, 8500.0, -1.5, 0.71);
          case TuningProfile.vShape || TuningProfile.uShape:
            addBand(PeqFilterType.lsc, 110.0, 1.5, 0.71);
            addBand(PeqFilterType.hsc, 8000.0, -2.0, 0.71);
          case null:
            addBand(PeqFilterType.lsc, 105.0, 3.0, 0.71);
        }
      case SoundPreference.vocalForward:
        switch (baseTuning) {
          case TuningProfile.vocalForward:
            break;
          case TuningProfile.vShape || TuningProfile.uShape:
            addBand(PeqFilterType.pk, 150.0, -2.0, 0.80);
            addBand(PeqFilterType.pk, 1800.0, 2.5, 1.00);
            addBand(PeqFilterType.hsc, 9000.0, -1.5, 0.71);
          case TuningProfile.warmBassy || TuningProfile.dark:
            addBand(PeqFilterType.pk, 180.0, -2.0, 0.80);
            addBand(PeqFilterType.pk, 2200.0, 3.0, 1.10);
          case TuningProfile.brightDetail:
            addBand(PeqFilterType.pk, 1800.0, 2.0, 1.10);
            addBand(PeqFilterType.hsc, 8500.0, -2.5, 0.71);
          case TuningProfile.neutralHarman || null:
            addBand(PeqFilterType.pk, 2000.0, 2.5, 1.10);
        }
      case SoundPreference.brightDetail:
        switch (baseTuning) {
          case TuningProfile.brightDetail:
            break;
          case TuningProfile.warmBassy || TuningProfile.dark:
            addBand(PeqFilterType.lsc, 105.0, -2.0, 0.71);
            addBand(PeqFilterType.hsc, 6500.0, 3.0, 0.71);
          case TuningProfile.neutralHarman ||
              TuningProfile.vocalForward ||
              TuningProfile.vShape ||
              TuningProfile.uShape ||
              null:
            addBand(PeqFilterType.hsc, 7500.0, 2.5, 0.71);
        }
      case SoundPreference.vShape:
        switch (baseTuning) {
          case TuningProfile.vShape || TuningProfile.uShape:
            break;
          case TuningProfile.neutralHarman ||
              TuningProfile.vocalForward ||
              null:
            addBand(PeqFilterType.lsc, 100.0, 3.0, 0.71);
            addBand(PeqFilterType.pk, 1500.0, -1.5, 1.00);
            addBand(PeqFilterType.hsc, 7500.0, 2.5, 0.71);
          case TuningProfile.warmBassy || TuningProfile.dark:
            addBand(PeqFilterType.lsc, 95.0, 1.5, 0.71);
            addBand(PeqFilterType.hsc, 7500.0, 3.0, 0.71);
          case TuningProfile.brightDetail:
            addBand(PeqFilterType.lsc, 100.0, 3.5, 0.71);
        }
    }

    // Gentle compensation note if an already-present eartip tends opposite to target.
    if (tipTendency == AcousticTendency.trebleDamping &&
        preference == SoundPreference.brightDetail) {
      addBand(PeqFilterType.hsc, 9000.0, 1.0, 0.71);
    }

    return List<PeqBand>.unmodifiable(bands);
  }
}
