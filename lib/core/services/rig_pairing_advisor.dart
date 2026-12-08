import 'dart:math' as math;
import '../models/gear_models.dart';

class RigPairingAdvisor {
  const RigPairingAdvisor();

  static double _log10(double x) => math.log(x) / math.ln10;

  DacOutputSpec? resolveActiveDacPort({
    GearItem? dacAmp,
    GearItem? cable,
    SourceTermination? preferredTermination,
  }) {
    final outputs = dacAmp?.dacAmpSpecs?.outputs ?? const [];
    if (outputs.isEmpty) return null;

    if (preferredTermination != null) {
      for (final port in outputs) {
        if (port.termination == preferredTermination) return port;
      }
    }

    final cablePlugs = cable?.cableSpecs?.allSupportedPlugs ?? const [];
    if (cablePlugs.isNotEmpty) {
      for (final plug in cablePlugs) {
        for (final port in outputs) {
          if (port.termination == plug) return port;
        }
      }
    }

    for (final port in outputs) {
      if (port.termination == SourceTermination.se35) return port;
    }
    return outputs.first;
  }

  RigAuditReport audit({
    GearItem? dacAmp,
    GearItem? cable,
    GearItem? transducer,
    GearItem? eartipFilter,
    SourceTermination? preferredTermination,
    SoundPreference soundPreference = SoundPreference.neutralHarman,
    double targetPeakSplDb = RigSetup.defaultTargetPeakSplDb,
  }) {
    final activePort = resolveActiveDacPort(
      dacAmp: dacAmp,
      cable: cable,
      preferredTermination: preferredTermination,
    );

    final dampingEval = _evaluateDamping(
      dacAmp: dacAmp,
      activePort: activePort,
      transducer: transducer,
    );

    final headroomEval = _evaluateHeadroom(
      dacAmp: dacAmp,
      activePort: activePort,
      transducer: transducer,
      targetPeakSplDb: targetPeakSplDb,
    );

    final noiseEval = _evaluateNoiseFloor(
      dacAmp: dacAmp,
      activePort: activePort,
      transducer: transducer,
    );

    final connectorFinding = _evaluateConnectors(
      dacAmp: dacAmp,
      cable: cable,
      transducer: transducer,
      preferredTermination: preferredTermination,
      activePort: activePort,
    );

    final tuningFinding = _evaluateTuning(
      transducer: transducer,
      eartipFilter: eartipFilter,
      preference: soundPreference,
    );

    final cableFinding = _evaluateCableErgonomics(
      dacAmp: dacAmp,
      cable: cable,
      activePort: activePort,
    );

    return RigAuditReport(
      dacAmp: dacAmp,
      cable: cable,
      transducer: transducer,
      eartipFilter: eartipFilter,
      activeDacPort: activePort,
      soundPreference: soundPreference,
      targetPeakSplDb: targetPeakSplDb,
      findings: [
        dampingEval.finding,
        headroomEval.finding,
        noiseEval.finding,
        connectorFinding,
        tuningFinding,
        cableFinding,
      ],
      dampingRatio: dampingEval.ratio,
      requiredPowerMw: headroomEval.requiredPowerMw,
      requiredVoltageVrms: headroomEval.requiredVoltageVrms,
      availablePowerMw: headroomEval.availablePowerMw,
      availableVoltageVrms: headroomEval.availableVoltageVrms,
      achievablePeakSplDb: headroomEval.achievablePeakSplDb,
      estimatedNoiseSplDb: noiseEval.estimatedNoiseSplDb,
    );
  }

