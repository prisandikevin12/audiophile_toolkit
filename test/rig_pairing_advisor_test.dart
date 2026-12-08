import 'package:audiophile_toolkit/core/models/gear_models.dart';
import 'package:audiophile_toolkit/core/services/rig_pairing_advisor.dart';
import 'package:flutter_test/flutter_test.dart';

GearItem _iem({
  required String id,
  String brand = 'TestBrand',
  String model = 'TestIEM',
  GearArchetype? archetype,
  bool driverTopologyRisk = false,
  double? impedanceOhm = 16.0,
  double? sensitivityDbPerMw,
  double? sensitivityDbPerVrms,
  TransducerConnector connector = TransducerConnector.twoPin078,
  TuningProfile? tuningProfile = TuningProfile.neutralHarman,
}) {
  return GearItem(
    id: id,
    category: GearCategory.transducer,
    brand: brand,
    model: model,
    archetype: archetype,
    specSource: impedanceOhm != null ? 'Official Spec' : null,
    transducerSpecs: TransducerSpecs(
      formFactor: TransducerFormFactor.iem,
      driverTopologyRisk: driverTopologyRisk,
      impedanceOhm: impedanceOhm,
      sensitivityDbPerMw: sensitivityDbPerMw,
      sensitivityDbPerVrms: sensitivityDbPerVrms,
      connector: connector,
      tuningProfile: tuningProfile,
    ),
  );
}

GearItem _dac({
  required String id,
  String brand = 'TestDAC',
  String model = 'AmpPro',
  GearArchetype? archetype,
  DacAmpFormFactor formFactor = DacAmpFormFactor.dongle,
  required List<DacOutputSpec> outputs,
}) {
  return GearItem(
    id: id,
    category: GearCategory.dacAmp,
    brand: brand,
    model: model,
    archetype: archetype,
    specSource: outputs.any((o) => o.hasNumericElectricalSpec)
        ? 'Manufacturer Spec'
        : null,
    dacAmpSpecs: DacAmpSpecs(formFactor: formFactor, outputs: outputs),
  );
}

GearItem _cable({
  required String id,
  TransducerConnector transducerConnector = TransducerConnector.twoPin078,
  SourceTermination sourcePlug = SourceTermination.se35,
  List<SourceTermination> interchangeablePlugs = const [],
  bool? isBalanced,
  List<String> ergonomics = const ['Lentur', 'Minim Mikrofonik'],
}) {
  return GearItem(
    id: id,
    category: GearCategory.cable,
    brand: 'TestCable',
    model: 'Cable',
    cableSpecs: CableSpecs(
      transducerConnector: transducerConnector,
      sourcePlug: sourcePlug,
      interchangeablePlugs: interchangeablePlugs,
      isBalanced: isBalanced ?? sourcePlug.isBalanced,
      ergonomics: ergonomics,
    ),
  );
}

