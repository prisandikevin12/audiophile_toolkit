import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/abx_prep_service.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/peq_dsp.dart';
import 'package:audiophile_toolkit/core/services/peq_ffmpeg_filter.dart';
import 'package:audiophile_toolkit/core/services/peq_preview_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/cutoff_signal.dart';

double _goertzelDb({
  required ByteData pcmLeftF32,
  required int startSample,
  required int sampleCount,
  required double freqHz,
  required int sampleRateHz,
}) {
  final omega = 2.0 * math.pi * freqHz / sampleRateHz;
  final coeff = 2.0 * math.cos(omega);
  var q1 = 0.0;
  var q2 = 0.0;

  for (var i = 0; i < sampleCount; i++) {
    final sample = pcmLeftF32.getFloat32((startSample + i) * 8, Endian.little);
    final q0 = coeff * q1 - q2 + sample;
    q2 = q1;
    q1 = q0;
  }

  final power =
      (q1 * q1 + q2 * q2 - coeff * q1 * q2) / (sampleCount * sampleCount);
  return 10.0 * (math.log(math.max(power, 1e-24)) / math.ln10);
}

Future<ByteData> _decodeStereoF32(String path) async {
  final res = await Process.run('ffmpeg', [
    '-v',
    'error',
    '-i',
    path,
    '-map',
    '0:a:0',
    '-c:a',
    'pcm_f32le',
    '-f',
    'f32le',
    'pipe:1',
  ], stdoutEncoding: null);
  expect(res.exitCode, 0, reason: '${res.stderr}');
  final bytes = Uint8List.fromList(res.stdout as List<int>);
  return ByteData.sublistView(bytes);
}