  RigSwapDiff compareSwap({
    required RigSetup currentRig,
    required RigSlot slot,
    GearItem? currentDacAmp,
    GearItem? currentCable,
    GearItem? currentTransducer,
    GearItem? currentEartipFilter,
    GearItem? replacement,
  }) {
    final before = audit(
      dacAmp: currentDacAmp,
      cable: currentCable,
      transducer: currentTransducer,
      eartipFilter: currentEartipFilter,
      preferredTermination: currentRig.preferredTermination,
      soundPreference: currentRig.soundPreference,
      targetPeakSplDb: currentRig.targetPeakSplDb,
    );

    final after = audit(
      dacAmp: slot == RigSlot.dacAmp ? replacement : currentDacAmp,
      cable: slot == RigSlot.cable ? replacement : currentCable,
      transducer: slot == RigSlot.transducer ? replacement : currentTransducer,
      eartipFilter: slot == RigSlot.eartipFilter
          ? replacement
          : currentEartipFilter,
      preferredTermination: currentRig.preferredTermination,
      soundPreference: currentRig.soundPreference,
      targetPeakSplDb: currentRig.targetPeakSplDb,
    );

    double? dampingDelta;
    if (before.dampingRatio != null &&
        after.dampingRatio != null &&
        before.dampingRatio!.isFinite &&
        after.dampingRatio!.isFinite) {
      dampingDelta = after.dampingRatio! - before.dampingRatio!;
    }

    double? splDelta;
    if (before.achievablePeakSplDb != null &&
        after.achievablePeakSplDb != null) {
      splDelta = after.achievablePeakSplDb! - before.achievablePeakSplDb!;
    }

    double? noiseDelta;
    if (before.estimatedNoiseSplDb != null &&
        after.estimatedNoiseSplDb != null) {
      noiseDelta = after.estimatedNoiseSplDb! - before.estimatedNoiseSplDb!;
    }

    final highlights = <String>[];
    if (splDelta != null && splDelta.abs() >= 0.2) {
      final sign = splDelta > 0 ? '+' : '';
      highlights.add(
        'Headroom puncak SPL: $sign${splDelta.toStringAsFixed(1)} dB',
      );
    }
    if (dampingDelta != null && dampingDelta.abs() >= 0.5) {
      final sign = dampingDelta > 0 ? '+' : '';
      highlights.add('Rasio damping: $sign${dampingDelta.toStringAsFixed(1)}x');
    } else if (before.dampingRatio != after.dampingRatio &&
        after.dampingRatio == double.infinity) {
      highlights.add('Rasio damping meningkat ke ideal (~0 Ohm output).');
    }
    if (noiseDelta != null && noiseDelta.abs() >= 1.0) {
      final sign = noiseDelta > 0 ? '+' : '';
      highlights.add(
        'Noise floor latar: $sign${noiseDelta.toStringAsFixed(1)} dB SPL',
      );
    }

    for (final topic in RigAuditTopic.values) {
      final prev = before.findingFor(topic);
      final next = after.findingFor(topic);
      if (prev != null && next != null && prev.severity != next.severity) {
        highlights.add(
          '${topic.label}: ${prev.severity.label} -> ${next.severity.label}',
        );
      }
    }

    if (highlights.isEmpty) {
      highlights.add('Tidak ada perubahan signifikan pada parameter terukur.');
    }

    return RigSwapDiff(
      slot: slot,
      before: before,
      after: after,
      dampingRatioDelta: dampingDelta,
      peakSplDeltaDb: splDelta,
      noiseSplDeltaDb: noiseDelta,
      highlights: List<String>.unmodifiable(highlights),
    );
  }

  String formatRigSummary(RigAuditReport report, {String? rigName}) {
    final buf = StringBuffer();
    buf.writeln(
      '### ${rigName != null && rigName.trim().isNotEmpty ? rigName.trim() : 'Ringkasan Rig Audio'}',
    );
    buf.writeln(
      '- **DAC / Amp:** ${report.dacAmp?.displayName ?? '(Belum dipilih)'}'
      '${report.activeDacPort != null ? ' [${report.activeDacPort!.termination.label}]' : ''}',
    );
    buf.writeln(
      '- **Kabel:** ${report.cable?.displayName ?? 'Kabel bawaan / belum dipilih'}',
    );
    buf.writeln(
      '- **IEM / Headphone:** ${report.transducer?.displayName ?? '(Belum dipilih)'}',
    );
    if (report.eartipFilter != null) {
      buf.writeln('- **Eartip / Filter:** ${report.eartipFilter!.displayName}');
    }
    buf.writeln(
      '- **Preferensi & Target:** ${report.soundPreference.label} • Target puncak ${report.targetPeakSplDb.round()} dB SPL',
    );
    buf.writeln();
    buf.writeln('**Hasil Audit Pairing (${report.overallSeverity.label}):**');
    for (final finding in report.findings) {
      final badge = '[${finding.severity.label.toUpperCase()}]';
      final metric = finding.metricSummary != null
          ? ' (${finding.metricSummary})'
          : '';
      buf.writeln(
        '- $badge **${finding.title}**$metric: ${finding.explanation}',
      );
    }
    return buf.toString().trimRight();
  }

