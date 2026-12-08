import 'dart:io';
import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/abx_prep_service.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/cutoff_signal.dart';

Future<void> _encodeFlac({
  required String rawF32Path,
  required String outFlacPath,
  required int sampleRateHz,
  double gainDb = 0.0,
}) async {
  final args = <String>[
    '-v',
    'error',
    '-y',
    '-f',
    'f32le',
    '-ar',
    '48000',
    '-ac',
    '2',
    '-i',
    rawF32Path,
    if (gainDb != 0.0) ...[
      '-af',
      'volume=${gainDb}dB,aresample=$sampleRateHz',
    ] else if (sampleRateHz != 48000) ...[
      '-af',
      'aresample=$sampleRateHz',
    ],
    '-c:a',
    'flac',
    '-sample_fmt',
    's32',
    outFlacPath,
  ];
  final res = await Process.run('ffmpeg', args);
  expect(res.exitCode, 0, reason: '${res.stderr}');
}

Future<AbxLoudnessStats> _measureWavLoudness(String wavPath) async {
  final args = FfmpegAbxCommandBuilder.buildLoudnessMeasureArgs(
    inputPath: wavPath,
    targetSampleRateHz: 48000,
    startMs: 0,
    durationMs: 3000,
  );
  final res = await Process.run('ffmpeg', args);
  expect(res.exitCode, 0, reason: '${res.stderr}');
  final stats = AbxLoudnessParser.parseLoudnormJson('${res.stderr}');
  expect(stats, isNotNull);
  return stats!;
}

void main() {
  test(
    'real FFmpeg Mode 1 prepares trimmed, loudness-matched, identical WAVs and cleans up',
    () async {
      final fixtureDir = await Directory.systemTemp.createTemp(
        'abx-ffmpeg-mode1-',
      );
      final prepRoot = await Directory.systemTemp.createTemp(
        'abx-ffmpeg-prep-',
      );
      addTearDown(() async {
        if (await fixtureDir.exists()) await fixtureDir.delete(recursive: true);
        if (await prepRoot.exists()) await prepRoot.delete(recursive: true);
      });

      final raw = File('${fixtureDir.path}/broadband_6s.f32');
      await raw.writeAsBytes(
        broadbandStereoSignal(rate: 48000, seconds: 6, pinkTilt: true),
      );

      final flacA = '${fixtureDir.path}/track_a_48k.flac';
      final flacB = '${fixtureDir.path}/track_b_44k_quiet.flac';
      await _encodeFlac(
        rawF32Path: raw.path,
        outFlacPath: flacA,
        sampleRateHz: 48000,
      );
      await _encodeFlac(
        rawF32Path: raw.path,
        outFlacPath: flacB,
        sampleRateHz: 44100,
        gainDb: -6.0,
      );

      final engine = DesktopAudioEngineService();
      final prep = AbxPrepService(engine: engine, tempRoot: prepRoot);

      final prepared = await prep.prepare(
        AbxConfig(
          mode: AbxSetupMode.twoFiles,
          sourceAPath: flacA,
          sourceBPath: flacB,
          loudnessMatch: true,
          loopSegment: const AbxLoopSegment(startMs: 1000, endMs: 4000),
        ),
      );

      expect(prepared.sampleRateHz, 48000);
      expect(prepared.effectiveDurationMs, 3000);
      expect(prepared.revealedInfo.loudnessReport.applied, isTrue);
      expect(
        prepared.revealedInfo.loudnessReport.initialDeltaLu,
        greaterThan(4.5),
      );

      final wavAFile = File(prepared.wavAPath);
      final wavBFile = File(prepared.wavBPath);
      expect(await wavAFile.exists(), isTrue);
      expect(await wavBFile.exists(), isTrue);
      expect(await wavAFile.length(), await wavBFile.length());

      final infoWavA = await engine.inspectFile(prepared.wavAPath);
      final infoWavB = await engine.inspectFile(prepared.wavBPath);
      expect(infoWavA.sampleRateHz, 48000);
      expect(infoWavB.sampleRateHz, 48000);
      expect(infoWavA.channels, 2);
      expect(infoWavB.channels, 2);
      expect(infoWavA.durationMs, inInclusiveRange(2950, 3050));
      expect(infoWavB.durationMs, inInclusiveRange(2950, 3050));

      final postStatsA = await _measureWavLoudness(prepared.wavAPath);
      final postStatsB = await _measureWavLoudness(prepared.wavBPath);
      expect(
        (postStatsA.integratedLufs - postStatsB.integratedLufs).abs(),
        lessThan(0.5),
      );

      await prep.cleanup(prepared.tempDirPath);
      expect(await Directory(prepared.tempDirPath).exists(), isFalse);
    },
    skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1',
  );

  test(
    'real FFmpeg Mode 2 Quick Compare transcodes MP3 128k, matches WAVs, and cleans up',
    () async {
      final fixtureDir = await Directory.systemTemp.createTemp(
        'abx-ffmpeg-mode2-',
      );
      final prepRoot = await Directory.systemTemp.createTemp(
        'abx-ffmpeg-prep2-',
      );
      addTearDown(() async {
        if (await fixtureDir.exists()) await fixtureDir.delete(recursive: true);
        if (await prepRoot.exists()) await prepRoot.delete(recursive: true);
      });

      final raw = File('${fixtureDir.path}/broadband_4s.f32');
      await raw.writeAsBytes(
        broadbandStereoSignal(rate: 48000, seconds: 4, pinkTilt: true),
      );

      final flacA = '${fixtureDir.path}/master_48k.flac';
      await _encodeFlac(
        rawF32Path: raw.path,
        outFlacPath: flacA,
        sampleRateHz: 48000,
      );

      final engine = DesktopAudioEngineService();
      final prep = AbxPrepService(engine: engine, tempRoot: prepRoot);

      final prepared = await prep.prepare(
        AbxConfig(
          mode: AbxSetupMode.quickCompare,
          sourceAPath: flacA,
          quickComparePreset: const AbxQuickComparePreset(
            format: AudioOutputFormat.mp3,
            bitrateKbps: 128,
          ),
          loudnessMatch: true,
        ),
      );

      expect(prepared.revealedInfo.trackA.codec, 'flac');
      expect(prepared.revealedInfo.trackB.codec, 'mp3');
      expect(prepared.sampleRateHz, 48000);
      expect(await File(prepared.wavAPath).exists(), isTrue);
      expect(await File(prepared.wavBPath).exists(), isTrue);
      expect(
        await File(prepared.wavAPath).length(),
        await File(prepared.wavBPath).length(),
      );

      await prep.cleanup(prepared.tempDirPath);
      expect(await Directory(prepared.tempDirPath).exists(), isFalse);
    },
    skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1',
  );
}