void main() {
  test(
    'real FFmpeg converter bake matches RBJ spectral targets, preserves UTF-8 tags, and keeps -n safety',
    () async {
      final dir = await Directory.systemTemp.createTemp('peq-ffmpeg-bake-');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final raw = File('${dir.path}/broadband_4s.f32');
      await raw.writeAsBytes(
        broadbandStereoSignal(rate: 48000, seconds: 4, pinkTilt: false),
      );

      final sourceFlac = '${dir.path}/source.flac';
      final encodeRes = await Process.run('ffmpeg', [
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
        raw.path,
        '-metadata',
        'title=PEQ Uji 日本語',
        '-metadata',
        'artist=Test Artist',
        '-c:a',
        'flac',
        '-sample_fmt',
        's32',
        sourceFlac,
      ]);
      expect(encodeRes.exitCode, 0, reason: '${encodeRes.stderr}');

      final now = DateTime.utc(2026, 12, 8);
      // Exact FFT bins of 48000 / 2048 so Goertzel has zero spectral leakage:
      // bin 3 = 70.3125 Hz, bin 85 = 1992.1875 Hz, bin 427 = 10007.8125 Hz.
      const fLow = 3 * 48000 / 2048;
      const fMid = 85 * 48000 / 2048;
      const fRef = 427 * 48000 / 2048;

      final profile = PeqProfile(
        id: 'bake_test',
        name: 'Bake Test',
        preampDb: -6.0,
        bands: const [
          PeqBand(
            id: 'b1',
            type: PeqFilterType.lsc,
            frequencyHz: 300.0,
            gainDb: 6.0,
            q: PeqBand.defaultShelfQ,
          ),
          PeqBand(
            id: 'b2',
            type: PeqFilterType.pk,
            frequencyHz: fMid,
            gainDb: -12.0,
            q: 2.0,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final filterGraph = FfmpegPeqFilterBuilder.buildFilterGraph(profile)!;
      final engine = DesktopAudioEngineService();
      final bakedFlac = '${dir.path}/baked.flac';

      await engine.convertAudio(
        inputPath: sourceFlac,
        outputPath: bakedFlac,
        format: AudioOutputFormat.flac,
        overwrite: false,
        audioFilterGraph: filterGraph,
      );

      // Verify -n overwrite protection still triggers on existing destination.
      await expectLater(
        engine.convertAudio(
          inputPath: sourceFlac,
          outputPath: bakedFlac,
          format: AudioOutputFormat.flac,
          overwrite: false,
          audioFilterGraph: filterGraph,
        ),
        throwsA(isA<ProcessException>()),
      );

      // Verify UTF-8 metadata tags preserved.
      final bakedInfo = await engine.inspectFile(bakedFlac);
      expect(bakedInfo.tags.title, 'PEQ Uji 日本語');
      expect(bakedInfo.tags.artist, 'Test Artist');

      // Compare steady-state spectrum (skipping 0.5 s filter settle transient).
      final origPcm = await _decodeStereoF32(sourceFlac);
      final bakedPcm = await _decodeStereoF32(bakedFlac);
      const startSample = 24000;
      const windowSamples = 2048 * 40;

      double deltaAt(double freq) =>
          _goertzelDb(
            pcmLeftF32: bakedPcm,
            startSample: startSample,
            sampleCount: windowSamples,
            freqHz: freq,
            sampleRateHz: 48000,
          ) -
          _goertzelDb(
            pcmLeftF32: origPcm,
            startSample: startSample,
            sampleCount: windowSamples,
            freqHz: freq,
            sampleRateHz: 48000,
          );

      final measuredLow = deltaAt(fLow);
      final measuredMid = deltaAt(fMid);
      final measuredRef = deltaAt(fRef);

      final expectedLow =
          profile.preampDb + PeqDsp.evaluateEqGainAt(profile.bands, fLow);
      final expectedMid =
          profile.preampDb + PeqDsp.evaluateEqGainAt(profile.bands, fMid);
      final expectedRef =
          profile.preampDb + PeqDsp.evaluateEqGainAt(profile.bands, fRef);

      expect(measuredLow, closeTo(expectedLow, 0.5));
      expect(measuredMid, closeTo(expectedMid, 0.5));
      expect(measuredRef, closeTo(expectedRef, 0.5));
    },
    skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1',
  );

  test(
    'real FFmpeg PeqPreviewService renders loudness-matched, trimmed, equal-size WAVs and cleans up',
    () async {
      final fixtureDir = await Directory.systemTemp.createTemp(
        'peq-preview-fixture-',
      );
      final prepRoot = await Directory.systemTemp.createTemp(
        'peq-preview-root-',
      );
      addTearDown(() async {
        if (await fixtureDir.exists()) await fixtureDir.delete(recursive: true);
        if (await prepRoot.exists()) await prepRoot.delete(recursive: true);
      });

      final raw = File('${fixtureDir.path}/broadband_5s.f32');
      await raw.writeAsBytes(
        broadbandStereoSignal(rate: 48000, seconds: 5, pinkTilt: true),
      );
      final sourceFlac = '${fixtureDir.path}/source_5s.flac';
      final enc = await Process.run('ffmpeg', [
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
        raw.path,
        '-c:a',
        'flac',
        '-sample_fmt',
        's32',
        sourceFlac,
      ]);
      expect(enc.exitCode, 0, reason: '${enc.stderr}');

      final now = DateTime.utc(2026, 12, 8);
      final profile = PeqProfile(
        id: 'preview_test',
        name: 'Boost 1k',
        preampDb: 0.0,
        bands: const [
          PeqBand(
            id: 'b1',
            type: PeqFilterType.lsc,
            frequencyHz: 400.0,
            gainDb: 6.0,
            q: 0.7071,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final engine = DesktopAudioEngineService();
      final previewService = PeqPreviewService(
        engine: engine,
        tempRoot: prepRoot,
      );

      final prepared = await previewService.prepare(
        PeqPreviewRequest(
          sourcePath: sourceFlac,
          profile: profile,
          loudnessMatch: true,
          segment: const PeqPreviewSegment(startMs: 500, endMs: 3500),
        ),
      );

      expect(prepared.sampleRateHz, 48000);
      expect(prepared.effectiveDurationMs, 3000);
      expect(prepared.loudnessReport.applied, isTrue);

      final bypassFile = File(prepared.bypassWavPath);
      final eqFile = File(prepared.eqWavPath);
      expect(await bypassFile.exists(), isTrue);
      expect(await eqFile.exists(), isTrue);
      expect(await bypassFile.length(), await eqFile.length());

      Future<double> measureLufs(String wavPath) async {
        final res = await Process.run(
          'ffmpeg',
          FfmpegPeqPreviewCommandBuilder.buildLoudnessMeasureArgs(
            inputPath: wavPath,
            targetSampleRateHz: 48000,
            startMs: 0,
            durationMs: 3000,
          ),
        );
        expect(res.exitCode, 0, reason: '${res.stderr}');
        final stats = AbxLoudnessParser.parseLoudnormJson('${res.stderr}');
        expect(stats, isNotNull);
        return stats!.integratedLufs;
      }

      final bypassLufs = await measureLufs(prepared.bypassWavPath);
      final eqLufs = await measureLufs(prepared.eqWavPath);
      expect((bypassLufs - eqLufs).abs(), lessThan(0.5));

      await previewService.cleanup(prepared.tempDirPath);
      expect(await Directory(prepared.tempDirPath).exists(), isFalse);
    },
    skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1',
  );
}
