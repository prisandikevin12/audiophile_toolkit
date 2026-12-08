import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import '../models/abx_models.dart';
import '../models/audio_file_info.dart';
import 'audio_engine_service.dart';
import 'desktop_audio_engine_service.dart';
import 'output_file_service.dart';

class AbxPrepException implements Exception {
  const AbxPrepException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AbxLoudnessGains {
  const AbxLoudnessGains({
    required this.gainADb,
    required this.gainBDb,
    required this.initialDeltaLu,
  });

  final double gainADb;
  final double gainBDb;
  final double initialDeltaLu;
}

class AbxLoudnessParser {
  static final _jsonBlockPattern = RegExp(
    r'\{[^{}]*"input_i"[^{}]*\}',
    dotAll: true,
  );

  static AbxLoudnessStats? parseLoudnormJson(String stderrText) {
    final matches = _jsonBlockPattern.allMatches(stderrText).toList();
    if (matches.isEmpty) return null;

    final rawJson = matches.last.group(0);
    if (rawJson == null) return null;

    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final integratedLufs = _parseFiniteDouble(decoded['input_i']);
      final truePeakDbTp = _parseFiniteDouble(decoded['input_tp']);
      if (integratedLufs == null || truePeakDbTp == null) return null;
      return AbxLoudnessStats(
        integratedLufs: integratedLufs,
        truePeakDbTp: truePeakDbTp,
      );
    } on FormatException {
      return null;
    }
  }

  static double? _parseFiniteDouble(dynamic raw) {
    if (raw is num) {
      final v = raw.toDouble();
      return v.isFinite ? v : null;
    }
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return null;
  }
}

class AbxLoudnessMatcher {
  static const double defaultCeilingDbTp = -1.0;

  /// Computes attenuation-only linear gain adjustments so both tracks match
  /// the quieter track's integrated loudness while keeping peaks <= [ceilingDbTp].
  static AbxLoudnessGains computeGains({
    required AbxLoudnessStats statsA,
    required AbxLoudnessStats statsB,
    double ceilingDbTp = defaultCeilingDbTp,
  }) {
    if (!statsA.isFinite || !statsB.isFinite) {
      throw ArgumentError('Statistik loudness harus bernilai hingga (finite).');
    }

    final initialDeltaLu = (statsA.integratedLufs - statsB.integratedLufs)
        .abs();
    final targetLufs = min(statsA.integratedLufs, statsB.integratedLufs);

    var gainA = targetLufs - statsA.integratedLufs;
    var gainB = targetLufs - statsB.integratedLufs;

    final maxPeakAfter = max(
      statsA.truePeakDbTp + gainA,
      statsB.truePeakDbTp + gainB,
    );
    if (maxPeakAfter > ceilingDbTp) {
      final headroomAttenuation = ceilingDbTp - maxPeakAfter;
      gainA += headroomAttenuation;
      gainB += headroomAttenuation;
    }

    return AbxLoudnessGains(
      gainADb: gainA,
      gainBDb: gainB,
      initialDeltaLu: initialDeltaLu,
    );
  }
}

class FfmpegAbxCommandBuilder {
  static const int maxTargetSampleRateHz = 96000;
  static const int defaultSampleRateHz = 48000;

  static int computeTargetSampleRate(int sampleRateA, int sampleRateB) {
    final highest = max(sampleRateA, sampleRateB);
    if (highest <= 0) return defaultSampleRateHz;
    return min(highest, maxTargetSampleRateHz);
  }

  static (int startSample, int sampleCount, int endSample) _sampleWindow(
    int targetSampleRateHz,
    int startMs,
    int durationMs,
  ) {
    final startSample = (startMs * targetSampleRateHz) ~/ 1000;
    final sampleCount = (durationMs * targetSampleRateHz) ~/ 1000;
    return (startSample, sampleCount, startSample + sampleCount);
  }