  ({RigAuditFinding finding, double? ratio}) _evaluateDamping({
    GearItem? dacAmp,
    DacOutputSpec? activePort,
    GearItem? transducer,
  }) {
    final zOut = activePort?.outputImpedanceOhm;
    final tSpecs = transducer?.transducerSpecs;
    final zLoad = tSpecs?.impedanceOhm;
    final multiBaRisk =
        (tSpecs?.driverTopologyRisk ?? false) ||
        transducer?.archetype == GearArchetype.multiBaHybridIem;

    if (zOut != null && zLoad != null && zLoad > 0) {
      if (zOut <= 0.0) {
        return (
          ratio: double.infinity,
          finding: RigAuditFinding(
            topic: RigAuditTopic.damping,
            severity: RigFindingSeverity.pass,
            title: 'Impedansi Output Ideal (~0 Ohm)',
            explanation:
                'Impedansi output mendekati 0 Ohm terhadap beban ${zLoad.toStringAsFixed(1)} Ohm sehingga respons frekuensi tetap akurat.',
            metricSummary: '~0.0 Ω out / ${zLoad.toStringAsFixed(1)} Ω load',
          ),
        );
      }

      final ratio = zLoad / zOut;
      final summary =
          '${ratio.toStringAsFixed(1)}x (${zOut.toStringAsFixed(1)} Ω vs ${zLoad.toStringAsFixed(1)} Ω)';

      if (ratio >= 8.0) {
        return (
          ratio: ratio,
          finding: RigAuditFinding(
            topic: RigAuditTopic.damping,
            severity: RigFindingSeverity.pass,
            title: 'Damping Memenuhi Aturan 1/8',
            explanation:
                'Rasio impedansi ${ratio.toStringAsFixed(1)}x menjaga respons frekuensi tetap netral tanpa pergeseran akibat impedansi output.',
            metricSummary: summary,
          ),
        );
      }

      if (ratio >= 4.0) {
        return (
          ratio: ratio,
          finding: RigAuditFinding(
            topic: RigAuditTopic.damping,
            severity: RigFindingSeverity.caution,
            title: 'Rasio Damping Sedikit Ketat',
            explanation: multiBaRisk
                ? 'Rasio ${ratio.toStringAsFixed(1)}x sedikit di bawah target 8x. Pada IEM multi-BA/hybrid, kurva impedansi yang bervariasi dapat menggeser keseimbangan tonal sekitar 0.5–1.5 dB.'
                : 'Rasio ${ratio.toStringAsFixed(1)}x di bawah target ideal 8x; masih aman untuk single dynamic/planar, namun berpotensi sedikit mengubah tonal jika kurva impedansi tidak rata.',
            metricSummary: summary,
          ),
        );
      }

      return (
        ratio: ratio,
        finding: RigAuditFinding(
          topic: RigAuditTopic.damping,
          severity: RigFindingSeverity.warning,
          title: 'Impedansi Output Terlalu Tinggi (< 1/4 Beban)',
          explanation: multiBaRisk
              ? 'Rasio hanya ${ratio.toStringAsFixed(1)}x (< 8x). Pada IEM multi-BA/hybrid dengan crossover kompleks, hal ini berisiko menggeser respons frekuensi (bass, vokal, atau treble) secara nyata.'
              : 'Rasio damping hanya ${ratio.toStringAsFixed(1)}x; faktor redam rendah dan berpotensi menggeser tonalitas driver dengan kurva impedansi tak datar.',
          metricSummary: summary,
        ),
      );
    }

    // Archetype-based qualitative guidance when exact impedance specs are null.
    if (dacAmp?.archetype == GearArchetype.tubeOtlAmp &&
        (multiBaRisk ||
            transducer?.archetype == GearArchetype.singleDdIem ||
            transducer?.archetype == GearArchetype.planarHeadphone ||
            tSpecs?.formFactor == TransducerFormFactor.iem)) {
      return (
        ratio: null,
        finding: const RigAuditFinding(
          topic: RigAuditTopic.damping,
          severity: RigFindingSeverity.warning,
          title: 'Risiko Impedansi Tinggi pada Amp Tube OTL',
          explanation:
              'Amplifier Tube OTL umumnya memiliki impedansi output puluhan ohm. Tidak ideal untuk IEM sensitif/multi-BA atau planar impedansi rendah karena berisiko menggeser tonal & kurang efisien.',
          isQualitativeArchetypeFallback: true,
        ),
      );
    }

    if (multiBaRisk && dacAmp?.archetype == GearArchetype.phoneAudioJack) {
      return (
        ratio: null,
        finding: const RigAuditFinding(
          topic: RigAuditTopic.damping,
          severity: RigFindingSeverity.caution,
          title: 'Periksa Impedansi Output Port Bawaan',
          explanation:
              'Jack bawaan laptop/ponsel terkadang memiliki impedansi output > 2–10 Ohm yang dapat menggeser tonal IEM multi-BA/hybrid. Gunakan USB dongle berimpedansi output < 1 Ohm bila ragu.',
          isQualitativeArchetypeFallback: true,
        ),
      );
    }

    return (
      ratio: null,
      finding: const RigAuditFinding(
        topic: RigAuditTopic.damping,
        severity: RigFindingSeverity.skipped,
        title: 'Cek Damping Dilewati',
        explanation:
            'Data impedansi transducer atau impedansi output DAC/Amp belum lengkap.',
      ),
    );
  }

