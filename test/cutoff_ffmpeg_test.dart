import 'dart:io';
import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/cutoff_analyzer.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'support/cutoff_signal.dart';

void main() {
  testWidgets(
    'real FLAC round trip matches direct synthetic cutoff and Inspector',
    (tester) async {
      await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'cutoff-roundtrip-',
        );
        addTearDown(() async {
          for (final entry in await directory.list().toList()) {
            await entry.delete();
          }
          await directory.delete();
        });
        final pcm = signal(16000);
        final raw = File('${directory.path}/source.f32');
        final sink = raw.openWrite();
        for (var i = 0; i < 8; i++) {
          sink.add(pcm);
        }
        await sink.close();
        final flac = '${directory.path}/cutoff-edge-16k.flac';
        final encoded = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-f',
          'f32le',
          '-ar',
          '48000',
          '-ac',
          '1',
          '-i',
          raw.path,
          '-c:a',
          'flac',
          '-sample_fmt',
          's32',
          flac,
        ]);
        expect(encoded.exitCode, 0, reason: '${encoded.stderr}');
        final engine = _ObservedEngine();
        final info = await engine.inspectFile(flac);
        expect(info.sampleRateHz, 48000);
        expect(info.channels, 1);
        expect(info.durationMs, 16000);
        final direct = CutoffAnalyzer.analyzeSection(pcm, 48000, 1);
        final starts = CutoffAnalyzer.sectionStarts(info.durationMs);
        for (final start in starts) {
          final decoded = await Process.run(
            'ffmpeg',
            FfmpegCommandBuilder.buildPcmSampleArgs(flac, start),
            stdoutEncoding: null,
          );
          expect(decoded.exitCode, 0, reason: '${decoded.stderr}');
          final bytes = Uint8List.fromList(decoded.stdout as List<int>);
          expect(bytes.length, 48000 * 2 * 4);
          final section = CutoffAnalyzer.analyzeSection(
            bytes,
            info.sampleRateHz,
            info.channels,
          );
          stdout.writeln(
            'seek=$start rate=${info.sampleRateHz} channels=${info.channels} '
            'f32le bytes=${bytes.length} direct=${direct.cutoffHz} decoded=${section.cutoffHz}',
          );
          expect(section.cutoffHz, direct.cutoffHz);
        }
        final result = await engine.estimateCutoff(info);
        stdout.writeln(
          'Engine: ${result.estimatedCutoffHz} Hz; ${result.reason}',
        );
        expect(result.estimatedCutoffHz, direct.cutoffHz);
        expect(result.activeSections, 7);
        FilePicker.platform = _FixturePicker(flac);
        addTearDown(FilePickerIO.registerWith);
        engine.finished = Completer<void>();
        await tester.pumpWidget(AudiophileToolkitApp(engine: engine));
        await tester.tap(find.text('Pilih File Audio'));
        await engine.finished!.future.timeout(const Duration(seconds: 30));
      });
      await tester.pumpAndSettle();
      expect(find.text('Perkiraan cutoff: 16000 Hz'), findsOneWidget);
      expect(find.text('Inconclusive'), findsNothing);
      expect(tester.takeException(), isNull);
    },
    skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1',
  );

  for (final pinkTilt in [false, true]) {
    test('realistic lossless vs MP3 128k/192k -> FLAC validation '
        '(pinkTilt: $pinkTilt)', () async {
      final directory = await Directory.systemTemp.createTemp(
        'cutoff-lossy-val-',
      );
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      final raw = File('${directory.path}/broadband_48k_stereo.f32');
      await raw.writeAsBytes(
        broadbandStereoSignal(rate: 48000, seconds: 16, pinkTilt: pinkTilt),
      );

      Future<void> runFfmpeg(List<String> args) async {
        final res = await Process.run('ffmpeg', ['-v', 'error', '-y', ...args]);
        expect(res.exitCode, 0, reason: '${res.stderr}');
      }

      // Case A: True broadband lossless FLAC.
      final caseAFlac = '${directory.path}/case_a_lossless.flac';
      await runFfmpeg([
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
        caseAFlac,
      ]);

      // Case B: 128 kbps MP3 -> FLAC.
      final caseBMp3 = '${directory.path}/case_b_128k.mp3';
      final caseBFlac = '${directory.path}/case_b_128k_to_flac.flac';
      await runFfmpeg([
        '-f',
        'f32le',
        '-ar',
        '48000',
        '-ac',
        '2',
        '-i',
        raw.path,
        '-c:a',
        'libmp3lame',
        '-b:a',
        '128k',
        caseBMp3,
      ]);
      await runFfmpeg(['-i', caseBMp3, '-c:a', 'flac', caseBFlac]);

      // Case C: 192 kbps MP3 -> FLAC.
      final caseCMp3 = '${directory.path}/case_c_192k.mp3';
      final caseCFlac = '${directory.path}/case_c_192k_to_flac.flac';
      await runFfmpeg([
        '-f',
        'f32le',
        '-ar',
        '48000',
        '-ac',
        '2',
        '-i',
        raw.path,
        '-c:a',
        'libmp3lame',
        '-b:a',
        '192k',
        caseCMp3,
      ]);
      await runFfmpeg(['-i', caseCMp3, '-c:a', 'flac', caseCFlac]);

      final engine = DesktopAudioEngineService();

      Future<
        ({AudioFileInfo info, CutoffEstimate estimate, List<int?> sections})
      >
      evaluate(String label, String path) async {
        final info = await engine.inspectFile(path);
        expect(info.codec, 'flac');
        expect(info.sampleRateHz, 48000);
        expect(info.channels, 2);
        expect(info.durationMs, closeTo(16000, 150));

        final starts = CutoffAnalyzer.sectionStarts(info.durationMs);
        final sectionCutoffs = <int?>[];
        for (final start in starts) {
          final decoded = await Process.run(
            'ffmpeg',
            FfmpegCommandBuilder.buildPcmSampleArgs(path, start),
            stdoutEncoding: null,
          );
          expect(decoded.exitCode, 0, reason: '${decoded.stderr}');
          final bytes = Uint8List.fromList(decoded.stdout as List<int>);
          final section = CutoffAnalyzer.analyzeSection(
            bytes,
            info.sampleRateHz,
            info.channels,
          );
          expect(section.active, isTrue);
          sectionCutoffs.add(section.cutoffHz);
        }
        final estimate = await engine.estimateCutoff(info);
        stdout.writeln(
          '[$label pinkTilt=$pinkTilt] codec=${info.codec} sr=${info.sampleRateHz} '
          'bit=${info.bitDepth} ch=${info.channels} dur=${info.durationMs}ms '
          'active=${estimate.activeSections}/${estimate.sampledSections} '
          'cutoff=${estimate.estimatedCutoffHz} sections=$sectionCutoffs',
        );
        return (info: info, estimate: estimate, sections: sectionCutoffs);
      }

      // Case A: Must not falsely trigger a lossy cutoff.
      final resA = await evaluate('Case A lossless', caseAFlac);
      expect(resA.estimate.isConclusive, isFalse);
      expect(resA.estimate.activeSections, 7);
      expect(resA.sections.every((c) => c == null), isTrue);

      // Case B: MP3 128k low-pass shelf (~16.5-17.0 kHz) detected cleanly.
      final resB = await evaluate('Case B MP3 128k -> FLAC', caseBFlac);
      expect(resB.estimate.isConclusive, isTrue);
      expect(resB.estimate.activeSections, 7);
      expect(resB.estimate.estimatedCutoffHz, inInclusiveRange(16000, 17250));

      // Case C: MP3 192k low-pass shelf (~18.75-19.25 kHz) detected cleanly.
      final resC = await evaluate('Case C MP3 192k -> FLAC', caseCFlac);
      expect(resC.estimate.isConclusive, isTrue);
      expect(resC.estimate.activeSections, 7);
      expect(resC.estimate.estimatedCutoffHz, inInclusiveRange(18250, 19500));
      expect(
        resC.estimate.estimatedCutoffHz!,
        greaterThan(resB.estimate.estimatedCutoffHz!),
      );
    }, skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1');
  }
}

class _ObservedEngine extends DesktopAudioEngineService {
  Completer<void>? finished;
  @override
  Future<CutoffEstimate> estimateCutoff(
    AudioFileInfo info, {
    void Function(double)? onProgress,
  }) async {
    try {
      return await super.estimateCutoff(info, onProgress: onProgress);
    } finally {
      finished?.complete();
    }
  }
}

class _FixturePicker extends FilePicker {
  _FixturePicker(this.path);
  final String path;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([
    PlatformFile(name: 'cutoff-edge-16k.flac', size: 0, path: path),
  ]);
}
