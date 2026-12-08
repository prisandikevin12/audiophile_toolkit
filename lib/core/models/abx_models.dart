import 'audio_file_info.dart';

enum AbxSetupMode { twoFiles, quickCompare }

enum AbxSource {
  a,
  b;

  String get label => this == AbxSource.a ? 'A' : 'B';
}

enum AbxSlot {
  a,
  b,
  x;

  String get label => switch (this) {
        AbxSlot.a => 'A',
        AbxSlot.b => 'B',
        AbxSlot.x => 'X',
      };
}

enum AbxSessionStatus { setup, preparing, active, finished, aborted }

enum AbxSignificanceLevel { strong, moderate, suggestive, none }

class AbxQuickComparePreset {
  const AbxQuickComparePreset({
    required this.format,
    required this.bitrateKbps,
  });

  final AudioOutputFormat format;
  final int bitrateKbps;

  static const List<int> mp3BitratesKbps = [128, 192, 320];
  static const List<int> opusBitratesKbps = [96, 128, 192];

  static const List<AbxQuickComparePreset> defaults = [
    AbxQuickComparePreset(format: AudioOutputFormat.mp3, bitrateKbps: 128),
    AbxQuickComparePreset(format: AudioOutputFormat.mp3, bitrateKbps: 192),
    AbxQuickComparePreset(format: AudioOutputFormat.mp3, bitrateKbps: 320),
    AbxQuickComparePreset(format: AudioOutputFormat.opus, bitrateKbps: 96),
    AbxQuickComparePreset(format: AudioOutputFormat.opus, bitrateKbps: 128),
    AbxQuickComparePreset(format: AudioOutputFormat.opus, bitrateKbps: 192),
  ];

  static const AbxQuickComparePreset defaultPreset = AbxQuickComparePreset(
    format: AudioOutputFormat.mp3,
    bitrateKbps: 128,
  );

  bool get isSupported =>
      (format == AudioOutputFormat.mp3 &&
          mp3BitratesKbps.contains(bitrateKbps)) ||
      (format == AudioOutputFormat.opus &&
          opusBitratesKbps.contains(bitrateKbps));

  String get label => '${format.label} $bitrateKbps kbps';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AbxQuickComparePreset &&
          runtimeType == other.runtimeType &&
          format == other.format &&
          bitrateKbps == other.bitrateKbps;

  @override
  int get hashCode => Object.hash(format, bitrateKbps);
}

class AbxLoopSegment {
  static const int minDurationMs = 2000;

  const AbxLoopSegment({
    required this.startMs,
    required this.endMs,
  });

  final int startMs;
  final int endMs;

  int get durationMs => endMs - startMs;

  bool get isValid =>
      startMs >= 0 && endMs > startMs && durationMs >= minDurationMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AbxLoopSegment &&
          runtimeType == other.runtimeType &&
          startMs == other.startMs &&
          endMs == other.endMs;

  @override
  int get hashCode => Object.hash(startMs, endMs);
}

class AbxConfig {
  static const List<int> supportedTrialCounts = [10, 16, 20];
  static const int defaultTrialCount = 16;

  const AbxConfig({
    required this.mode,
    required this.sourceAPath,
    this.sourceBPath,
    this.quickComparePreset,
    this.trialCount = defaultTrialCount,
    this.loudnessMatch = true,
    this.loopSegment,
  });

  final AbxSetupMode mode;
  final String sourceAPath;
  final String? sourceBPath;
  final AbxQuickComparePreset? quickComparePreset;
  final int trialCount;
  final bool loudnessMatch;
  final AbxLoopSegment? loopSegment;
}

class AbxLoudnessStats {
  const AbxLoudnessStats({
    required this.integratedLufs,
    required this.truePeakDbTp,
  });

  final double integratedLufs;
  final double truePeakDbTp;

  bool get isFinite => integratedLufs.isFinite && truePeakDbTp.isFinite;
}

