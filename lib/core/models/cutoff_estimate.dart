/// A spectral observation, never a verdict about a recording's provenance.
class CutoffEstimate {
  const CutoffEstimate({
    this.estimatedCutoffHz,
    required this.reason,
    this.activeSections = 0,
    this.sampledSections = 0,
  });

  final int? estimatedCutoffHz;
  final String reason;
  final int activeSections;
  final int sampledSections;

  bool get isConclusive => estimatedCutoffHz != null;
}