  ({
    RigAuditFinding finding,
    double? requiredPowerMw,
    double? requiredVoltageVrms,
    double? availablePowerMw,
    double? availableVoltageVrms,
    double? achievablePeakSplDb,
  })
  _evaluateHeadroom({
    GearItem? dacAmp,
    DacOutputSpec? activePort,
    GearItem? transducer,
    required double targetPeakSplDb,
  }) {
    final tSpecs = transducer?.transducerSpecs;
    final zLoad = tSpecs?.impedanceOhm;
    final sMw = tSpecs?.sensitivityDbPerMw;
    final sVrms = tSpecs?.effectiveSensitivityDbPerVrms;

    double? reqMw;
    double? reqV;
    if (sMw != null && zLoad != null && zLoad > 0) {
      reqMw = math.pow(10.0, (targetPeakSplDb - sMw) / 10.0).toDouble();
      reqV = math.sqrt((reqMw / 1000.0) * zLoad);
    } else if (sVrms != null) {
      reqV = math.pow(10.0, (targetPeakSplDb - sVrms) / 20.0).toDouble();
      if (zLoad != null && zLoad > 0) {
        reqMw = ((reqV * reqV) / zLoad) * 1000.0;
      }
    }

    double? availV;
    double? availMw;
    if (activePort != null) {
      double? vCap = activePort.maxVoltageVrms;
      if (vCap == null &&
          zLoad != null &&
          zLoad >= 150.0 &&
          activePort.maxPowerMwAt300Ohm != null &&
          activePort.maxPowerMwAt300Ohm! > 0) {
        vCap = math.sqrt((activePort.maxPowerMwAt300Ohm! / 1000.0) * 300.0);
      }
      if (vCap == null &&
          activePort.maxPowerMwAt32Ohm != null &&
          activePort.maxPowerMwAt32Ohm! > 0) {
        vCap = math.sqrt((activePort.maxPowerMwAt32Ohm! / 1000.0) * 32.0);
      }

      // Apply conservative current cap below 32 Ohm using 32 Ohm rated power.
      if (zLoad != null &&
          zLoad > 0 &&
          zLoad < 32.0 &&
          activePort.maxPowerMwAt32Ohm != null &&
          activePort.maxPowerMwAt32Ohm! > 0) {
        final iMax = math.sqrt((activePort.maxPowerMwAt32Ohm! / 1000.0) / 32.0);
        final vCurrentCap = iMax * zLoad;
        vCap = vCap == null ? vCurrentCap : math.min(vCap, vCurrentCap);
      }

      // If high-Z spec exists and load >= 150 Ohm, cap voltage with 300 Ohm spec too.
      if (zLoad != null &&
          zLoad >= 150.0 &&
          activePort.maxPowerMwAt300Ohm != null &&
          activePort.maxPowerMwAt300Ohm! > 0) {
        final v300 = math.sqrt(
          (activePort.maxPowerMwAt300Ohm! / 1000.0) * 300.0,
        );
        vCap = vCap == null ? v300 : math.min(vCap, v300);
      }

      availV = vCap;
      if (availV != null && zLoad != null && zLoad > 0) {
        availMw = ((availV * availV) / zLoad) * 1000.0;
      } else if (zLoad == 32.0 && activePort.maxPowerMwAt32Ohm != null) {
        availMw = activePort.maxPowerMwAt32Ohm;
      }
    }

    double? peakSpl;
    if (sVrms != null && availV != null && availV > 0) {
      peakSpl = sVrms + 20.0 * _log10(availV);
    } else if (sMw != null && availMw != null && availMw > 0) {
      peakSpl = sMw + 10.0 * _log10(availMw);
    }

    if (peakSpl != null) {
      final summary =
          'Maks ${peakSpl.toStringAsFixed(1)} dB SPL (target ${targetPeakSplDb.round()} dB)';
      final reqNote = reqV != null
          ? 'Kebutuhan ${reqV.toStringAsFixed(2)} Vrms'
                '${reqMw != null ? ' (${reqMw.toStringAsFixed(2)} mW)' : ''}.'
          : '';

      if (peakSpl >= targetPeakSplDb + 3.0) {
        return (
          requiredPowerMw: reqMw,
          requiredVoltageVrms: reqV,
          availablePowerMw: availMw,
          availableVoltageVrms: availV,
          achievablePeakSplDb: peakSpl,
          finding: RigAuditFinding(
            topic: RigAuditTopic.headroom,
            severity: RigFindingSeverity.pass,
            title: 'Headroom Daya Cukup & Lega',
            explanation:
                '$reqNote Port aktif mampu mendorong hingga ~${peakSpl.toStringAsFixed(1)} dB SPL (cadangan +${(peakSpl - targetPeakSplDb).toStringAsFixed(1)} dB untuk dinamika & preamp PEQ).',
            metricSummary: summary,
          ),
        );
      }

      if (peakSpl >= targetPeakSplDb) {
        return (
          requiredPowerMw: reqMw,
          requiredVoltageVrms: reqV,
          availablePowerMw: availMw,
          availableVoltageVrms: availV,
          achievablePeakSplDb: peakSpl,
          finding: RigAuditFinding(
            topic: RigAuditTopic.headroom,
            severity: RigFindingSeverity.caution,
            title: 'Headroom Cukup tetapi Tipis',
            explanation:
                '$reqNote Puncak ~${peakSpl.toStringAsFixed(1)} dB SPL terpenuhi, namun jika memakai Preamp PEQ negatif (-4 s/d -6 dB), headroom bisa mepet pada volume tinggi.',
            metricSummary: summary,
          ),
        );
      }

      final hasBalancedUpgrade =
          activePort != null &&
          !activePort.termination.isBalanced &&
          (dacAmp?.dacAmpSpecs?.outputs.any((o) => o.termination.isBalanced) ??
              false);

      return (
        requiredPowerMw: reqMw,
        requiredVoltageVrms: reqV,
        availablePowerMw: availMw,
        availableVoltageVrms: availV,
        achievablePeakSplDb: peakSpl,
        finding: RigAuditFinding(
          topic: RigAuditTopic.headroom,
          severity: RigFindingSeverity.warning,
          title:
              'Daya / Tegangan Kurang untuk Puncak ${targetPeakSplDb.round()} dB',
          explanation:
              '$reqNote Port aktif hanya mencapai ~${peakSpl.toStringAsFixed(1)} dB SPL.${hasBalancedUpgrade ? ' DAC Anda punya port Balanced dengan tegangan lebih tinggi (butuh kabel balanced).' : ' Pertimbangkan amp bertegangan/arus lebih besar.'}',
          metricSummary: summary,
        ),
      );
    }

    // Qualitative archetype fallback when specs are null.
    final hardToDrive =
        transducer?.archetype == GearArchetype.planarHeadphone ||
        transducer?.archetype == GearArchetype.highZDynamicHeadphone;
    final modestSource =
        dacAmp?.archetype == GearArchetype.phoneAudioJack ||
        dacAmp?.archetype == GearArchetype.usbDongle;

    if (hardToDrive && modestSource) {
      return (
        requiredPowerMw: reqMw,
        requiredVoltageVrms: reqV,
        availablePowerMw: availMw,
        availableVoltageVrms: availV,
        achievablePeakSplDb: null,
        finding: const RigAuditFinding(
          topic: RigAuditTopic.headroom,
          severity: RigFindingSeverity.caution,
          title: 'Potensi Kekurangan Headroom (Panduan Arketipe)',
          explanation:
              'Headphone planar atau dynamic impedansi tinggi umumnya butuh ayunan tegangan/arus lebih besar daripada jack ponsel atau dongle standar, terlebih jika memakai preamp PEQ negatif.',
          isQualitativeArchetypeFallback: true,
        ),
      );
    }

    return (
      requiredPowerMw: reqMw,
      requiredVoltageVrms: reqV,
      availablePowerMw: availMw,
      availableVoltageVrms: availV,
      achievablePeakSplDb: null,
      finding: const RigAuditFinding(
        topic: RigAuditTopic.headroom,
        severity: RigFindingSeverity.skipped,
        title: 'Cek Headroom Dilewati',
        explanation:
            'Data sensitivitas transducer atau daya/tegangan DAC/Amp belum lengkap.',
      ),
    );
  }