class AbxLoudnessReport {
  const AbxLoudnessReport({
    required this.applied,
    this.sourceALufs,
    this.sourceBLufs,
    this.sourceATruePeakDbTp,
    this.sourceBTruePeakDbTp,
    this.gainADb = 0.0,
    this.gainBDb = 0.0,
    this.initialDeltaLu,
    this.note,
  });

  final bool applied;
  final double? sourceALufs;
  final double? sourceBLufs;
  final double? sourceATruePeakDbTp;
  final double? sourceBTruePeakDbTp;
  final double gainADb;
  final double gainBDb;
  final double? initialDeltaLu;
  final String? note;
}

class AbxRevealedPairInfo {
  const AbxRevealedPairInfo({
    required this.trackA,
    required this.trackB,
    required this.mode,
    this.quickComparePreset,
    required this.loudnessReport,
    this.loopSegment,
    required this.targetSampleRateHz,
    required this.effectiveDurationMs,
  });

  final AudioFileInfo trackA;
  final AudioFileInfo trackB;
  final AbxSetupMode mode;
  final AbxQuickComparePreset? quickComparePreset;
  final AbxLoudnessReport loudnessReport;
  final AbxLoopSegment? loopSegment;
  final int targetSampleRateHz;
  final int effectiveDurationMs;
}

class AbxPreparedPair {
  const AbxPreparedPair({
    required this.wavAPath,
    required this.wavBPath,
    required this.tempDirPath,
    required this.sampleRateHz,
    required this.effectiveDurationMs,
    required this.revealedInfo,
    this.warnings = const [],
  });

  final String wavAPath;
  final String wavBPath;
  final String tempDirPath;
  final int sampleRateHz;
  final int effectiveDurationMs;
  final AbxRevealedPairInfo revealedInfo;
  final List<String> warnings;
}

class AbxTrial {
  const AbxTrial({
    required this.roundNumber,
    required this.actualX,
    required this.guess,
    required this.playedX,
  });

  final int roundNumber;
  final AbxSource actualX;
  final AbxSource guess;
  final bool playedX;

  bool get isCorrect => actualX == guess;
}

class AbxInterpretation {
  const AbxInterpretation({
    required this.level,
    required this.headline,
    required this.detail,
    required this.disclaimer,
  });

  final AbxSignificanceLevel level;
  final String headline;
  final String detail;
  final String disclaimer;
}

class AbxResult {
  const AbxResult({
    required this.trials,
    required this.correctCount,
    required this.totalCount,
    required this.pValue,
    required this.interpretation,
    required this.revealedInfo,
    required this.completedAt,
  });

  final List<AbxTrial> trials;
  final int correctCount;
  final int totalCount;
  final double pValue;
  final AbxInterpretation interpretation;
  final AbxRevealedPairInfo revealedInfo;
  final DateTime completedAt;

  double get accuracyPercent =>
      totalCount == 0 ? 0.0 : (correctCount / totalCount) * 100.0;
}

/// Public UI state exposed during ABX sessions.
/// Never carries hidden X assignments or source identity before completion.
class AbxPublicSessionState {
  const AbxPublicSessionState({
    required this.status,
    required this.currentRound,
    required this.totalRounds,
    required this.hasPlayedXInCurrentRound,
    required this.completedRoundsCount,
    this.result,
  });

  const AbxPublicSessionState.initial()
      : status = AbxSessionStatus.setup,
        currentRound = 0,
        totalRounds = 0,
        hasPlayedXInCurrentRound = false,
        completedRoundsCount = 0,
        result = null;

  final AbxSessionStatus status;
  final int currentRound;
  final int totalRounds;
  final bool hasPlayedXInCurrentRound;
  final int completedRoundsCount;
  final AbxResult? result;

  bool get canSubmitGuess =>
      status == AbxSessionStatus.active && hasPlayedXInCurrentRound;
}