void main() {
  const advisor = RigPairingAdvisor();

  group('1/8 impedance & damping rule', () {
    test(
      'flags >=8x as pass, 4x-8x as caution, <4x as warning with multi-BA note',
      () {
        final lowZOut = _dac(
          id: 'd1',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              outputImpedanceOhm: 0.5,
            ),
          ],
        );
        final medZOut = _dac(
          id: 'd2',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              outputImpedanceOhm: 3.0,
            ),
          ],
        );
        final highZOut = _dac(
          id: 'd3',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              outputImpedanceOhm: 10.0,
            ),
          ],
        );
        final zeroZOut = _dac(
          id: 'd0',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              outputImpedanceOhm: 0.0,
            ),
          ],
        );
        final multiBa = _iem(
          id: 'i1',
          impedanceOhm: 16.0,
          driverTopologyRisk: true,
        );

        final passReport = advisor.audit(dacAmp: lowZOut, transducer: multiBa);
        expect(
          passReport.findingFor(RigAuditTopic.damping)!.severity,
          RigFindingSeverity.pass,
        );
        expect(passReport.dampingRatio, closeTo(32.0, 0.01));

        final zeroReport = advisor.audit(dacAmp: zeroZOut, transducer: multiBa);
        expect(
          zeroReport.findingFor(RigAuditTopic.damping)!.severity,
          RigFindingSeverity.pass,
        );
        expect(zeroReport.dampingRatio, double.infinity);

        final cautionReport = advisor.audit(
          dacAmp: medZOut,
          transducer: multiBa,
        );
        expect(
          cautionReport.findingFor(RigAuditTopic.damping)!.severity,
          RigFindingSeverity.caution,
        );
        expect(cautionReport.dampingRatio, closeTo(5.33, 0.02));

        final warnReport = advisor.audit(dacAmp: highZOut, transducer: multiBa);
        final warnFinding = warnReport.findingFor(RigAuditTopic.damping)!;
        expect(warnFinding.severity, RigFindingSeverity.warning);
        expect(warnFinding.explanation, contains('multi-BA/hybrid'));
      },
    );

    test(
      'uses qualitative archetype guidance when specs are null without fabricating numbers',
      () {
        final tubeOtl = _dac(
          id: 'otl',
          archetype: GearArchetype.tubeOtlAmp,
          formFactor: DacAmpFormFactor.desktop,
          outputs: const [DacOutputSpec(termination: SourceTermination.se635)],
        );
        final customMultiBa = _iem(
          id: 'custom_ba',
          archetype: GearArchetype.multiBaHybridIem,
          impedanceOhm: null,
        );

        final report = advisor.audit(
          dacAmp: tubeOtl,
          transducer: customMultiBa,
        );
        final finding = report.findingFor(RigAuditTopic.damping)!;
        expect(report.dampingRatio, isNull);
        expect(finding.severity, RigFindingSeverity.warning);
        expect(finding.isQualitativeArchetypeFallback, isTrue);
      },
    );
  });

  group('headroom & driveability math', () {
    test(
      'computes equivalent peak SPL from dB/mW and dB/Vrms and applies low-Z current cap',
      () {
        // 16 Ohm, 100 dB/mW == 117.96 dB/Vrms
        final iemMw = _iem(
          id: 'imw',
          impedanceOhm: 16.0,
          sensitivityDbPerMw: 100.0,
        );
        final iemV = _iem(
          id: 'iv',
          impedanceOhm: 16.0,
          sensitivityDbPerVrms:
              iemMw.transducerSpecs!.effectiveSensitivityDbPerVrms,
        );
        // DAC rated 2.0 Vrms and 32 mW @ 32 Ohm -> current cap = sqrt(1 mW / 1 mOhm? wait: sqrt(0.032/32)) = 31.6 mA -> at 16 Ohm V_cap = 0.506 Vrms (~16 mW!)
        final lowCurrentDongle = _dac(
          id: 'dongle',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              maxVoltageVrms: 2.0,
              maxPowerMwAt32Ohm: 32.0,
            ),
          ],
        );

        final reportMw = advisor.audit(
          dacAmp: lowCurrentDongle,
          transducer: iemMw,
          targetPeakSplDb: 115.0,
        );
        final reportV = advisor.audit(
          dacAmp: lowCurrentDongle,
          transducer: iemV,
          targetPeakSplDb: 115.0,
        );

        // Available power @ 16 Ohm is current-limited to 16 mW -> 100 + 10*log10(16) = 112.04 dB SPL
        expect(reportMw.achievablePeakSplDb, closeTo(112.04, 0.05));
        expect(reportV.achievablePeakSplDb, closeTo(112.04, 0.05));
        expect(
          reportMw.findingFor(RigAuditTopic.headroom)!.severity,
          RigFindingSeverity.warning,
        );

        // Changing target to 105 dB -> 112.04 >= 108.0 -> pass!
        final lowerTarget = advisor.audit(
          dacAmp: lowCurrentDongle,
          transducer: iemMw,
          targetPeakSplDb: 105.0,
        );
        expect(
          lowerTarget.findingFor(RigAuditTopic.headroom)!.severity,
          RigFindingSeverity.pass,
        );
      },
    );

    test('high-Z headphone evaluates 300 Ohm voltage headroom properly', () {
      const hd600 = GearItem(
        id: 'hd600_like',
        category: GearCategory.transducer,
        brand: 'Studio',
        model: '300 Ohm Open',
        specSource: 'Spec',
        transducerSpecs: TransducerSpecs(
          formFactor: TransducerFormFactor.overEarOpen,
          impedanceOhm: 300.0,
          sensitivityDbPerVrms: 102.0,
          connector: TransducerConnector.sennheiser2Pin,
        ),
      );
      final weakJack = _dac(
        id: 'weak',
        outputs: const [
          DacOutputSpec(
            termination: SourceTermination.se35,
            maxVoltageVrms: 1.0,
          ),
        ],
      );
      final strongBal = _dac(
        id: 'strong',
        formFactor: DacAmpFormFactor.desktop,
        outputs: const [
          DacOutputSpec(
            termination: SourceTermination.bal44,
            maxVoltageVrms: 6.0,
            maxPowerMwAt300Ohm: 120.0,
          ),
        ],
      );

      // 1.0 Vrms @ 102 dB/Vrms -> max 102 dB SPL (< 110 dB target -> warning)
      final weakReport = advisor.audit(
        dacAmp: weakJack,
        transducer: hd600,
        targetPeakSplDb: 110.0,
      );
      expect(weakReport.achievablePeakSplDb, closeTo(102.0, 0.05));
      expect(
        weakReport.findingFor(RigAuditTopic.headroom)!.severity,
        RigFindingSeverity.warning,
      );

      // 6.0 Vrms -> 102 + 20*log10(6) = 117.56 dB SPL (>= 113 dB -> pass)
      final strongReport = advisor.audit(
        dacAmp: strongBal,
        transducer: hd600,
        targetPeakSplDb: 110.0,
      );
      expect(strongReport.achievablePeakSplDb, closeTo(117.56, 0.05));
      expect(
        strongReport.findingFor(RigAuditTopic.headroom)!.severity,
        RigFindingSeverity.pass,
      );
    });

    test(
      'provides qualitative archetype caution for null-spec planar + dongle',
      () {
        const planarNull = GearItem(
          id: 'custom_planar',
          category: GearCategory.transducer,
          brand: 'Custom',
          model: 'Planar X',
          archetype: GearArchetype.planarHeadphone,
          isCustom: true,
        );
        final dongleNull = _dac(
          id: 'dongle_null',
          archetype: GearArchetype.usbDongle,
          outputs: const [DacOutputSpec(termination: SourceTermination.se35)],
        );

        final report = advisor.audit(
          dacAmp: dongleNull,
          transducer: planarNull,
        );
        final finding = report.findingFor(RigAuditTopic.headroom)!;
        expect(finding.severity, RigFindingSeverity.caution);
        expect(finding.isQualitativeArchetypeFallback, isTrue);
      },
    );
  });

  group('noise floor & hiss checks', () {
    test(
      'detects quiet (<15), caution (15-22), and hiss risk (>=22 dB SPL)',
      () {
        // 130 dB/Vrms very sensitive IEM
        final sensitiveIem = _iem(
          id: 'sens',
          impedanceOhm: 10.0,
          sensitivityDbPerVrms: 130.0,
        );
        // 1 uVrms -> 130 + 20*log10(1e-6) = 130 - 120 = 10 dB SPL (pass)
        final quietDac = _dac(
          id: 'q',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              noiseFloorUvr: 1.0,
            ),
          ],
        );
        // 3 uVrms -> 130 - 110.46 = 19.54 dB SPL (caution)
        final medDac = _dac(
          id: 'm',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              noiseFloorUvr: 3.0,
            ),
          ],
        );
        // 5 uVrms -> 130 - 106.02 = 23.98 dB SPL (warning)
        final noisyDac = _dac(
          id: 'n',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              noiseFloorUvr: 5.0,
            ),
          ],
        );

        expect(
          advisor
              .audit(dacAmp: quietDac, transducer: sensitiveIem)
              .findingFor(RigAuditTopic.noiseFloor)!
              .severity,
          RigFindingSeverity.pass,
        );
        expect(
          advisor
              .audit(dacAmp: medDac, transducer: sensitiveIem)
              .findingFor(RigAuditTopic.noiseFloor)!
              .severity,
          RigFindingSeverity.caution,
        );
        expect(
          advisor
              .audit(dacAmp: noisyDac, transducer: sensitiveIem)
              .findingFor(RigAuditTopic.noiseFloor)!
              .severity,
          RigFindingSeverity.warning,
        );
      },
    );
  });

  group('physical connector & electrical safety checks', () {
    test(
      'warns on QDC vs 2-Pin mismatch and SE cable into Balanced-only DAC',
      () {
        final qdcIem = _iem(id: 'qdc', connector: TransducerConnector.qdc);
        final twoPinSeCable = _cable(
          id: 'c_se',
          transducerConnector: TransducerConnector.twoPin078,
          sourcePlug: SourceTermination.se35,
        );
        final balOnlyDac = _dac(
          id: 'bal_only',
          outputs: const [DacOutputSpec(termination: SourceTermination.bal44)],
        );

        final report = advisor.audit(
          dacAmp: balOnlyDac,
          cable: twoPinSeCable,
          transducer: qdcIem,
        );
        final conn = report.findingFor(RigAuditTopic.connectors)!;
        expect(conn.severity, RigFindingSeverity.warning);
        expect(conn.explanation, contains('QDC'));
        expect(conn.explanation, contains('BAHAYA LISTRIK'));
      },
    );

    test('accepts modular cable matching 4.4mm DAC output and 0.78mm IEM', () {
      final twoPinIem = _iem(
        id: 'iem',
        connector: TransducerConnector.twoPin078,
      );
      final modularCable = _cable(
        id: 'mod',
        transducerConnector: TransducerConnector.twoPin078,
        sourcePlug: SourceTermination.se35,
        interchangeablePlugs: const [SourceTermination.bal44],
        isBalanced: true,
      );
      final balDac = _dac(
        id: 'bal',
        outputs: const [DacOutputSpec(termination: SourceTermination.bal44)],
      );

      final report = advisor.audit(
        dacAmp: balDac,
        cable: modularCable,
        transducer: twoPinIem,
      );
      expect(
        report.findingFor(RigAuditTopic.connectors)!.severity,
        RigFindingSeverity.pass,
      );
      expect(report.activeDacPort?.termination, SourceTermination.bal44);
    });
  });

  group('tuning, cable zero snake-oil, what-if swap & markdown summary', () {
    test(
      'compareSwap computes deltas and formatRigSummary formats Markdown',
      () {
        final iem = _iem(
          id: 'iem_1',
          brand: 'Truthear',
          model: 'Hexa',
          impedanceOhm: 20.5,
          sensitivityDbPerVrms: 120.0,
          tuningProfile: TuningProfile.neutralHarman,
        );
        final smallDongle = _dac(
          id: 'dongle_se',
          model: 'Mini SE',
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.se35,
              outputImpedanceOhm: 2.0,
              maxVoltageVrms: 1.0,
              noiseFloorUvr: 4.0,
            ),
          ],
        );
        final cleanBalanced = _dac(
          id: 'desktop_bal',
          model: 'Balanced Pro',
          formFactor: DacAmpFormFactor.desktop,
          outputs: const [
            DacOutputSpec(
              termination: SourceTermination.bal44,
              outputImpedanceOhm: 0.2,
              maxVoltageVrms: 4.0,
              noiseFloorUvr: 1.5,
            ),
          ],
        );

        final rig = RigSetup(
          id: 'rig_1',
          name: 'Setup Meja',
          soundPreference: SoundPreference.neutralHarman,
          createdAt: DateTime.utc(2026, 12, 8),
          updatedAt: DateTime.utc(2026, 12, 8),
        );

        final diff = advisor.compareSwap(
          currentRig: rig,
          slot: RigSlot.dacAmp,
          currentDacAmp: smallDongle,
          currentTransducer: iem,
          replacement: cleanBalanced,
        );

        expect(
          diff.peakSplDeltaDb,
          closeTo(12.04, 0.1),
        ); // 1V -> 4V = +12.04 dB
        expect(diff.dampingRatioDelta, greaterThan(50.0));
        expect(diff.noiseSplDeltaDb, lessThan(-5.0));

        final summary = advisor.formatRigSummary(diff.after, rigName: rig.name);
        expect(summary, contains('### Setup Meja'));
        expect(summary, contains('Truthear Hexa'));
        expect(
          summary,
          contains('tidak menggantikan koreksi respons frekuensi via PEQ'),
        );
      },
    );
  });
}
