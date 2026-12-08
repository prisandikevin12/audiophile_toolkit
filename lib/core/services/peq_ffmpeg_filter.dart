import '../models/peq_models.dart';

/// Builds deterministic FFmpeg `-af` filter graphs for PEQ preview & Converter bake.
class FfmpegPeqFilterBuilder {
  static String? buildFilterGraph(PeqProfile profile) =>
      buildFromParams(preampDb: profile.preampDb, bands: profile.bands);

  static String? buildFromParams({
    required double preampDb,
    required List<PeqBand> bands,
  }) {
    final clauses = <String>[];
    if (preampDb.abs() >= 0.005) {
      clauses.add('volume=${preampDb.toStringAsFixed(3)}dB:precision=double');
    }

    for (final band in bands) {
      if (!band.isActive) continue;
      final fc = _fmt(band.frequencyHz);
      final gain = _fmt(band.gainDb);
      final q = _fmt(band.q);
      switch (band.type) {
        case PeqFilterType.pk:
          clauses.add('equalizer=f=$fc:t=q:w=$q:g=$gain:r=f64');
        case PeqFilterType.lsc:
          clauses.add('lowshelf=f=$fc:t=q:w=$q:g=$gain:p=2:r=f64');
        case PeqFilterType.hsc:
          clauses.add('highshelf=f=$fc:t=q:w=$q:g=$gain:p=2:r=f64');
      }
    }

    if (clauses.isEmpty) return null;
    return clauses.join(',');
  }

  static String _fmt(double value) {
    var text = value.toStringAsFixed(4);
    if (text.contains('.')) {
      while (text.endsWith('0')) {
        text = text.substring(0, text.length - 1);
      }
      if (text.endsWith('.')) {
        text = text.substring(0, text.length - 1);
      }
    }
    return text == '-0' ? '0' : text;
  }
}