  ({RigAuditFinding finding, double? estimatedNoiseSplDb}) _evaluateNoiseFloor({
    GearItem? dacAmp,
    DacOutputSpec? activePort,
    GearItem? transducer,
  }) {
    final tSpecs = transducer?.transducerSpecs;
    final sVrms = tSpecs?.effectiveSensitivityDbPerVrms;
    final sMw = tSpecs?.effectiveSensitivityDbPerMw;

    double? noiseVrms;
    if (activePort?.noiseFloorUvr != null && activePort!.noiseFloorUvr! > 0) {
      noiseVrms = activePort.noiseFloorUvr! * 1e-6;
    } else if (activePort?.snrDb != null &&
        activePort?.maxVoltageVrms != null &&
        activePort!.maxVoltageVrms! > 0) {
      noiseVrms =
          activePort.maxVoltageVrms! *
          math.pow(10.0, -activePort.snrDb! / 20.0).toDouble();
    }

    if (sVrms != null && noiseVrms != null && noiseVrms > 0) {
      final noiseSpl = sVrms + 20.0 * _log10(noiseVrms);
      final summary = '${noiseSpl.toStringAsFixed(1)} dB SPL latar';

      if (noiseSpl >= 22.0) {
        return (
          estimatedNoiseSplDb: noiseSpl,
          finding: RigAuditFinding(
            topic: RigAuditTopic.noiseFloor,
            severity: RigFindingSeverity.warning,
            title: 'Risiko Hiss Latar Terdengar',
            explanation:
                'Estimasi noise latar ~${noiseSpl.toStringAsFixed(1)} dB SPL dengan sensitivitas ${sVrms.toStringAsFixed(1)} dB/Vrms. Pada IEM ini, hiss halus kemungkinan terdengar saat jeda sunyi.',
            metricSummary: summary,
          ),
        );
      }

      if (noiseSpl >= 15.0) {
        return (
          estimatedNoiseSplDb: noiseSpl,
          finding: RigAuditFinding(
            topic: RigAuditTopic.noiseFloor,
            severity: RigFindingSeverity.caution,
            title: 'Noise Floor Perlu Diperhatikan',
            explanation:
                'Estimasi noise latar ~${noiseSpl.toStringAsFixed(1)} dB SPL; masih cukup tenang di ruangan biasa, namun coba gunakan mode Low Gain bila tersedia.',
            metricSummary: summary,
          ),
        );
      }

      return (
        estimatedNoiseSplDb: noiseSpl,
        finding: RigAuditFinding(
          topic: RigAuditTopic.noiseFloor,
          severity: RigFindingSeverity.pass,
          title: 'Latar Belakang Senyap (Bebas Hiss)',
          explanation:
              'Estimasi noise latar hanya ~${noiseSpl.toStringAsFixed(1)} dB SPL — jauh di bawah ambang pendengaran.',
          metricSummary: summary,
        ),
      );
    }

    final ultraSensitive =
        (sVrms != null && sVrms >= 125.0) ||
        (sMw != null && sMw >= 115.0) ||
        transducer?.archetype == GearArchetype.multiBaHybridIem;
    final highPowerAmp =
        (activePort?.maxPowerMwAt32Ohm != null &&
            activePort!.maxPowerMwAt32Ohm! >= 1000.0) ||
        dacAmp?.archetype == GearArchetype.desktopAmp ||
        dacAmp?.archetype == GearArchetype.tubeOtlAmp;

    if (ultraSensitive && highPowerAmp) {
      return (
        estimatedNoiseSplDb: null,
        finding: RigAuditFinding(
          topic: RigAuditTopic.noiseFloor,
          severity: RigFindingSeverity.caution,
          title: 'Periksa Hiss pada IEM Sensitif + Amp Bertenaga Besar',
          explanation:
              'Data noise floor (uVrms) port belum terisi, namun memadukan IEM sensitivitas tinggi dengan amp desktop/tabung berdaya besar rentan menghasilkan hiss atau rentang putar volume yang sempit. Gunakan Low Gain.',
          isQualitativeArchetypeFallback: sVrms == null,
        ),
      );
    }

    return (
      estimatedNoiseSplDb: null,
      finding: const RigAuditFinding(
        topic: RigAuditTopic.noiseFloor,
        severity: RigFindingSeverity.skipped,
        title: 'Cek Noise Floor Dilewati',
        explanation:
            'Data noise floor (uVrms / SNR) port atau sensitivitas Vrms transducer belum lengkap.',
      ),
    );
  }

