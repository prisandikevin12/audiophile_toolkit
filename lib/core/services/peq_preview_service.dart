import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import '../models/abx_models.dart';
import '../models/audio_file_info.dart';
import '../models/peq_models.dart';
import 'abx_audio_player.dart';
import 'abx_prep_service.dart';
import 'audio_engine_service.dart';
import 'desktop_audio_engine_service.dart';
import 'peq_ffmpeg_filter.dart';
import 'soloud_abx_audio_player.dart';

class PeqPreviewException implements Exception {
  const PeqPreviewException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PeqPreviewSegment {
  static const int minDurationMs = 2000;
  static const int defaultSuggestedDurationMs = 25000;
  static const int autoSuggestThresholdMs = 30000;

  const PeqPreviewSegment({required this.startMs, required this.endMs});

  final int startMs;
  final int endMs;

  int get durationMs => endMs - startMs;

  bool get isValid =>
      startMs >= 0 && endMs > startMs && durationMs >= minDurationMs;

  /// Suggests a 25 s loop window starting ~15% into long tracks (> 30 s) so
  /// re-rendering after EQ edits stays fast, or null for shorter tracks.
  static PeqPreviewSegment? suggestDefaultSegment(int totalDurationMs) {
    if (totalDurationMs <= autoSuggestThresholdMs) return null;
    final maxStart = totalDurationMs - defaultSuggestedDurationMs;
    final startMs = min((totalDurationMs * 0.15).round(), maxStart);
    return PeqPreviewSegment(
      startMs: startMs,
      endMs: startMs + defaultSuggestedDurationMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PeqPreviewSegment &&
          runtimeType == other.runtimeType &&
          startMs == other.startMs &&
          endMs == other.endMs;

  @override
  int get hashCode => Object.hash(startMs, endMs);
}

class PeqPreviewRequest {
  const PeqPreviewRequest({
    required this.sourcePath,
    required this.profile,
    this.loudnessMatch = true,
    this.segment,
  });

  final String sourcePath;
  final PeqProfile profile;
  final bool loudnessMatch;
  final PeqPreviewSegment? segment;
}

class PeqPreparedPreview {
  const PeqPreparedPreview({
    required this.bypassWavPath,
    required this.eqWavPath,
    required this.tempDirPath,
    required this.sampleRateHz,
    required this.effectiveDurationMs,
    required this.sourceInfo,
    required this.loudnessReport,
    this.segment,
    this.appliedFilterGraph,
    this.warnings = const [],
  });

  final String bypassWavPath;
  final String eqWavPath;
  final String tempDirPath;
  final int sampleRateHz;
  final int effectiveDurationMs;
  final AudioFileInfo sourceInfo;
  final AbxLoudnessReport loudnessReport;
  final PeqPreviewSegment? segment;
  final String? appliedFilterGraph;
  final List<String> warnings;
}

class FfmpegPeqPreviewCommandBuilder {
  static const int maxTargetSampleRateHz = 96000;
  static const int defaultSampleRateHz = 48000;

  static int computeTargetSampleRate(int sourceSampleRateHz) {
    if (sourceSampleRateHz <= 0) return defaultSampleRateHz;
    return min(sourceSampleRateHz, maxTargetSampleRateHz);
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
    String? peqFilterGraph,
  }) {
    final (startSample, _, endSample) = _sampleWindow(
      targetSampleRateHz,
      startMs,
      durationMs,
    );
    final filters = <String>[
      'aresample=$targetSampleRateHz',
      'aformat=channel_layouts=stereo',
      'atrim=start_sample=$startSample:end_sample=$endSample',
      'asetpts=PTS-STARTPTS',
      if (peqFilterGraph != null && peqFilterGraph.trim().isNotEmpty)
        peqFilterGraph.trim(),
      'loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json',
    ];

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
      filters.join(','),
      '-f',
      'null',
      '-',
    ];
  }

  static List<String> buildPreviewWavArgs({
    required String inputPath,
    required String outputPath,
    required int targetSampleRateHz,
    required int startMs,
    required int durationMs,
    String? peqFilterGraph,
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
      if (peqFilterGraph != null && peqFilterGraph.trim().isNotEmpty)
        peqFilterGraph.trim(),
      'apad=whole_len=$sampleCount',
      if (gainDb.abs() >= 0.005)
        'volume=${gainDb.toStringAsFixed(3)}dB:precision=double',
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

class PeqPreviewService {
  static const String tempDirPrefix = 'audiophile_toolkit_peq_';

  PeqPreviewService({
    required AudioEngineService engine,
    this.ffmpegBinary = 'ffmpeg',
    ProcessRunner? runProcess,
    Directory? tempRoot,
  }) : _engine = engine,
       _runProcess = runProcess ?? Process.run,
       _tempRoot = tempRoot;

  final AudioEngineService _engine;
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

  Future<PeqPreparedPreview> prepare(
    PeqPreviewRequest request, {
    void Function(String stage, double progress)? onProgress,
  }) async {
    if (request.sourcePath.trim().isEmpty) {
      throw const PeqPreviewException('Pilih file audio untuk preview EQ.');
    }

    final root = _tempRoot ?? Directory.systemTemp;
    final sessionDir = await root.createTemp(tempDirPrefix);

    try {
      final warnings = <String>[];
      onProgress?.call('Membaca metadata file audio...', 0.1);
      final info = await _engine.inspectFile(request.sourcePath);

      if (info.durationMs < PeqPreviewSegment.minDurationMs) {
        throw const PeqPreviewException(
          'Durasi audio terlalu pendek untuk preview (minimal 2 detik).',
        );
      }

      late final int startMs;
      late final int effectiveDurationMs;
      final segment = request.segment;
      if (segment != null) {
        if (!segment.isValid) {
          throw const PeqPreviewException(
            'Segmen preview tidak valid (durasi minimal 2 detik dan waktu mulai < selesai).',
          );
        }
        if (segment.endMs > info.durationMs) {
          throw const PeqPreviewException(
            'Batas akhir segmen preview melebihi durasi file audio.',
          );
        }
        startMs = segment.startMs;
        effectiveDurationMs = segment.durationMs;
      } else {
        startMs = 0;
        effectiveDurationMs = info.durationMs;
      }

      final targetSampleRateHz =
          FfmpegPeqPreviewCommandBuilder.computeTargetSampleRate(
            info.sampleRateHz,
          );
      final peqFilterGraph = FfmpegPeqFilterBuilder.buildFilterGraph(
        request.profile,
      );

      var gainBypassDb = 0.0;
      var gainEqDb = 0.0;
      late final AbxLoudnessReport loudnessReport;

      if (request.loudnessMatch && peqFilterGraph != null) {
        onProgress?.call('Mengukur loudness Bypass vs EQ (EBU R128)...', 0.4);
        final statsBypass = await _measureLoudness(
          inputPath: request.sourcePath,
          targetSampleRateHz: targetSampleRateHz,
          startMs: startMs,
          durationMs: effectiveDurationMs,
        );
        final statsEq = await _measureLoudness(
          inputPath: request.sourcePath,
          targetSampleRateHz: targetSampleRateHz,
          startMs: startMs,
          durationMs: effectiveDurationMs,
          peqFilterGraph: peqFilterGraph,
        );

        if (statsBypass != null && statsEq != null) {
          final gains = AbxLoudnessMatcher.computeGains(
            statsA: statsBypass,
            statsB: statsEq,
          );
          gainBypassDb = gains.gainADb;
          gainEqDb = gains.gainBDb;
          loudnessReport = AbxLoudnessReport(
            applied: true,
            sourceALufs: statsBypass.integratedLufs,
            sourceBLufs: statsEq.integratedLufs,
            sourceATruePeakDbTp: statsBypass.truePeakDbTp,
            sourceBTruePeakDbTp: statsEq.truePeakDbTp,
            gainADb: gainBypassDb,
            gainBDb: gainEqDb,
            initialDeltaLu: gains.initialDeltaLu,
          );
        } else {
          const note =
              'Loudness preview tidak dapat diukur (segmen terlalu hening/pendek); loudness matching dilewati.';
          warnings.add(note);
          loudnessReport = const AbxLoudnessReport(applied: false, note: note);
        }
      } else if (peqFilterGraph == null) {
        loudnessReport = const AbxLoudnessReport(
          applied: false,
          note: 'Profil PEQ datar (tidak ada band aktif).',
        );
      } else {
        loudnessReport = const AbxLoudnessReport(
          applied: false,
          note: 'Loudness matching preview dinonaktifkan.',
        );
      }

      final bypassWavPath = p.join(sessionDir.path, 'bypass.wav');
      final eqWavPath = p.join(sessionDir.path, 'eq.wav');

      onProgress?.call('Menyiapkan audio Bypass...', 0.7);
      await _renderWav(
        inputPath: request.sourcePath,
        outputPath: bypassWavPath,
        targetSampleRateHz: targetSampleRateHz,
        startMs: startMs,
        durationMs: effectiveDurationMs,
        gainDb: gainBypassDb,
      );

      onProgress?.call('Merender audio EQ...', 0.9);
      await _renderWav(
        inputPath: request.sourcePath,
        outputPath: eqWavPath,
        targetSampleRateHz: targetSampleRateHz,
        startMs: startMs,
        durationMs: effectiveDurationMs,
        peqFilterGraph: peqFilterGraph,
        gainDb: gainEqDb,
      );

      onProgress?.call('Preview siap diputar.', 1.0);
      return PeqPreparedPreview(
        bypassWavPath: bypassWavPath,
        eqWavPath: eqWavPath,
        tempDirPath: sessionDir.path,
        sampleRateHz: targetSampleRateHz,
        effectiveDurationMs: effectiveDurationMs,
        sourceInfo: info,
        loudnessReport: loudnessReport,
        segment: segment,
        appliedFilterGraph: peqFilterGraph,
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
    String? peqFilterGraph,
  }) async {
    final args = FfmpegPeqPreviewCommandBuilder.buildLoudnessMeasureArgs(
      inputPath: inputPath,
      targetSampleRateHz: targetSampleRateHz,
      startMs: startMs,
      durationMs: durationMs,
      peqFilterGraph: peqFilterGraph,
    );
    final result = await _exec(args);
    if (result.exitCode != 0) {
      throw PeqPreviewException(
        'FFmpeg gagal mengukur loudness preview: ${result.stderr}',
      );
    }
    return AbxLoudnessParser.parseLoudnormJson('${result.stderr}');
  }

  Future<void> _renderWav({
    required String inputPath,
    required String outputPath,
    required int targetSampleRateHz,
    required int startMs,
    required int durationMs,
    String? peqFilterGraph,
    required double gainDb,
  }) async {
    final args = FfmpegPeqPreviewCommandBuilder.buildPreviewWavArgs(
      inputPath: inputPath,
      outputPath: outputPath,
      targetSampleRateHz: targetSampleRateHz,
      startMs: startMs,
      durationMs: durationMs,
      peqFilterGraph: peqFilterGraph,
      gainDb: gainDb,
    );
    final result = await _exec(args);
    if (result.exitCode != 0) {
      throw PeqPreviewException(
        'FFmpeg gagal merender audio preview: ${result.stderr}',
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

class PeqPreviewPlaybackState {
  const PeqPreviewPlaybackState({
    required this.isLoaded,
    required this.isPlaying,
    required this.eqEnabled,
    required this.position,
    required this.duration,
  });

  const PeqPreviewPlaybackState.idle()
    : isLoaded = false,
      isPlaying = false,
      eqEnabled = true,
      position = Duration.zero,
      duration = Duration.zero;

  final bool isLoaded;
  final bool isPlaying;
  final bool eqEnabled;
  final Duration position;
  final Duration duration;
}

abstract class PeqPreviewPlayer {
  Stream<PeqPreviewPlaybackState> get stateStream;
  PeqPreviewPlaybackState get currentState;

  Future<void> loadPreview(
    PeqPreparedPreview preview, {
    bool initialEqEnabled = true,
    bool loop = true,
  });

  Future<void> setEqEnabled(bool enabled);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> unload();
  Future<void> dispose();
}

/// Lockstep dual-voice PEQ preview player delegating to [AbxAudioPlayer]
/// (`AbxSlot.a` = Bypass, `AbxSlot.b` = EQ ON) for click-free 6 ms switching.
class LockstepPeqPreviewPlayer implements PeqPreviewPlayer {
  LockstepPeqPreviewPlayer({AbxAudioPlayer? player})
    : _player = player ?? SoloudAbxAudioPlayer();

  final AbxAudioPlayer _player;
  final _stateController =
      StreamController<PeqPreviewPlaybackState>.broadcast();
  StreamSubscription<AbxPlaybackState>? _sub;
  PeqPreviewPlaybackState _state = const PeqPreviewPlaybackState.idle();
  bool _disposed = false;

  @override
  Stream<PeqPreviewPlaybackState> get stateStream => _stateController.stream;

  @override
  PeqPreviewPlaybackState get currentState => _state;

  void _ensureSubscribed() {
    _sub ??= _player.stateStream.listen(_handlePlayerState);
  }

  void _handlePlayerState(AbxPlaybackState raw) {
    final mapped = PeqPreviewPlaybackState(
      isLoaded: raw.isLoaded,
      isPlaying: raw.isPlaying,
      eqEnabled: raw.activeSlot == AbxSlot.b,
      position: raw.position,
      duration: raw.duration,
    );
    _state = mapped;
    if (!_disposed && !_stateController.isClosed) {
      _stateController.add(mapped);
    }
  }

  @override
  Future<void> loadPreview(
    PeqPreparedPreview preview, {
    bool initialEqEnabled = true,
    bool loop = true,
  }) async {
    if (_disposed) {
      throw StateError('LockstepPeqPreviewPlayer sudah di-dispose.');
    }
    _ensureSubscribed();
    await _player.loadPair(
      wavAPath: preview.bypassWavPath,
      wavBPath: preview.eqWavPath,
      sampleRateHz: preview.sampleRateHz,
      initialXSource: AbxSource.a,
      loop: loop,
    );
    await _player.switchSlot(initialEqEnabled ? AbxSlot.b : AbxSlot.a);
    _handlePlayerState(_player.currentState);
  }

  @override
  Future<void> setEqEnabled(bool enabled) async {
    if (_disposed || !_state.isLoaded) return;
    await _player.switchSlot(enabled ? AbxSlot.b : AbxSlot.a);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> unload() => _player.unload();

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sub?.cancel();
    await _player.dispose();
    await _stateController.close();
  }
}
