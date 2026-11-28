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
      final directory =
          await Directory.systemTemp.createTemp('cutoff-roundtrip-');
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
            'ffmpeg', FfmpegCommandBuilder.buildPcmSampleArgs(flac, start),
            stdoutEncoding: null);
        expect(decoded.exitCode, 0, reason: '${decoded.stderr}');
        final bytes = Uint8List.fromList(decoded.stdout as List<int>);
        expect(bytes.length, 48000 * 2 * 4);
        final section = CutoffAnalyzer.analyzeSection(
            bytes, info.sampleRateHz, info.channels);
        stdout.writeln(
            'seek=$start rate=${info.sampleRateHz} channels=${info.channels} '
            'f32le bytes=${bytes.length} direct=${direct.cutoffHz} decoded=${section.cutoffHz}');
        expect(section.cutoffHz, direct.cutoffHz);
      }
      final result = await engine.estimateCutoff(info);
      stdout
          .writeln('Engine: ${result.estimatedCutoffHz} Hz; ${result.reason}');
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
  }, skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1');
}

class _ObservedEngine extends DesktopAudioEngineService {
  Completer<void>? finished;
  @override
  Future<CutoffEstimate> estimateCutoff(AudioFileInfo info,
      {void Function(double)? onProgress}) async {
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
  }) async =>
      FilePickerResult([
        PlatformFile(name: 'cutoff-edge-16k.flac', size: 0, path: path),
      ]);
}