  RigAuditFinding _evaluateConnectors({
    GearItem? dacAmp,
    GearItem? cable,
    GearItem? transducer,
    SourceTermination? preferredTermination,
    DacOutputSpec? activePort,
  }) {
    final tConn = transducer?.transducerSpecs?.connector;
    final cSpecs = cable?.cableSpecs;
    final dOutputs = dacAmp?.dacAmpSpecs?.outputs ?? const [];

    if (tConn == null && cSpecs == null && dOutputs.isEmpty) {
      return const RigAuditFinding(
        topic: RigAuditTopic.connectors,
        severity: RigFindingSeverity.skipped,
        title: 'Cek Konektor Dilewati',
        explanation:
            'Pilih transducer, kabel, atau DAC/Amp dengan info konektor untuk memverifikasi kecocokan fisik.',
      );
    }

    var worst = RigFindingSeverity.pass;
    final issues = <String>[];

    void escalate(RigFindingSeverity next, String detail) {
      issues.add(detail);
      if (next == RigFindingSeverity.warning ||
          (next == RigFindingSeverity.caution &&
              worst == RigFindingSeverity.pass)) {
        worst = next;
      }
    }

    // 1. Transducer <-> Cable check
    if (tConn != null && cSpecs != null) {
      if (tConn == TransducerConnector.fixedCable) {
        escalate(
          RigFindingSeverity.warning,
          'Transducer memiliki kabel permanen (tidak dapat dilepas) — kabel pengganti terpisah tidak dapat dipasang langsung.',
        );
      } else if (tConn != cSpecs.transducerConnector) {
        final isQdcVs2Pin =
            (tConn == TransducerConnector.qdc &&
                (cSpecs.transducerConnector == TransducerConnector.twoPin078 ||
                    cSpecs.transducerConnector ==
                        TransducerConnector.twoPin075)) ||
            (cSpecs.transducerConnector == TransducerConnector.qdc &&
                (tConn == TransducerConnector.twoPin078 ||
                    tConn == TransducerConnector.twoPin075));
        final is075Vs078 =
            (tConn == TransducerConnector.twoPin075 &&
                cSpecs.transducerConnector == TransducerConnector.twoPin078) ||
            (tConn == TransducerConnector.twoPin078 &&
                cSpecs.transducerConnector == TransducerConnector.twoPin075);

        if (isQdcVs2Pin) {
          escalate(
            RigFindingSeverity.warning,
            'Ketidakcocokan QDC vs 2-Pin standar: konektor QDC berselubung dan sering berpolaritas terbalik — jangan dipaksa masuk.',
          );
        } else if (is075Vs078) {
          escalate(
            RigFindingSeverity.caution,
            'Perbedaan diameter pin 0.75mm vs 0.78mm: pin 0.78mm berisiko melonggarkan soket 0.75mm secara permanen.',
          );
        } else {
          escalate(
            RigFindingSeverity.warning,
            'Konektor tidak cocok: transducer memakai ${tConn.label}, sedangkan kabel berujung ${cSpecs.transducerConnector.label}.',
          );
        }
      }
    }

    // 2. Cable <-> DAC/Amp output check & electrical safety
    if (dOutputs.isNotEmpty) {
      final plugs = cSpecs != null
          ? cSpecs.allSupportedPlugs
          : [?preferredTermination];

      if (plugs.isNotEmpty) {
        final dacHasExactPlug = plugs.any(
          (plug) => dOutputs.any((out) => out.termination == plug),
        );

        if (!dacHasExactPlug) {
          final cableHasAnySe = plugs.any((p) => !p.isBalanced);
          final dacOnlyBalanced = dOutputs.every(
            (out) => out.termination.isBalanced,
          );
          final cableOnlyBalanced = plugs.every((p) => p.isBalanced);
          final dacOnlySe = dOutputs.every(
            (out) => !out.termination.isBalanced,
          );

          if (cableHasAnySe && dacOnlyBalanced) {
            escalate(
              RigFindingSeverity.warning,
              'BAHAYA LISTRIK: DAC/Amp hanya punya output Balanced sedangkan plug kabel Single-Ended. Jangan pernah memakai adapter pasif SE-ke-Balanced karena akan mengkorsletingkan kanal ground/negatif amplifier.',
            );
          } else if (cableOnlyBalanced && dacOnlySe) {
            escalate(
              RigFindingSeverity.caution,
              'Plug kabel Balanced tidak tersedia langsung di DAC/Amp ini (hanya SE). Memakai adapter Balanced-ke-SE aman secara listrik, namun output berjalan dalam mode Single-Ended.',
            );
          } else {
            escalate(
              RigFindingSeverity.caution,
              'Plug kabel (${plugs.map((p) => p.label).join(', ')}) memerlukan adapter fisik yang tepat agar sesuai dengan port DAC (${dOutputs.map((o) => o.termination.label).join(', ')}).',
            );
          }
        }
      }
    }

    if (issues.isEmpty) {
      final connSummary = tConn != null ? tConn.label : '';
      final portSummary = activePort != null
          ? activePort.termination.label
          : '';
      return RigAuditFinding(
        topic: RigAuditTopic.connectors,
        severity: RigFindingSeverity.pass,
        title: 'Konektor Fisik & Terminasi Cocok',
        explanation:
            'Konektor transducer dan terminasi ke port DAC/Amp cocok tanpa memerlukan adapter berisiko.',
        metricSummary: [
          if (connSummary.isNotEmpty) connSummary,
          if (portSummary.isNotEmpty) portSummary,
        ].join(' -> '),
      );
    }

    return RigAuditFinding(
      topic: RigAuditTopic.connectors,
      severity: worst,
      title: worst == RigFindingSeverity.warning
          ? 'Peringatan Konektor / Keselamatan Port'
          : 'Catatan Kecocokan Konektor',
      explanation: issues.join(' '),
    );
  }

