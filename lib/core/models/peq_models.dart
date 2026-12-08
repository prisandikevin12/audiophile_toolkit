import 'package:flutter/foundation.dart';

enum PeqFilterType {
  pk(apoCode: 'PK', label: 'Peaking (PK)'),
  lsc(apoCode: 'LSC', label: 'Low Shelf (LSC)'),
  hsc(apoCode: 'HSC', label: 'High Shelf (HSC)');

  const PeqFilterType({required this.apoCode, required this.label});

  final String apoCode;
  final String label;

  static PeqFilterType fromJson(String raw) {
    final normalized = raw.trim().toLowerCase();
    return PeqFilterType.values.firstWhere(
      (t) => t.name == normalized || t.apoCode.toLowerCase() == normalized,
      orElse: () =>
          throw FormatException('Tipe filter PEQ tidak dikenal: $raw'),
    );
  }
}

class PeqBand {
  static const double minFrequencyHz = 20.0;
  static const double maxFrequencyHz = 20000.0;
  static const double minGainDb = -24.0;
  static const double maxGainDb = 24.0;
  static const double minQ = 0.1;
  static const double maxQ = 20.0;
  static const double defaultShelfQ = 0.7071;

  const PeqBand({
    required this.id,
    this.enabled = true,
    required this.type,
    required this.frequencyHz,
    required this.gainDb,
    required this.q,
  });

  final String id;
  final bool enabled;
  final PeqFilterType type;
  final double frequencyHz;
  final double gainDb;
  final double q;

  bool get isActive => enabled && gainDb.abs() >= 0.005;

  PeqBand copyWith({
    String? id,
    bool? enabled,
    PeqFilterType? type,
    double? frequencyHz,
    double? gainDb,
    double? q,
  }) {
    return PeqBand(
      id: id ?? this.id,
      enabled: enabled ?? this.enabled,
      type: type ?? this.type,
      frequencyHz: frequencyHz ?? this.frequencyHz,
      gainDb: gainDb ?? this.gainDb,
      q: q ?? this.q,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'enabled': enabled,
    'type': type.name,
    'frequencyHz': frequencyHz,
    'gainDb': gainDb,
    'q': q,
  };

  factory PeqBand.fromJson(Map<String, dynamic> json) {
    return PeqBand(
      id: '${json['id'] ?? ''}',
      enabled: json['enabled'] as bool? ?? true,
      type: PeqFilterType.fromJson('${json['type'] ?? ''}'),
      frequencyHz: (json['frequencyHz'] as num).toDouble(),
      gainDb: (json['gainDb'] as num).toDouble(),
      q: (json['q'] as num).toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PeqBand &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          enabled == other.enabled &&
          type == other.type &&
          frequencyHz == other.frequencyHz &&
          gainDb == other.gainDb &&
          q == other.q;

  @override
  int get hashCode => Object.hash(id, enabled, type, frequencyHz, gainDb, q);
}

class PeqProfile {
  const PeqProfile({
    required this.id,
    required this.name,
    this.preampDb = 0.0,
    required this.bands,
    this.gearName,
    this.targetCurve,
    this.source,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final double preampDb;
  final List<PeqBand> bands;
  final String? gearName;
  final String? targetCurve;
  final String? source;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get activeBandCount => bands.where((b) => b.isActive).length;

  PeqProfile copyWith({
    String? id,
    String? name,
    double? preampDb,
    List<PeqBand>? bands,
    String? gearName,
    String? targetCurve,
    String? source,
    String? notes,
    bool clearGearName = false,
    bool clearTargetCurve = false,
    bool clearSource = false,
    bool clearNotes = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PeqProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      preampDb: preampDb ?? this.preampDb,
      bands: bands ?? this.bands,
      gearName: clearGearName ? null : (gearName ?? this.gearName),
      targetCurve: clearTargetCurve ? null : (targetCurve ?? this.targetCurve),
      source: clearSource ? null : (source ?? this.source),
      notes: clearNotes ? null : (notes ?? this.notes),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'preampDb': preampDb,
    'bands': [for (final band in bands) band.toJson()],
    if (gearName != null) 'gearName': gearName,
    if (targetCurve != null) 'targetCurve': targetCurve,
    if (source != null) 'source': source,
    if (notes != null) 'notes': notes,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory PeqProfile.fromJson(Map<String, dynamic> json) {
    final rawBands = json['bands'] as List<dynamic>? ?? const [];
    return PeqProfile(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      preampDb: (json['preampDb'] as num? ?? 0.0).toDouble(),
      bands: rawBands
          .map((item) => PeqBand.fromJson(item as Map<String, dynamic>))
          .toList(growable: false),
      gearName: json['gearName'] as String?,
      targetCurve: json['targetCurve'] as String?,
      source: json['source'] as String?,
      notes: json['notes'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
      updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PeqProfile &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          preampDb == other.preampDb &&
          listEquals(bands, other.bands) &&
          gearName == other.gearName &&
          targetCurve == other.targetCurve &&
          source == other.source &&
          notes == other.notes &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    preampDb,
    Object.hashAll(bands),
    gearName,
    targetCurve,
    source,
    notes,
    createdAt,
    updatedAt,
  );
}

class PeqCurvePoint {
  const PeqCurvePoint({
    required this.frequencyHz,
    required this.eqGainDb,
    required this.combinedGainDb,
  });

  final double frequencyHz;
  final double eqGainDb;
  final double combinedGainDb;
}

class PeqResponseMetrics {
  const PeqResponseMetrics({
    required this.peakEqBoostDb,
    required this.peakCombinedDb,
    required this.minCombinedDb,
    required this.recommendedPreampDb,
  });

  final double peakEqBoostDb;
  final double peakCombinedDb;
  final double minCombinedDb;
  final double recommendedPreampDb;

  bool get hasClippingRisk => peakCombinedDb > 0.001;
  double get clippingExcessDb => peakCombinedDb > 0.0 ? peakCombinedDb : 0.0;
}

class PeqImportResult {
  const PeqImportResult({
    required this.preampDb,
    required this.bands,
    this.warnings = const [],
    this.parsedFilterLines = 0,
  });

  final double preampDb;
  final List<PeqBand> bands;
  final List<String> warnings;
  final int parsedFilterLines;

  bool get hasWarnings => warnings.isNotEmpty;
}
