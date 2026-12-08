import 'dart:math' as math;
import 'package:flutter/foundation.dart';

T _enumFromJson<T extends Enum>(
  List<T> values,
  String? raw,
  String Function(T) jsonKeyOf, {
  T? fallback,
  String typeLabel = 'Enum',
}) {
  final normalized = raw?.trim();
  if (normalized == null || normalized.isEmpty) {
    if (fallback != null) return fallback;
    throw FormatException('$typeLabel tidak boleh kosong.');
  }
  for (final v in values) {
    if (v.name == normalized ||
        jsonKeyOf(v) == normalized ||
        jsonKeyOf(v).toLowerCase() == normalized.toLowerCase()) {
      return v;
    }
  }
  if (fallback != null) return fallback;
  throw FormatException('Nilai $typeLabel tidak dikenal: $raw');
}

enum GearCategory {
  transducer(jsonValue: 'transducer', label: 'IEM / Headphone'),
  dacAmp(jsonValue: 'dac_amp', label: 'DAC / Amp'),
  cable(jsonValue: 'cable', label: 'Kabel'),
  eartipFilter(jsonValue: 'eartip_filter', label: 'Eartip / Filter');

  const GearCategory({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static GearCategory fromJson(String? raw) => _enumFromJson(
    GearCategory.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'GearCategory',
  );
}

enum GearArchetype {
  singleDdIem(
    jsonValue: 'singleDdIem',
    category: GearCategory.transducer,
    label: 'IEM Single Dynamic Driver',
  ),
  multiBaHybridIem(
    jsonValue: 'multiBaHybridIem',
    category: GearCategory.transducer,
    label: 'IEM Multi-BA / Hybrid',
  ),
  planarIem(
    jsonValue: 'planarIem',
    category: GearCategory.transducer,
    label: 'IEM Planar Magnetic',
  ),
  lowZDynamicHeadphone(
    jsonValue: 'lowZDynamicHeadphone',
    category: GearCategory.transducer,
    label: 'Headphone Dynamic Impedansi Rendah',
  ),
  highZDynamicHeadphone(
    jsonValue: 'highZDynamicHeadphone',
    category: GearCategory.transducer,
    label: 'Headphone Dynamic Impedansi Tinggi (>=150 Ohm)',
  ),
  planarHeadphone(
    jsonValue: 'planarHeadphone',
    category: GearCategory.transducer,
    label: 'Headphone Planar Magnetic',
  ),
  flatheadEarbud(
    jsonValue: 'flatheadEarbud',
    category: GearCategory.transducer,
    label: 'Flathead Earbud',
  ),
  phoneAudioJack(
    jsonValue: 'phoneAudioJack',
    category: GearCategory.dacAmp,
    label: 'Jack 3.5mm Ponsel / Laptop Bawaan',
  ),
  usbDongle(
    jsonValue: 'usbDongle',
    category: GearCategory.dacAmp,
    label: 'USB DAC/Amp Dongle',
  ),
  portableBtDac(
    jsonValue: 'portableBtDac',
    category: GearCategory.dacAmp,
    label: 'DAC/Amp Portabel / Bluetooth',
  ),
  desktopAmp(
    jsonValue: 'desktopAmp',
    category: GearCategory.dacAmp,
    label: 'Desktop Solid-State DAC/Amp',
  ),
  tubeOtlAmp(
    jsonValue: 'tubeOtlAmp',
    category: GearCategory.dacAmp,
    label: 'Tube / OTL Amplifier',
  ),
  standardSeCable(
    jsonValue: 'standardSeCable',
    category: GearCategory.cable,
    label: 'Kabel Single-Ended Standar',
  ),
  balancedCable(
    jsonValue: 'balancedCable',
    category: GearCategory.cable,
    label: 'Kabel Balanced',
  ),
  modularCable(
    jsonValue: 'modularCable',
    category: GearCategory.cable,
    label: 'Kabel Plug Modular',
  ),
  narrowBoreEartip(
    jsonValue: 'narrowBoreEartip',
    category: GearCategory.eartipFilter,
    label: 'Eartip Narrow-Bore (Fokus Bass)',
  ),
  wideBoreEartip(
    jsonValue: 'wideBoreEartip',
    category: GearCategory.eartipFilter,
    label: 'Eartip Wide-Bore (Terbuka)',
  ),
  memoryFoamEartip(
    jsonValue: 'memoryFoamEartip',
    category: GearCategory.eartipFilter,
    label: 'Eartip Memory Foam',
  ),
  nozzleFilter(
    jsonValue: 'nozzleFilter',
    category: GearCategory.eartipFilter,
    label: 'Nozzle Tuning Filter / Mesh',
  );

  const GearArchetype({
    required this.jsonValue,
    required this.category,
    required this.label,
  });

  final String jsonValue;
  final GearCategory category;
  final String label;

  static GearArchetype? fromJsonNullable(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return _enumFromJson(
      GearArchetype.values,
      raw,
      (v) => v.jsonValue,
      typeLabel: 'GearArchetype',
    );
  }
}

enum TransducerFormFactor {
  iem(jsonValue: 'iem', label: 'In-Ear Monitor (IEM)'),
  overEarOpen(jsonValue: 'overEarOpen', label: 'Headphone Open-Back'),
  overEarClosed(jsonValue: 'overEarClosed', label: 'Headphone Closed-Back'),
  onEar(jsonValue: 'onEar', label: 'Headphone On-Ear'),
  earbud(jsonValue: 'earbud', label: 'Earbud');

  const TransducerFormFactor({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static TransducerFormFactor fromJson(String? raw) => _enumFromJson(
    TransducerFormFactor.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'TransducerFormFactor',
  );
}

enum TransducerConnector {
  twoPin078(jsonValue: 'twoPin078', label: '2-Pin 0.78mm'),
  twoPin075(jsonValue: 'twoPin075', label: '2-Pin 0.75mm'),
  qdc(jsonValue: 'qdc', label: 'QDC / Recessed 2-Pin'),
  mmcx(jsonValue: 'mmcx', label: 'MMCX'),
  sennheiser2Pin(
    jsonValue: 'sennheiser2Pin',
    label: 'Sennheiser 2-Pin (HD6xx)',
  ),
  dual35mm(jsonValue: 'dual35mm', label: 'Dual 3.5mm TRS'),
  single35mm(jsonValue: 'single35mm', label: 'Single 3.5mm'),
  miniXlr(jsonValue: 'miniXlr', label: 'Mini-XLR'),
  fixedCable(jsonValue: 'fixedCable', label: 'Kabel Permanen (Fixed)'),
  other(jsonValue: 'other', label: 'Lainnya');

  const TransducerConnector({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static TransducerConnector fromJson(String? raw) => _enumFromJson(
    TransducerConnector.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'TransducerConnector',
  );
}

enum SourceTermination {
  se35(jsonValue: 'se35', label: '3.5mm Single-Ended', isBalanced: false),
  se635(jsonValue: 'se635', label: '6.35mm Single-Ended', isBalanced: false),
  bal25(jsonValue: 'bal25', label: '2.5mm Balanced', isBalanced: true),
  bal44(jsonValue: 'bal44', label: '4.4mm Balanced', isBalanced: true),
  balXlr4(jsonValue: 'balXlr4', label: '4-Pin XLR Balanced', isBalanced: true),
  usbC(jsonValue: 'usbC', label: 'USB-C DSP', isBalanced: false),
  other(jsonValue: 'other', label: 'Lainnya', isBalanced: false);

  const SourceTermination({
    required this.jsonValue,
    required this.label,
    required this.isBalanced,
  });

  final String jsonValue;
  final String label;
  final bool isBalanced;

  static SourceTermination fromJson(String? raw) => _enumFromJson(
    SourceTermination.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'SourceTermination',
  );
}

enum TuningProfile {
  neutralHarman(jsonValue: 'neutralHarman', label: 'Netral / Harman'),
  warmBassy(jsonValue: 'warmBassy', label: 'Warm / Bassy'),
  vocalForward(jsonValue: 'vocalForward', label: 'Vocal Forward'),
  brightDetail(jsonValue: 'brightDetail', label: 'Bright / Detail'),
  vShape(jsonValue: 'vShape', label: 'V-Shape'),
  uShape(jsonValue: 'uShape', label: 'U-Shape'),
  dark(jsonValue: 'dark', label: 'Dark / Kalem');

  const TuningProfile({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static TuningProfile? fromJsonNullable(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return _enumFromJson(
      TuningProfile.values,
      raw,
      (v) => v.jsonValue,
      typeLabel: 'TuningProfile',
    );
  }
}

enum SoundPreference {
  neutralHarman(jsonValue: 'neutralHarman', label: 'Netral / Harman'),
  warmBassy(jsonValue: 'warmBassy', label: 'Warm / Bassy'),
  vocalForward(jsonValue: 'vocalForward', label: 'Vocal Forward'),
  brightDetail(jsonValue: 'brightDetail', label: 'Bright / Detail'),
  vShape(jsonValue: 'vShape', label: 'V-Shape');

  const SoundPreference({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static SoundPreference fromJson(String? raw) => _enumFromJson(
    SoundPreference.values,
    raw,
    (v) => v.jsonValue,
    fallback: SoundPreference.neutralHarman,
    typeLabel: 'SoundPreference',
  );
}

enum AcousticTendency {
  bassFocus(jsonValue: 'bassFocus', label: 'Fokus Bass & Seal Ketat'),
  neutralSeal(jsonValue: 'neutralSeal', label: 'Netral / Seimbang'),
  openTreble(jsonValue: 'openTreble', label: 'Buka Upper-Mid & Treble'),
  trebleDamping(jsonValue: 'trebleDamping', label: 'Redam Puncak Treble'),
  vocalClarity(jsonValue: 'vocalClarity', label: 'Kejelasan Vokal');

  const AcousticTendency({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static AcousticTendency fromJson(String? raw) => _enumFromJson(
    AcousticTendency.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'AcousticTendency',
  );
}

enum DacAmpFormFactor {
  dongle(jsonValue: 'dongle', label: 'USB Dongle'),
  portable(jsonValue: 'portable', label: 'Portable DAC/Amp'),
  btDac(jsonValue: 'btDac', label: 'Bluetooth DAC/Amp'),
  desktop(jsonValue: 'desktop', label: 'Desktop DAC/Amp'),
  dap(jsonValue: 'dap', label: 'Digital Audio Player (DAP)');

  const DacAmpFormFactor({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static DacAmpFormFactor fromJson(String? raw) => _enumFromJson(
    DacAmpFormFactor.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'DacAmpFormFactor',
  );
}

enum EartipFilterKind {
  eartip(jsonValue: 'eartip', label: 'Eartip'),
  nozzleFilter(jsonValue: 'nozzleFilter', label: 'Nozzle Filter / Mesh');

  const EartipFilterKind({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static EartipFilterKind fromJson(String? raw) => _enumFromJson(
    EartipFilterKind.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'EartipFilterKind',
  );
}

enum EartipBoreProfile {
  narrow(jsonValue: 'narrow', label: 'Narrow Bore'),
  medium(jsonValue: 'medium', label: 'Medium Bore'),
  wide(jsonValue: 'wide', label: 'Wide Bore'),
  foam(jsonValue: 'foam', label: 'Memory Foam'),
  meshDampener(jsonValue: 'meshDampener', label: 'Tuning Mesh / Filter');

  const EartipBoreProfile({required this.jsonValue, required this.label});

  final String jsonValue;
  final String label;

  static EartipBoreProfile fromJson(String? raw) => _enumFromJson(
    EartipBoreProfile.values,
    raw,
    (v) => v.jsonValue,
    typeLabel: 'EartipBoreProfile',
  );
}

enum RigSlot {
  dacAmp(label: 'DAC / Amp'),
  cable(label: 'Kabel'),
  transducer(label: 'IEM / Headphone'),
  eartipFilter(label: 'Eartip / Filter');

  const RigSlot({required this.label});
  final String label;
}

enum RigFindingSeverity {
  pass(label: 'Aman'),
  caution(label: 'Perhatian'),
  warning(label: 'Peringatan'),
  skipped(label: 'Data Kurang');

  const RigFindingSeverity({required this.label});
  final String label;
}

enum RigAuditTopic {
  damping(label: 'Impedansi & Damping (1/8 Rule)'),
  headroom(label: 'Daya & Headroom SPL'),
  noiseFloor(label: 'Noise Floor & Hiss'),
  connectors(label: 'Konektor Fisik & Terminasi'),
  tuning(label: 'Kesesuaian Karakter Suara'),
  cableErgonomics(label: 'Ergonomi & Terminasi Kabel');

  const RigAuditTopic({required this.label});
  final String label;
}

class TransducerSpecs {
  const TransducerSpecs({
    required this.formFactor,
    this.driverConfig,
    this.driverTopologyRisk = false,
    this.impedanceOhm,
    this.sensitivityDbPerMw,
    this.sensitivityDbPerVrms,
    required this.connector,
    this.nozzleDiameterMm,
    this.tuningProfile,
    this.tuningTags = const [],
  });

  final TransducerFormFactor formFactor;
  final String? driverConfig;
  final bool driverTopologyRisk;
  final double? impedanceOhm;
  final double? sensitivityDbPerMw;
  final double? sensitivityDbPerVrms;
  final TransducerConnector connector;
  final double? nozzleDiameterMm;
  final TuningProfile? tuningProfile;
  final List<String> tuningTags;

  bool get hasNumericElectricalSpec =>
      impedanceOhm != null ||
      sensitivityDbPerMw != null ||
      sensitivityDbPerVrms != null;

  double? get effectiveSensitivityDbPerVrms {
    if (sensitivityDbPerVrms != null) return sensitivityDbPerVrms;
    if (sensitivityDbPerMw != null &&
        impedanceOhm != null &&
        impedanceOhm! > 0) {
      return sensitivityDbPerMw! +
          10.0 * (math.log(1000.0 / impedanceOhm!) / math.ln10);
    }
    return null;
  }

  double? get effectiveSensitivityDbPerMw {
    if (sensitivityDbPerMw != null) return sensitivityDbPerMw;
    if (sensitivityDbPerVrms != null &&
        impedanceOhm != null &&
        impedanceOhm! > 0) {
      return sensitivityDbPerVrms! -
          10.0 * (math.log(1000.0 / impedanceOhm!) / math.ln10);
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'formFactor': formFactor.jsonValue,
    if (driverConfig != null) 'driverConfig': driverConfig,
    'driverTopologyRisk': driverTopologyRisk,
    'impedanceOhm': impedanceOhm,
    'sensitivityDbPerMw': sensitivityDbPerMw,
    'sensitivityDbPerVrms': sensitivityDbPerVrms,
    'connector': connector.jsonValue,
    'nozzleDiameterMm': nozzleDiameterMm,
    if (tuningProfile != null) 'tuningProfile': tuningProfile!.jsonValue,
    'tuningTags': tuningTags,
  };

  factory TransducerSpecs.fromJson(Map<String, dynamic> json) {
    final rawTags = json['tuningTags'] as List<dynamic>? ?? const [];
    return TransducerSpecs(
      formFactor: TransducerFormFactor.fromJson(json['formFactor'] as String?),
      driverConfig: json['driverConfig'] as String?,
      driverTopologyRisk: json['driverTopologyRisk'] as bool? ?? false,
      impedanceOhm: (json['impedanceOhm'] as num?)?.toDouble(),
      sensitivityDbPerMw: (json['sensitivityDbPerMw'] as num?)?.toDouble(),
      sensitivityDbPerVrms: (json['sensitivityDbPerVrms'] as num?)?.toDouble(),
      connector: TransducerConnector.fromJson(json['connector'] as String?),
      nozzleDiameterMm: (json['nozzleDiameterMm'] as num?)?.toDouble(),
      tuningProfile: TuningProfile.fromJsonNullable(
        json['tuningProfile'] as String?,
      ),
      tuningTags: [for (final tag in rawTags) '$tag'],
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransducerSpecs &&
          runtimeType == other.runtimeType &&
          formFactor == other.formFactor &&
          driverConfig == other.driverConfig &&
          driverTopologyRisk == other.driverTopologyRisk &&
          impedanceOhm == other.impedanceOhm &&
          sensitivityDbPerMw == other.sensitivityDbPerMw &&
          sensitivityDbPerVrms == other.sensitivityDbPerVrms &&
          connector == other.connector &&
          nozzleDiameterMm == other.nozzleDiameterMm &&
          tuningProfile == other.tuningProfile &&
          listEquals(tuningTags, other.tuningTags);

  @override
  int get hashCode => Object.hash(
    formFactor,
    driverConfig,
    driverTopologyRisk,
    impedanceOhm,
    sensitivityDbPerMw,
    sensitivityDbPerVrms,
    connector,
    nozzleDiameterMm,
    tuningProfile,
    Object.hashAll(tuningTags),
  );
}

class DacOutputSpec {
  const DacOutputSpec({
    required this.termination,
    this.outputImpedanceOhm,
    this.maxPowerMwAt32Ohm,
    this.maxPowerMwAt300Ohm,
    this.maxVoltageVrms,
    this.noiseFloorUvr,
    this.snrDb,
  });

  final SourceTermination termination;
  final double? outputImpedanceOhm;
  final double? maxPowerMwAt32Ohm;
  final double? maxPowerMwAt300Ohm;
  final double? maxVoltageVrms;
  final double? noiseFloorUvr;
  final double? snrDb;

  bool get hasNumericElectricalSpec =>
      outputImpedanceOhm != null ||
      maxPowerMwAt32Ohm != null ||
      maxPowerMwAt300Ohm != null ||
      maxVoltageVrms != null ||
      noiseFloorUvr != null ||
      snrDb != null;

  Map<String, dynamic> toJson() => {
    'termination': termination.jsonValue,
    'outputImpedanceOhm': outputImpedanceOhm,
    'maxPowerMwAt32Ohm': maxPowerMwAt32Ohm,
    'maxPowerMwAt300Ohm': maxPowerMwAt300Ohm,
    'maxVoltageVrms': maxVoltageVrms,
    'noiseFloorUvr': noiseFloorUvr,
    'snrDb': snrDb,
  };

  factory DacOutputSpec.fromJson(Map<String, dynamic> json) {
    return DacOutputSpec(
      termination: SourceTermination.fromJson(json['termination'] as String?),
      outputImpedanceOhm: (json['outputImpedanceOhm'] as num?)?.toDouble(),
      maxPowerMwAt32Ohm: (json['maxPowerMwAt32Ohm'] as num?)?.toDouble(),
      maxPowerMwAt300Ohm: (json['maxPowerMwAt300Ohm'] as num?)?.toDouble(),
      maxVoltageVrms: (json['maxVoltageVrms'] as num?)?.toDouble(),
      noiseFloorUvr: (json['noiseFloorUvr'] as num?)?.toDouble(),
      snrDb: (json['snrDb'] as num?)?.toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DacOutputSpec &&
          runtimeType == other.runtimeType &&
          termination == other.termination &&
          outputImpedanceOhm == other.outputImpedanceOhm &&
          maxPowerMwAt32Ohm == other.maxPowerMwAt32Ohm &&
          maxPowerMwAt300Ohm == other.maxPowerMwAt300Ohm &&
          maxVoltageVrms == other.maxVoltageVrms &&
          noiseFloorUvr == other.noiseFloorUvr &&
          snrDb == other.snrDb;

  @override
  int get hashCode => Object.hash(
    termination,
    outputImpedanceOhm,
    maxPowerMwAt32Ohm,
    maxPowerMwAt300Ohm,
    maxVoltageVrms,
    noiseFloorUvr,
    snrDb,
  );
}

class DacAmpSpecs {
  const DacAmpSpecs({
    required this.formFactor,
    required this.outputs,
    this.hasHardwarePeq = false,
  });

  final DacAmpFormFactor formFactor;
  final List<DacOutputSpec> outputs;
  final bool hasHardwarePeq;

  bool get hasNumericElectricalSpec =>
      outputs.any((o) => o.hasNumericElectricalSpec);

  Map<String, dynamic> toJson() => {
    'formFactor': formFactor.jsonValue,
    'outputs': [for (final output in outputs) output.toJson()],
    'hasHardwarePeq': hasHardwarePeq,
  };

  factory DacAmpSpecs.fromJson(Map<String, dynamic> json) {
    final rawOutputs = json['outputs'] as List<dynamic>? ?? const [];
    return DacAmpSpecs(
      formFactor: DacAmpFormFactor.fromJson(json['formFactor'] as String?),
      outputs: [
        for (final item in rawOutputs)
          DacOutputSpec.fromJson(item as Map<String, dynamic>),
      ],
      hasHardwarePeq: json['hasHardwarePeq'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DacAmpSpecs &&
          runtimeType == other.runtimeType &&
          formFactor == other.formFactor &&
          listEquals(outputs, other.outputs) &&
          hasHardwarePeq == other.hasHardwarePeq;

  @override
  int get hashCode =>
      Object.hash(formFactor, Object.hashAll(outputs), hasHardwarePeq);
}

class CableSpecs {
  const CableSpecs({
    required this.transducerConnector,
    required this.sourcePlug,
    this.interchangeablePlugs = const [],
    required this.isBalanced,
    this.cableResistanceOhm,
    this.ergonomics = const [],
  });

  final TransducerConnector transducerConnector;
  final SourceTermination sourcePlug;
  final List<SourceTermination> interchangeablePlugs;
  final bool isBalanced;
  final double? cableResistanceOhm;
  final List<String> ergonomics;

  List<SourceTermination> get allSupportedPlugs {
    final set = <SourceTermination>{sourcePlug, ...interchangeablePlugs};
    return List<SourceTermination>.unmodifiable(set);
  }

  Map<String, dynamic> toJson() => {
    'transducerConnector': transducerConnector.jsonValue,
    'sourcePlug': sourcePlug.jsonValue,
    'interchangeablePlugs': [for (final p in interchangeablePlugs) p.jsonValue],
    'isBalanced': isBalanced,
    'cableResistanceOhm': cableResistanceOhm,
    'ergonomics': ergonomics,
  };

  factory CableSpecs.fromJson(Map<String, dynamic> json) {
    final rawPlugs = json['interchangeablePlugs'] as List<dynamic>? ?? const [];
    final rawErgo = json['ergonomics'] as List<dynamic>? ?? const [];
    return CableSpecs(
      transducerConnector: TransducerConnector.fromJson(
        json['transducerConnector'] as String?,
      ),
      sourcePlug: SourceTermination.fromJson(json['sourcePlug'] as String?),
      interchangeablePlugs: [
        for (final p in rawPlugs) SourceTermination.fromJson('$p'),
      ],
      isBalanced: json['isBalanced'] as bool? ?? false,
      cableResistanceOhm: (json['cableResistanceOhm'] as num?)?.toDouble(),
      ergonomics: [for (final e in rawErgo) '$e'],
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CableSpecs &&
          runtimeType == other.runtimeType &&
          transducerConnector == other.transducerConnector &&
          sourcePlug == other.sourcePlug &&
          listEquals(interchangeablePlugs, other.interchangeablePlugs) &&
          isBalanced == other.isBalanced &&
          cableResistanceOhm == other.cableResistanceOhm &&
          listEquals(ergonomics, other.ergonomics);

  @override
  int get hashCode => Object.hash(
    transducerConnector,
    sourcePlug,
    Object.hashAll(interchangeablePlugs),
    isBalanced,
    cableResistanceOhm,
    Object.hashAll(ergonomics),
  );
}

class EartipFilterSpecs {
  const EartipFilterSpecs({
    required this.kind,
    required this.boreProfile,
    required this.acousticTendency,
    this.fitNotes,
  });

  final EartipFilterKind kind;
  final EartipBoreProfile boreProfile;
  final AcousticTendency acousticTendency;
  final String? fitNotes;

  Map<String, dynamic> toJson() => {
    'kind': kind.jsonValue,
    'boreProfile': boreProfile.jsonValue,
    'acousticTendency': acousticTendency.jsonValue,
    if (fitNotes != null) 'fitNotes': fitNotes,
  };

  factory EartipFilterSpecs.fromJson(Map<String, dynamic> json) {
    return EartipFilterSpecs(
      kind: EartipFilterKind.fromJson(json['kind'] as String?),
      boreProfile: EartipBoreProfile.fromJson(json['boreProfile'] as String?),
      acousticTendency: AcousticTendency.fromJson(
        json['acousticTendency'] as String?,
      ),
      fitNotes: json['fitNotes'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EartipFilterSpecs &&
          runtimeType == other.runtimeType &&
          kind == other.kind &&
          boreProfile == other.boreProfile &&
          acousticTendency == other.acousticTendency &&
          fitNotes == other.fitNotes;

  @override
  int get hashCode =>
      Object.hash(kind, boreProfile, acousticTendency, fitNotes);
}

class GearItem {
  const GearItem({
    required this.id,
    required this.category,
    required this.brand,
    required this.model,
    this.archetype,
    this.priceTier,
    this.specSource,
    this.notes,
    this.isCustom = false,
    this.catalogOriginId,
    this.transducerSpecs,
    this.dacAmpSpecs,
    this.cableSpecs,
    this.eartipFilterSpecs,
  });

  final String id;
  final GearCategory category;
  final String brand;
  final String model;
  final GearArchetype? archetype;
  final String? priceTier;
  final String? specSource;
  final String? notes;
  final bool isCustom;
  final String? catalogOriginId;
  final TransducerSpecs? transducerSpecs;
  final DacAmpSpecs? dacAmpSpecs;
  final CableSpecs? cableSpecs;
  final EartipFilterSpecs? eartipFilterSpecs;

  String get displayName {
    final trimmedBrand = brand.trim();
    final trimmedModel = model.trim();
    if (trimmedBrand.isEmpty) return trimmedModel;
    if (trimmedModel.toLowerCase().startsWith(trimmedBrand.toLowerCase())) {
      return trimmedModel;
    }
    return '$trimmedBrand $trimmedModel';
  }

  bool get hasAnyNumericElectricalSpec {
    return (transducerSpecs?.hasNumericElectricalSpec ?? false) ||
        (dacAmpSpecs?.hasNumericElectricalSpec ?? false) ||
        (cableSpecs?.cableResistanceOhm != null);
  }

  GearItem copyWith({
    String? id,
    GearCategory? category,
    String? brand,
    String? model,
    GearArchetype? archetype,
    bool clearArchetype = false,
    String? priceTier,
    String? specSource,
    String? notes,
    bool? isCustom,
    String? catalogOriginId,
    TransducerSpecs? transducerSpecs,
    DacAmpSpecs? dacAmpSpecs,
    CableSpecs? cableSpecs,
    EartipFilterSpecs? eartipFilterSpecs,
  }) {
    return GearItem(
      id: id ?? this.id,
      category: category ?? this.category,
      brand: brand ?? this.brand,
      model: model ?? this.model,
      archetype: clearArchetype ? null : (archetype ?? this.archetype),
      priceTier: priceTier ?? this.priceTier,
      specSource: specSource ?? this.specSource,
      notes: notes ?? this.notes,
      isCustom: isCustom ?? this.isCustom,
      catalogOriginId: catalogOriginId ?? this.catalogOriginId,
      transducerSpecs: transducerSpecs ?? this.transducerSpecs,
      dacAmpSpecs: dacAmpSpecs ?? this.dacAmpSpecs,
      cableSpecs: cableSpecs ?? this.cableSpecs,
      eartipFilterSpecs: eartipFilterSpecs ?? this.eartipFilterSpecs,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'category': category.jsonValue,
    'brand': brand,
    'model': model,
    if (archetype != null) 'archetype': archetype!.jsonValue,
    if (priceTier != null) 'priceTier': priceTier,
    if (specSource != null) 'specSource': specSource,
    if (notes != null) 'notes': notes,
    'isCustom': isCustom,
    if (catalogOriginId != null) 'catalogOriginId': catalogOriginId,
    if (transducerSpecs != null) 'transducerSpecs': transducerSpecs!.toJson(),
    if (dacAmpSpecs != null) 'dacAmpSpecs': dacAmpSpecs!.toJson(),
    if (cableSpecs != null) 'cableSpecs': cableSpecs!.toJson(),
    if (eartipFilterSpecs != null)
      'eartipFilterSpecs': eartipFilterSpecs!.toJson(),
  };

  factory GearItem.fromJson(Map<String, dynamic> json) {
    final rawTransducer = json['transducerSpecs'] as Map<String, dynamic>?;
    final rawDac = json['dacAmpSpecs'] as Map<String, dynamic>?;
    final rawCable = json['cableSpecs'] as Map<String, dynamic>?;
    final rawTip = json['eartipFilterSpecs'] as Map<String, dynamic>?;

    return GearItem(
      id: '${json['id'] ?? ''}',
      category: GearCategory.fromJson(json['category'] as String?),
      brand: '${json['brand'] ?? ''}',
      model: '${json['model'] ?? ''}',
      archetype: GearArchetype.fromJsonNullable(json['archetype'] as String?),
      priceTier: json['priceTier'] as String?,
      specSource: json['specSource'] as String?,
      notes: json['notes'] as String?,
      isCustom: json['isCustom'] as bool? ?? false,
      catalogOriginId: json['catalogOriginId'] as String?,
      transducerSpecs: rawTransducer != null
          ? TransducerSpecs.fromJson(rawTransducer)
          : null,
      dacAmpSpecs: rawDac != null ? DacAmpSpecs.fromJson(rawDac) : null,
      cableSpecs: rawCable != null ? CableSpecs.fromJson(rawCable) : null,
      eartipFilterSpecs: rawTip != null
          ? EartipFilterSpecs.fromJson(rawTip)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GearItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          category == other.category &&
          brand == other.brand &&
          model == other.model &&
          archetype == other.archetype &&
          priceTier == other.priceTier &&
          specSource == other.specSource &&
          notes == other.notes &&
          isCustom == other.isCustom &&
          catalogOriginId == other.catalogOriginId &&
          transducerSpecs == other.transducerSpecs &&
          dacAmpSpecs == other.dacAmpSpecs &&
          cableSpecs == other.cableSpecs &&
          eartipFilterSpecs == other.eartipFilterSpecs;

  @override
  int get hashCode => Object.hash(
    id,
    category,
    brand,
    model,
    archetype,
    priceTier,
    specSource,
    notes,
    isCustom,
    catalogOriginId,
    transducerSpecs,
    dacAmpSpecs,
    cableSpecs,
    eartipFilterSpecs,
  );
}

class RigSetup {
  static const double defaultTargetPeakSplDb = 110.0;
  static const List<double> supportedPeakSplTargets = [105.0, 110.0, 115.0];

  const RigSetup({
    required this.id,
    required this.name,
    this.dacAmpId,
    this.cableId,
    this.transducerId,
    this.eartipFilterId,
    this.preferredTermination,
    this.soundPreference = SoundPreference.neutralHarman,
    this.targetPeakSplDb = defaultTargetPeakSplDb,
    this.linkedPeqProfileId,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? dacAmpId;
  final String? cableId;
  final String? transducerId;
  final String? eartipFilterId;
  final SourceTermination? preferredTermination;
  final SoundPreference soundPreference;
  final double targetPeakSplDb;
  final String? linkedPeqProfileId;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  RigSetup copyWith({
    String? id,
    String? name,
    String? dacAmpId,
    bool clearDacAmpId = false,
    String? cableId,
    bool clearCableId = false,
    String? transducerId,
    bool clearTransducerId = false,
    String? eartipFilterId,
    bool clearEartipFilterId = false,
    SourceTermination? preferredTermination,
    bool clearPreferredTermination = false,
    SoundPreference? soundPreference,
    double? targetPeakSplDb,
    String? linkedPeqProfileId,
    bool clearLinkedPeqProfileId = false,
    String? notes,
    bool clearNotes = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RigSetup(
      id: id ?? this.id,
      name: name ?? this.name,
      dacAmpId: clearDacAmpId ? null : (dacAmpId ?? this.dacAmpId),
      cableId: clearCableId ? null : (cableId ?? this.cableId),
      transducerId: clearTransducerId
          ? null
          : (transducerId ?? this.transducerId),
      eartipFilterId: clearEartipFilterId
          ? null
          : (eartipFilterId ?? this.eartipFilterId),
      preferredTermination: clearPreferredTermination
          ? null
          : (preferredTermination ?? this.preferredTermination),
      soundPreference: soundPreference ?? this.soundPreference,
      targetPeakSplDb: targetPeakSplDb ?? this.targetPeakSplDb,
      linkedPeqProfileId: clearLinkedPeqProfileId
          ? null
          : (linkedPeqProfileId ?? this.linkedPeqProfileId),
      notes: clearNotes ? null : (notes ?? this.notes),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (dacAmpId != null) 'dacAmpId': dacAmpId,
    if (cableId != null) 'cableId': cableId,
    if (transducerId != null) 'transducerId': transducerId,
    if (eartipFilterId != null) 'eartipFilterId': eartipFilterId,
    if (preferredTermination != null)
      'preferredTermination': preferredTermination!.jsonValue,
    'soundPreference': soundPreference.jsonValue,
    'targetPeakSplDb': targetPeakSplDb,
    if (linkedPeqProfileId != null) 'linkedPeqProfileId': linkedPeqProfileId,
    if (notes != null) 'notes': notes,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory RigSetup.fromJson(Map<String, dynamic> json) {
    final rawTerm = json['preferredTermination'] as String?;
    return RigSetup(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      dacAmpId: json['dacAmpId'] as String?,
      cableId: json['cableId'] as String?,
      transducerId: json['transducerId'] as String?,
      eartipFilterId: json['eartipFilterId'] as String?,
      preferredTermination: rawTerm != null && rawTerm.trim().isNotEmpty
          ? SourceTermination.fromJson(rawTerm)
          : null,
      soundPreference: SoundPreference.fromJson(
        json['soundPreference'] as String?,
      ),
      targetPeakSplDb:
          (json['targetPeakSplDb'] as num?)?.toDouble() ??
          defaultTargetPeakSplDb,
      linkedPeqProfileId: json['linkedPeqProfileId'] as String?,
      notes: json['notes'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
      updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RigSetup &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          dacAmpId == other.dacAmpId &&
          cableId == other.cableId &&
          transducerId == other.transducerId &&
          eartipFilterId == other.eartipFilterId &&
          preferredTermination == other.preferredTermination &&
          soundPreference == other.soundPreference &&
          targetPeakSplDb == other.targetPeakSplDb &&
          linkedPeqProfileId == other.linkedPeqProfileId &&
          notes == other.notes &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    dacAmpId,
    cableId,
    transducerId,
    eartipFilterId,
    preferredTermination,
    soundPreference,
    targetPeakSplDb,
    linkedPeqProfileId,
    notes,
    createdAt,
    updatedAt,
  );
}

class RigAuditFinding {
  const RigAuditFinding({
    required this.topic,
    required this.severity,
    required this.title,
    required this.explanation,
    this.metricSummary,
    this.isQualitativeArchetypeFallback = false,
  });

  final RigAuditTopic topic;
  final RigFindingSeverity severity;
  final String title;
  final String explanation;
  final String? metricSummary;
  final bool isQualitativeArchetypeFallback;
}

class RigAuditReport {
  const RigAuditReport({
    this.dacAmp,
    this.cable,
    this.transducer,
    this.eartipFilter,
    this.activeDacPort,
    required this.soundPreference,
    required this.targetPeakSplDb,
    required this.findings,
    this.dampingRatio,
    this.requiredPowerMw,
    this.requiredVoltageVrms,
    this.availablePowerMw,
    this.availableVoltageVrms,
    this.achievablePeakSplDb,
    this.estimatedNoiseSplDb,
  });

  final GearItem? dacAmp;
  final GearItem? cable;
  final GearItem? transducer;
  final GearItem? eartipFilter;
  final DacOutputSpec? activeDacPort;
  final SoundPreference soundPreference;
  final double targetPeakSplDb;
  final List<RigAuditFinding> findings;
  final double? dampingRatio;
  final double? requiredPowerMw;
  final double? requiredVoltageVrms;
  final double? availablePowerMw;
  final double? availableVoltageVrms;
  final double? achievablePeakSplDb;
  final double? estimatedNoiseSplDb;

  bool get hasWarnings =>
      findings.any((f) => f.severity == RigFindingSeverity.warning);

  bool get hasCautions =>
      findings.any((f) => f.severity == RigFindingSeverity.caution);

  RigFindingSeverity get overallSeverity {
    if (hasWarnings) return RigFindingSeverity.warning;
    if (hasCautions) return RigFindingSeverity.caution;
    if (findings.any((f) => f.severity == RigFindingSeverity.pass)) {
      return RigFindingSeverity.pass;
    }
    return RigFindingSeverity.skipped;
  }

  RigAuditFinding? findingFor(RigAuditTopic topic) {
    for (final f in findings) {
      if (f.topic == topic) return f;
    }
    return null;
  }
}

class RigSwapDiff {
  const RigSwapDiff({
    required this.slot,
    required this.before,
    required this.after,
    this.dampingRatioDelta,
    this.peakSplDeltaDb,
    this.noiseSplDeltaDb,
    required this.highlights,
  });

  final RigSlot slot;
  final RigAuditReport before;
  final RigAuditReport after;
  final double? dampingRatioDelta;
  final double? peakSplDeltaDb;
  final double? noiseSplDeltaDb;
  final List<String> highlights;
}
