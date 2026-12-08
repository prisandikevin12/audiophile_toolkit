import 'dart:io';
import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/core/services/abx_prep_service.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/output_file_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAudioEngine implements AudioEngineService {
  _StubAudioEngine(this.files);

  final Map<String, AudioFileInfo> files;

  @override
  Future<AudioFileInfo> inspectFile(String filePath) async {
    return files[filePath] ??
        AudioFileInfo(
          path: filePath,
          codec: 'flac',
          sampleRateHz: 48000,
          bitDepth: 24,
          channels: 2,
          durationMs: 10000,
        );
  }

  @override
  Future<void> convertAudio({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
    int? bitrateKbps,
    String? audioFilterGraph,
  }) async {}

  @override
  Future<CutoffEstimate> estimateCutoff(
    AudioFileInfo info, {
    void Function(double)? onProgress,
  }) async {
    return const CutoffEstimate(reason: 'stub');
  }

  @override
  Future<String> generateSpectrogram(
    String inputPath,
    String outputImagePath,
  ) async => outputImagePath;

  @override
  Future<bool> isAvailable() async => true;
}

void main() {
  group('FfmpegAbxCommandBuilder', () {
    test('computeTargetSampleRate picks max(srA, srB) capped at 96000 Hz', () {
      expect(
        FfmpegAbxCommandBuilder.computeTargetSampleRate(44100, 48000),
        48000,
      );
      expect(
        FfmpegAbxCommandBuilder.computeTargetSampleRate(48000, 192000),
        96000,
      );
      expect(
        FfmpegAbxCommandBuilder.computeTargetSampleRate(96000, 96000),
        96000,
      );
      expect(FfmpegAbxCommandBuilder.computeTargetSampleRate(0, 0), 48000);
    });

    test('buildLoudnessMeasureArgs configures EBU R128 JSON pass-1', () {
      final args = FfmpegAbxCommandBuilder.buildLoudnessMeasureArgs(
        inputPath: '/music/a.flac',
        targetSampleRateHz: 48000,
        startMs: 1000,
        durationMs: 3000,
      );
      expect(args, containsAllInOrder(['-v', 'info']));
      expect(args, containsAllInOrder(['-f', 'null', '-']));
      final afIndex = args.indexOf('-af');
      expect(afIndex, isNonNegative);
      final af = args[afIndex + 1];
      expect(af, contains('atrim=start_sample=48000:end_sample=192000'));
      expect(af, contains('loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json'));
    });

    test(
      'buildPreparedWavArgs trims, pads, and applies volume only when needed',
      () {
        final flatArgs = FfmpegAbxCommandBuilder.buildPreparedWavArgs(
          inputPath: '/music/a.flac',
          outputPath: '/tmp/a.wav',
          targetSampleRateHz: 48000,
          startMs: 0,
          durationMs: 5000,
          gainDb: 0.0,
        );
        expect(
          flatArgs,
          containsAllInOrder(['-c:a', 'pcm_s24le', '-f', 'wav']),
        );
        final flatAf = flatArgs[flatArgs.indexOf('-af') + 1];
        expect(flatAf, contains('apad=whole_len=240000'));
        expect(flatAf, isNot(contains('volume=')));

        final gainedArgs = FfmpegAbxCommandBuilder.buildPreparedWavArgs(
          inputPath: '/music/b.flac',
          outputPath: '/tmp/b.wav',
          targetSampleRateHz: 48000,
          startMs: 0,
          durationMs: 5000,
          gainDb: -3.5,
        );
        final gainedAf = gainedArgs[gainedArgs.indexOf('-af') + 1];
        expect(gainedAf, contains('volume=-3.500dB'));
      },
    );
  });

  group('AbxLoudnessParser & AbxLoudnessMatcher', () {
    test('parses loudnorm JSON block from FFmpeg stderr', () {
      const stderr = '''
[Parsed_loudnorm_4 @ 000001c0]
{
  "input_i" : "-14.25",
  "input_tp" : "-0.80",
  "input_lra" : "4.10",
  "input_thresh" : "-24.50"
}
size=N/A time=00:00:04.00
''';
      final parsed = AbxLoudnessParser.parseLoudnormJson(stderr);
      expect(parsed, isNotNull);
      expect(parsed!.integratedLufs, closeTo(-14.25, 1e-6));
      expect(parsed.truePeakDbTp, closeTo(-0.80, 1e-6));
    });

    test('returns null for -inf or malformed loudnorm output', () {
      const silentStderr = '{"input_i": "-inf", "input_tp": "-inf"}';
      expect(AbxLoudnessParser.parseLoudnormJson(silentStderr), isNull);
      expect(AbxLoudnessParser.parseLoudnormJson('not json'), isNull);
    });

    test(
      'matches quieter track with attenuation-only and -1.0 dBTP headroom',
      () {
        const loudA = AbxLoudnessStats(
          integratedLufs: -12.0,
          truePeakDbTp: -0.3,
        );
        const quietB = AbxLoudnessStats(
          integratedLufs: -15.0,
          truePeakDbTp: -0.5,
        );

        final gains = AbxLoudnessMatcher.computeGains(
          statsA: loudA,
          statsB: quietB,
        );
        expect(gains.initialDeltaLu, closeTo(3.0, 1e-9));
        // Matched LUFS must remain identical after shared headroom shift.
        expect(
          loudA.integratedLufs + gains.gainADb,
          closeTo(quietB.integratedLufs + gains.gainBDb, 1e-9),
        );
        // Neither track may exceed -1.0 dBTP, and gains are strictly <= 0.
        expect(gains.gainADb, lessThanOrEqualTo(0.0));
        expect(gains.gainBDb, lessThanOrEqualTo(0.0));
        expect(
          loudA.truePeakDbTp + gains.gainADb,
          lessThanOrEqualTo(-1.0 + 1e-9),
        );
        expect(
          quietB.truePeakDbTp + gains.gainBDb,
          lessThanOrEqualTo(-1.0 + 1e-9),
        );
        expect(gains.gainBDb, closeTo(-0.5, 1e-9));
        expect(gains.gainADb, closeTo(-3.5, 1e-9));
      },
    );
  });

  group('AbxPrepService validation & cleanup', () {
    test(
      'rejects identical A/B files and cleans up created temp directory',
      () async {
        final root = await Directory.systemTemp.createTemp('abx-unit-root-');
        addTearDown(() async {
          if (await root.exists()) {
            await root.delete(recursive: true);
          }
        });

        final service = AbxPrepService(
          engine: _StubAudioEngine(const {}),
          outputFiles: const OutputFileService(),
          tempRoot: root,
          runProcess: (_, __, {stdoutEncoding, stderrEncoding}) async =>
              ProcessResult(0, 0, '', ''),
        );

        await expectLater(
          service.prepare(
            const AbxConfig(
              mode: AbxSetupMode.twoFiles,
              sourceAPath: '/music/track.flac',
              sourceBPath: '/music/../music/track.flac',
            ),
          ),
          throwsA(isA<AbxPrepException>()),
        );

        // No leftover session directory after validation error.
        expect(await root.list().toList(), isEmpty);
      },
    );

    test(
      'cleans up temp dir on FFmpeg failure and guards cleanup prefix',
      () async {
        final root = await Directory.systemTemp.createTemp('abx-unit-fail-');
        final unrelated = await Directory.systemTemp.createTemp(
          'keep-this-dir-',
        );
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
          if (await unrelated.exists()) await unrelated.delete(recursive: true);
        });

        final service = AbxPrepService(
          engine: _StubAudioEngine(const {}),
          tempRoot: root,
          runProcess: (_, __, {stdoutEncoding, stderrEncoding}) async =>
              ProcessResult(0, 1, '', 'boom'),
        );

        await expectLater(
          service.prepare(
            const AbxConfig(
              mode: AbxSetupMode.quickCompare,
              sourceAPath: '/music/master.flac',
              quickComparePreset: AbxQuickComparePreset.defaultPreset,
            ),
          ),
          throwsA(isA<AbxPrepException>()),
        );

        expect(await root.list().toList(), isEmpty);

        // cleanup must refuse paths without the audiophile_toolkit_abx_ prefix.
        await service.cleanup(unrelated.path);
        expect(await unrelated.exists(), isTrue);
      },
    );

    test(
      'validates loop segment bounds against shortest file duration',
      () async {
        final root = await Directory.systemTemp.createTemp('abx-unit-seg-');
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
        });

        final service = AbxPrepService(
          engine: _StubAudioEngine({
            '/a.flac': const AudioFileInfo(
              path: '/a.flac',
              codec: 'flac',
              sampleRateHz: 48000,
              channels: 2,
              durationMs: 10000,
            ),
            '/b.flac': const AudioFileInfo(
              path: '/b.flac',
              codec: 'flac',
              sampleRateHz: 48000,
              channels: 2,
              durationMs: 5000,
            ),
          }),
          tempRoot: root,
          runProcess: (_, __, {stdoutEncoding, stderrEncoding}) async =>
              ProcessResult(0, 0, '', ''),
        );

        await expectLater(
          service.prepare(
            const AbxConfig(
              mode: AbxSetupMode.twoFiles,
              sourceAPath: '/a.flac',
              sourceBPath: '/b.flac',
              loopSegment: AbxLoopSegment(startMs: 1000, endMs: 6000),
            ),
          ),
          throwsA(isA<AbxPrepException>()),
        );
        expect(await root.list().toList(), isEmpty);
      },
    );
  });
}