  RigAuditFinding _evaluateTuning({
    GearItem? transducer,
    GearItem? eartipFilter,
    required SoundPreference preference,
  }) {
    final baseTuning = transducer?.transducerSpecs?.tuningProfile;
    final tipTendency = eartipFilter?.eartipFilterSpecs?.acousticTendency;

    if (baseTuning == null && tipTendency == null) {
      return const RigAuditFinding(
        topic: RigAuditTopic.tuning,
        severity: RigFindingSeverity.skipped,
        title: 'Evaluasi Tonal Dilewati',
        explanation:
            'Karakter tonal bawaan transducer belum tercatat; Anda tetap dapat menyusun profil EQ khusus di tab PEQ.',
      );
    }

    final tipNote = tipTendency != null
        ? ' ${eartipFilter!.displayName} memberi kecenderungan fisik "${tipTendency.label}" (efek bergantung pada kedalaman & kedap seal telinga).'
        : '';

    final alignment = _scoreTuningAlignment(
      tuning: baseTuning,
      preference: preference,
      tipTendency: tipTendency,
    );

    switch (alignment) {
      case RigFindingSeverity.pass:
        return RigAuditFinding(
          topic: RigAuditTopic.tuning,
          severity: RigFindingSeverity.pass,
          title: 'Karakter Tonal Selaras dengan Preferensi',
          explanation:
              '${transducer?.displayName ?? 'Transducer'} berkarakter "${baseTuning?.label ?? '-'}", selaras dengan target "${preference.label}".$tipNote',
          metricSummary: baseTuning?.label,
        );
      case RigFindingSeverity.caution:
        return RigAuditFinding(
          topic: RigAuditTopic.tuning,
          severity: RigFindingSeverity.caution,
          title: 'Karakter Tonal Cukup Dekat (Dapat Disempurnakan via PEQ)',
          explanation:
              '${transducer?.displayName ?? 'Transducer'} berkarakter "${baseTuning?.label ?? '-'}", agak bergeser dari target "${preference.label}".$tipNote Gunakan saran PEQ di tab PEQ untuk penyesuaian akurat.',
          metricSummary: baseTuning?.label,
        );
      case RigFindingSeverity.warning:
      case RigFindingSeverity.skipped:
        return RigAuditFinding(
          topic: RigAuditTopic.tuning,
          severity: RigFindingSeverity.caution,
          title: 'Karakter Tonal Berbeda dari Target Preferensi',
          explanation:
              '${transducer?.displayName ?? 'Transducer'} berkarakter "${baseTuning?.label ?? '-'}" sedangkan target Anda "${preference.label}".$tipNote Coba preset PEQ awal terlebih dahulu sebelum mengganti perangkat.',
          metricSummary: baseTuning?.label,
        );
    }
  }