  static List<String> buildLoudnessMeasureArgs({
    required String inputPath,
    required int targetSampleRateHz,
    required int startMs,
    required int durationMs,
  }) {
    final (startSample, _, endSample) = _sampleWindow(
      targetSampleRateHz,
      startMs,
      durationMs,
    );
    final filter =
        'aresample=$targetSampleRateHz,'
        'aformat=channel_layouts=stereo,'
        'atrim=start_sample=$startSample:end_sample=$endSample,'
        'asetpts=PTS-STARTPTS,'
        'loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json';

    return [
      '-hide_banner',
      '-nostats',
      '-v',
      'info',
      '-nostdin',
      '-i',
      inputPath,
      '-map',
      '0:a:0',
      '-vn',
      '-sn',
      '-dn',
      '-af',
      filter,
      '-f',
      'null',
      '-',
    ];
  }

  static List<String> buildPreparedWavArgs({
    required String inputPath,
    required String outputPath,
    required int targetSampleRateHz,
    required int startMs,
    required int durationMs,
    double gainDb = 0.0,
  }) {
    final (startSample, sampleCount, endSample) = _sampleWindow(
      targetSampleRateHz,
      startMs,
      durationMs,
    );
    final filters = <String>[
      'aresample=$targetSampleRateHz',
      'aformat=channel_layouts=stereo',
      'atrim=start_sample=$startSample:end_sample=$endSample',
      'asetpts=PTS-STARTPTS',
      'apad=whole_len=$sampleCount',
      if (gainDb.abs() >= 0.005) 'volume=${gainDb.toStringAsFixed(3)}dB',
    ];

    return [
      '-v',
      'error',
      '-nostdin',
      '-y',
      '-i',
      inputPath,
      '-map',
      '0:a:0',
      '-vn',
      '-sn',
      '-dn',
      '-af',
      filters.join(','),
      '-ar',
      '$targetSampleRateHz',
      '-ac',
      '2',
      '-c:a',
      'pcm_s24le',
      '-f',
      'wav',
      outputPath,
    ];
  }
}

class AbxPrepService {
  static const String tempDirPrefix = 'audiophile_toolkit_abx_';

  AbxPrepService({
    required AudioEngineService engine,
    OutputFileService outputFiles = const OutputFileService(),
    this.ffmpegBinary = 'ffmpeg',
    ProcessRunner? runProcess,
    Directory? tempRoot,
  }) : _engine = engine,
       _outputFiles = outputFiles,
       _runProcess = runProcess ?? Process.run,
       _tempRoot = tempRoot;

  final AudioEngineService _engine;
  final OutputFileService _outputFiles;
  final String ffmpegBinary;
  final ProcessRunner _runProcess;
  final Directory? _tempRoot;

