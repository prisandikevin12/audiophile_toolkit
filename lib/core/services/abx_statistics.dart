import 'package:path/path.dart' as p;
import '../models/abx_models.dart';
import '../models/audio_file_info.dart';
import '../utils/audio_formatters.dart';

class AbxStatistics {
  static const String scientificDisclaimer =
      'Hasil hanya berlaku untuk file, perangkat audio, dan kondisi dengar pada sesi ini; '
      'skor rendah tidak membuktikan kedua file identik secara teknis.';

  /// Exact one-tailed binomial probability P(X >= correct | total, p = 0.5).
  static double binomialPValue(int correct, int total) {
    if (total <= 0) {
      throw ArgumentError.value(total, 'total', 'Jumlah ronde harus > 0.');
    }
    if (correct < 0 || correct > total) {
      throw RangeError.range(correct, 0, total, 'correct');
    }
    if (correct == 0) return 1.0;

    var comb = _binomialCoefficient(total, correct);
    var sum = BigInt.zero;
    for (var i = correct; i <= total; i++) {
      sum += comb;
      if (i < total) {
        comb = (comb * BigInt.from(total - i)) ~/ BigInt.from(i + 1);
      }
    }

    var denom = BigInt.one << total;
    if (total > 1020) {
      final shift = total - 1000;
      sum = sum >> shift;
      denom = denom >> shift;
      if (denom == BigInt.zero) {
        return 0.0;
      }
    }

    return (sum.toDouble() / denom.toDouble()).clamp(0.0, 1.0);
  }

  static BigInt _binomialCoefficient(int n, int k) {
    final m = k > n - k ? n - k : k;
    var result = BigInt.one;
    for (var i = 1; i <= m; i++) {
      result = (result * BigInt.from(n - m + i)) ~/ BigInt.from(i);
    }
    return result;
  }

  static String formatPValue(double pValue) {
    if (pValue < 0.0001) return '< 0.0001';
    return pValue.toStringAsFixed(4);
  }

  static AbxInterpretation interpret(double pValue) {
    if (pValue < 0.01) {
      return const AbxInterpretation(
        level: AbxSignificanceLevel.strong,
        headline: 'Bukti statistik kuat (p < 0,01)',
        detail:
            'Anda dapat membedakan A dan B secara konsisten di atas tebakan acak pada kondisi uji ini.',
        disclaimer: scientificDisclaimer,
      );
    }
    if (pValue < 0.05) {
      return const AbxInterpretation(
        level: AbxSignificanceLevel.moderate,
        headline: 'Bukti statistik cukup signifikan (p < 0,05)',
        detail:
            'Anda mendengar perbedaan antara A dan B pada sesi ini. Ulangi dengan lebih banyak ronde untuk keyakinan lebih tinggi.',
        disclaimer: scientificDisclaimer,
      );
    }
    if (pValue < 0.10) {
      return const AbxInterpretation(
        level: AbxSignificanceLevel.suggestive,
        headline: 'Belum signifikan secara statistik (p >= 0,05)',
        detail:
            'Skor berada sedikit di atas tebakan acak, tetapi belum cukup kuat secara statistik. Jumlah ronde lebih banyak dapat membantu memperjelas.',
        disclaimer: scientificDisclaimer,
      );
    }
    return const AbxInterpretation(
      level: AbxSignificanceLevel.none,
      headline: 'Belum ada bukti perbedaan yang signifikan',
      detail:
          'Skor masih berada dalam rentang tebakan acak (50%) pada sesi ini.',
      disclaimer: scientificDisclaimer,
    );
  }
}

String formatAbxReport(AbxResult result) {
  final revealed = result.revealedInfo;
  final modeLabel = revealed.mode == AbxSetupMode.twoFiles
      ? 'Bandingkan 2 File'
      : 'Uji Cepat dari 1 File (${revealed.quickComparePreset?.label ?? '-'})';

  final lines = <String>[
    'Laporan Blind ABX Test — Audiophile Toolkit',
    'Skor: ${result.correctCount} / ${result.totalCount} (${result.accuracyPercent.toStringAsFixed(1)}%)',
    'p-value (one-tailed, H0: p = 0.5): ${AbxStatistics.formatPValue(result.pValue)}',
    'Interpretasi: ${result.interpretation.headline}',
    result.interpretation.detail,
    'Catatan: ${result.interpretation.disclaimer}',
    '',
    'Konfigurasi Sesi',
    'Mode: $modeLabel',
    'Sample Rate Buffer: ${revealed.targetSampleRateHz} Hz',
    'Durasi Uji: ${formatDuration(revealed.effectiveDurationMs)}',
    if (revealed.loopSegment != null)
      'Segmen Loop: ${formatDuration(revealed.loopSegment!.startMs)} - ${formatDuration(revealed.loopSegment!.endMs)}',
    _formatLoudnessLine(revealed.loudnessReport),
    '',
    'Identitas Track (Terbuka Setelah Sesi Selesai)',
    _formatTrackLine('Track A', revealed.trackA),
    _formatTrackLine('Track B', revealed.trackB),
    '',
    'Rincian Ronde',
    for (final trial in result.trials)
      'Ronde ${trial.roundNumber}: X = ${trial.actualX.label} | Jawaban = ${trial.guess.label} | ${trial.isCorrect ? 'Benar' : 'Salah'}',
  ];

  return lines.join('\n');
}

String _formatLoudnessLine(AbxLoudnessReport report) {
  if (!report.applied) {
    final note = report.note ?? 'Tidak diterapkan';
    return 'Loudness Matching: Nonaktif ($note)';
  }
  final delta = report.initialDeltaLu != null
      ? '${report.initialDeltaLu!.toStringAsFixed(2)} LU'
      : '-';
  return 'Loudness Matching: Aktif (selisih awal $delta, '
      'gain A ${report.gainADb.toStringAsFixed(2)} dB, '
      'gain B ${report.gainBDb.toStringAsFixed(2)} dB)';
}

String _formatTrackLine(String label, AudioFileInfo info) {
  final parts = <String>[
    p.basename(info.path),
    '${info.codec.toUpperCase()} (${info.isLosslessCodec ? 'Lossless' : 'Lossy'})',
    '${info.sampleRateHz} Hz',
    if (info.bitDepth != null) '${info.bitDepth}-bit',
    if (info.bitrateBps != null && info.bitrateBps! > 0)
      formatBitrate(info.bitrateBps),
  ];
  return '$label: ${parts.join(' | ')}';
}