  RigFindingSeverity _scoreTuningAlignment({
    TuningProfile? tuning,
    required SoundPreference preference,
    AcousticTendency? tipTendency,
  }) {
    if (tuning == null) return RigFindingSeverity.caution;

    final directMatch = switch (preference) {
      SoundPreference.neutralHarman => tuning == TuningProfile.neutralHarman,
      SoundPreference.warmBassy =>
        tuning == TuningProfile.warmBassy || tuning == TuningProfile.dark,
      SoundPreference.vocalForward => tuning == TuningProfile.vocalForward,
      SoundPreference.brightDetail => tuning == TuningProfile.brightDetail,
      SoundPreference.vShape =>
        tuning == TuningProfile.vShape || tuning == TuningProfile.uShape,
    };
    if (directMatch) return RigFindingSeverity.pass;

    final closeMatch = switch (preference) {
      SoundPreference.neutralHarman =>
        tuning == TuningProfile.vocalForward || tuning == TuningProfile.uShape,
      SoundPreference.warmBassy =>
        tuning == TuningProfile.neutralHarman &&
            tipTendency == AcousticTendency.bassFocus,
      SoundPreference.vocalForward =>
        tuning == TuningProfile.neutralHarman ||
            (tuning == TuningProfile.warmBassy &&
                tipTendency == AcousticTendency.vocalClarity),
      SoundPreference.brightDetail =>
        tuning == TuningProfile.neutralHarman &&
            tipTendency == AcousticTendency.openTreble,
      SoundPreference.vShape =>
        tuning == TuningProfile.warmBassy ||
            tuning == TuningProfile.brightDetail,
    };
    if (closeMatch) return RigFindingSeverity.caution;
    return RigFindingSeverity.warning;
  }

  RigAuditFinding _evaluateCableErgonomics({
    GearItem? dacAmp,
    GearItem? cable,
    DacOutputSpec? activePort,
  }) {
    final cSpecs = cable?.cableSpecs;
    final hasBalancedOptionOnDac =
        dacAmp?.dacAmpSpecs?.outputs.any((o) => o.termination.isBalanced) ??
        false;

    if (cable == null && dacAmp == null) {
      return const RigAuditFinding(
        topic: RigAuditTopic.cableErgonomics,
        severity: RigFindingSeverity.skipped,
        title: 'Ringkasan Kabel & Ergonomi',
        explanation:
            'Kabel pengganti berfokus pada ergonomi, berat, mikrofonik, dan terminasi SE/Balanced (bukan pengganti EQ).',
      );
    }

    final parts = <String>[];
    if (cSpecs != null) {
      parts.add(
        'Terminasi ${cSpecs.isBalanced ? 'Balanced' : 'Single-Ended'} (${cSpecs.sourcePlug.label})',
      );
      if (cSpecs.cableResistanceOhm != null) {
        parts.add(
          'Resistansi ${cSpecs.cableResistanceOhm!.toStringAsFixed(2)} Ohm',
        );
      }
      if (cSpecs.ergonomics.isNotEmpty) {
        parts.add('Ergonomi: ${cSpecs.ergonomics.join(', ')}');
      }
    } else if (activePort != null) {
      parts.add('Port DAC aktif: ${activePort.termination.label}');
    }

    if (activePort != null &&
        !activePort.termination.isBalanced &&
        hasBalancedOptionOnDac) {
      parts.add(
        'DAC memiliki port Balanced terpisah untuk headroom tegangan/daya lebih besar jika dibutuhkan.',
      );
    }

    parts.add(
      'Catatan jujur: kabel dalam kondisi baik tidak menggantikan koreksi respons frekuensi via PEQ.',
    );

    return RigAuditFinding(
      topic: RigAuditTopic.cableErgonomics,
      severity: RigFindingSeverity.pass,
      title: 'Ringkasan Terminasi & Ergonomi Kabel',
      explanation: parts.join('. '),
      metricSummary: cSpecs?.sourcePlug.label ?? activePort?.termination.label,
    );
  }
}