  Future<ProcessResult> _exec(List<String> args) async {
    try {
      return await _runProcess(
        ffmpegBinary,
        args,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
    } on ProcessException catch (e) {
      if (_isExecutableNotFound(e)) {
        throw MissingAudioBinaryException(ffmpegBinary);
      }
      rethrow;
    }
  }

  static bool _isExecutableNotFound(ProcessException error) {
    if (error.errorCode == 2 || error.errorCode == 3) return true;
    final message = error.message.toLowerCase();
    return message.contains('cannot find the file') ||
        message.contains('no such file') ||
        message.contains('not found');
  }

  Future<AbxPreparedPair> prepare(
    AbxConfig config, {
    void Function(String stage, double progress)? onProgress,
  }) async {
    if (config.sourceAPath.trim().isEmpty) {
      throw const AbxPrepException('Pilih File A terlebih dahulu.');
    }

    final root = _tempRoot ?? Directory.systemTemp;
    final sessionDir = await root.createTemp(tempDirPrefix);

    try {
      final warnings = <String>[];
      onProgress?.call('Membaca metadata file sumber...', 0.1);
      final infoA = await _engine.inspectFile(config.sourceAPath);

      late final AudioFileInfo infoB;
      late final String actualBPath;

      switch (config.mode) {
        case AbxSetupMode.twoFiles:
          final rawBPath = config.sourceBPath?.trim();
          if (rawBPath == null || rawBPath.isEmpty) {
            throw const AbxPrepException('Pilih File B terlebih dahulu.');
          }
          if (await _outputFiles.isSameFile(config.sourceAPath, rawBPath)) {
            throw const AbxPrepException(
              'File A dan File B menunjuk ke file yang sama.',
            );
          }
          actualBPath = rawBPath;
          infoB = await _engine.inspectFile(actualBPath);
        case AbxSetupMode.quickCompare:
          final preset = config.quickComparePreset;
          if (preset == null || !preset.isSupported) {
            throw const AbxPrepException(
              'Preset pembanding Uji Cepat tidak valid.',
            );
          }
          if (!infoA.isLosslessCodec) {
            warnings.add(
              'File sumber sudah berformat lossy; uji cepat membandingkan '
              'sumber lossy dengan hasil kompresi ulang.',
            );
          }
          onProgress?.call('Membuat pembanding ${preset.label}...', 0.25);
          actualBPath = p.join(
            sessionDir.path,
            'quick_b.${preset.format.extension}',
          );
          final encodeArgs = FfmpegCommandBuilder.buildConvertArgs(
            inputPath: config.sourceAPath,
            outputPath: actualBPath,
            format: preset.format,
            overwrite: true,
            bitrateKbps: preset.bitrateKbps,
          );
          final encodeResult = await _exec(encodeArgs);
          if (encodeResult.exitCode != 0) {
            throw AbxPrepException(
              'FFmpeg gagal membuat pembanding ${preset.label}: ${encodeResult.stderr}',
            );
          }
          infoB = await _engine.inspectFile(actualBPath);
      }

      final minDurationMs = min(infoA.durationMs, infoB.durationMs);
      if (minDurationMs < AbxLoopSegment.minDurationMs) {
        throw const AbxPrepException(
          'Durasi audio terlalu pendek (minimal 2 detik).',
        );
      }

      late final int startMs;
      late final int effectiveDurationMs;
      final segment = config.loopSegment;
      if (segment != null) {
        if (!segment.isValid) {
          throw const AbxPrepException(
            'Segmen loop tidak valid (durasi minimal 2 detik dan waktu mulai < selesai).',
          );
        }
        if (segment.endMs > minDurationMs) {
          throw const AbxPrepException(
            'Batas akhir segmen loop melebihi durasi terpendek kedua file.',
          );
        }
        startMs = segment.startMs;
        effectiveDurationMs = segment.durationMs;
      } else {
        startMs = 0;
        effectiveDurationMs = minDurationMs;
        if ((infoA.durationMs - infoB.durationMs).abs() > 1000) {
          warnings.add(
            'Durasi kedua file berbeda; sesi diselaraskan ke durasi terpendek '
            'agar akhir lagu tidak menjadi petunjuk.',
          );
        }
      }

      final targetSampleRateHz =
          FfmpegAbxCommandBuilder.computeTargetSampleRate(
            infoA.sampleRateHz,
            infoB.sampleRateHz,
          );

      var gainADb = 0.0;
      var gainBDb = 0.0;
      late final AbxLoudnessReport loudnessReport;

      if (config.loudnessMatch) {
        onProgress?.call('Mengukur loudness (EBU R128)...', 0.45);
        final statsA = await _measureLoudness(
          inputPath: config.sourceAPath,
          targetSampleRateHz: targetSampleRateHz,
          startMs: startMs,
          durationMs: effectiveDurationMs,
        );
        final statsB = await _measureLoudness(
          inputPath: actualBPath,
          targetSampleRateHz: targetSampleRateHz,
          startMs: startMs,
          durationMs: effectiveDurationMs,
        );

        if (statsA != null && statsB != null) {
          final gains = AbxLoudnessMatcher.computeGains(
            statsA: statsA,
            statsB: statsB,
          );
          gainADb = gains.gainADb;
          gainBDb = gains.gainBDb;
          loudnessReport = AbxLoudnessReport(
            applied: true,
            sourceALufs: statsA.integratedLufs,
            sourceBLufs: statsB.integratedLufs,
            sourceATruePeakDbTp: statsA.truePeakDbTp,
            sourceBTruePeakDbTp: statsB.truePeakDbTp,
            gainADb: gainADb,
            gainBDb: gainBDb,
            initialDeltaLu: gains.initialDeltaLu,
          );
        } else {
          const note =
              'Loudness tidak dapat diukur (audio terlalu pendek atau hening); '
              'loudness matching dilewati.';
          warnings.add(note);
          loudnessReport = const AbxLoudnessReport(applied: false, note: note);
        }
      } else {
        loudnessReport = const AbxLoudnessReport(
          applied: false,
          note: 'Loudness matching dinonaktifkan oleh pengguna.',
        );
      }

      final wavAPath = p.join(sessionDir.path, 'a_prepared.wav');
      final wavBPath = p.join(sessionDir.path, 'b_prepared.wav');

      onProgress?.call('Menyiapkan buffer WAV sinkron (A)...', 0.7);
      await _renderPreparedWav(
        inputPath: config.sourceAPath,
        outputPath: wavAPath,
        targetSampleRateHz: targetSampleRateHz,
        startMs: startMs,
        durationMs: effectiveDurationMs,
        gainDb: gainADb,
      );

      onProgress?.call('Menyiapkan buffer WAV sinkron (B)...', 0.9);
      await _renderPreparedWav(
        inputPath: actualBPath,
        outputPath: wavBPath,
        targetSampleRateHz: targetSampleRateHz,
        startMs: startMs,
        durationMs: effectiveDurationMs,
        gainDb: gainBDb,
      );

      onProgress?.call('Sesi siap dimulai.', 1.0);

      final revealedInfo = AbxRevealedPairInfo(
        trackA: infoA,
        trackB: infoB,
        mode: config.mode,
        quickComparePreset: config.quickComparePreset,
        loudnessReport: loudnessReport,
        loopSegment: segment,
        targetSampleRateHz: targetSampleRateHz,
        effectiveDurationMs: effectiveDurationMs,
      );

      return AbxPreparedPair(
        wavAPath: wavAPath,
        wavBPath: wavBPath,
        tempDirPath: sessionDir.path,
        sampleRateHz: targetSampleRateHz,
        effectiveDurationMs: effectiveDurationMs,
        revealedInfo: revealedInfo,
        warnings: List<String>.unmodifiable(warnings),
      );
    } catch (_) {
      await cleanup(sessionDir.path);
      rethrow;
    }
  }

  Future<AbxLoudnessStats?> _measureLoudness({
    required String inputPath,
    required int targetSampleRateHz,
    required int startMs,
    required int durationMs,
  }) async {
    final args = FfmpegAbxCommandBuilder.buildLoudnessMeasureArgs(
      inputPath: inputPath,
      targetSampleRateHz: targetSampleRateHz,
      startMs: startMs,
      durationMs: durationMs,
    );
    final result = await _exec(args);
    if (result.exitCode != 0) {
      throw AbxPrepException(
        'FFmpeg gagal mengukur loudness: ${result.stderr}',
      );
    }
    return AbxLoudnessParser.parseLoudnormJson('${result.stderr}');
  }

  Future<void> _renderPreparedWav({
    required String inputPath,
    required String outputPath,
    required int targetSampleRateHz,
    required int startMs,
    required int durationMs,
    required double gainDb,
  }) async {
    final args = FfmpegAbxCommandBuilder.buildPreparedWavArgs(
      inputPath: inputPath,
      outputPath: outputPath,
      targetSampleRateHz: targetSampleRateHz,
      startMs: startMs,
      durationMs: durationMs,
      gainDb: gainDb,
    );
    final result = await _exec(args);
    if (result.exitCode != 0) {
      throw AbxPrepException(
        'FFmpeg gagal menyiapkan WAV sinkron: ${result.stderr}',
      );
    }
  }

  Future<void> cleanup(String tempDirPath) async {
    if (tempDirPath.trim().isEmpty) return;
    if (!p.basename(tempDirPath).startsWith(tempDirPrefix)) {
      return;
    }
    final dir = Directory(tempDirPath);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<int> cleanupStaleTempDirs({
    Duration maxAge = const Duration(hours: 24),
    DateTime? now,
  }) async {
    final root = _tempRoot ?? Directory.systemTemp;
    if (!await root.exists()) return 0;

    final cutoff = (now ?? DateTime.now()).subtract(maxAge);
    var removed = 0;
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      if (!p.basename(entity.path).startsWith(tempDirPrefix)) continue;
      try {
        final stat = await entity.stat();
        if (stat.modified.isBefore(cutoff)) {
          await entity.delete(recursive: true);
          removed++;
        }
      } catch (_) {
        // Best-effort cleanup for orphaned temp directories.
      }
    }
    return removed;
  }
}
