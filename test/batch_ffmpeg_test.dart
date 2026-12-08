import 'dart:io';

import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/conversion_queue_item.dart';
import 'package:audiophile_toolkit/core/services/batch_conversion_runner.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
    'real FFmpeg multi-file batch conversion writes outputs and protects existing files',
    () async {
      final root = await Directory.systemTemp.createTemp('batch-ffmpeg-');
      addTearDown(() async {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      });

      final inputDir = await Directory(p.join(root.path, 'in')).create();
      final outputDir = await Directory(p.join(root.path, 'out')).create();

      Future<void> createTone(String outputPath, List<String> codecArgs) async {
        final res = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-y',
          '-f',
          'lavfi',
          '-i',
          'sine=frequency=440:sample_rate=48000:duration=1',
          ...codecArgs,
          outputPath,
        ]);
        expect(res.exitCode, 0, reason: '${res.stderr}');
      }

      final track1 = p.join(inputDir.path, 'track1.wav');
      final track2 = p.join(inputDir.path, 'track2.wav');
      final track3 = p.join(inputDir.path, 'track3.mp3');
      await createTone(track1, ['-c:a', 'pcm_s16le']);
      await createTone(track2, ['-c:a', 'pcm_s16le']);
      await createTone(track3, ['-c:a', 'libmp3lame', '-b:a', '192k']);

      // Pre-existing sentinel file that must never be overwritten.
      final existingFile = File(p.join(outputDir.path, 'track2.flac'));
      const sentinel = 'existing-protected-sentinel';
      await existingFile.writeAsString(sentinel);

      final engine = DesktopAudioEngineService();
      final runner = BatchConversionRunner(engine: engine);

      final items = BatchConversionRunner.appendUniquePaths(const [], [
        track1,
        track2,
        track3,
      ]);

      // 1. Default skip policy converts track1 & track3 and safely skips track2.
      final skipSummary = await runner.run(
        items: items,
        outputDirectory: outputDir.path,
        format: AudioOutputFormat.flac,
        existingPolicy: ExistingFilePolicy.skip,
      );

      expect(skipSummary.cancelled, isFalse);
      expect(skipSummary.doneCount, 2);
      expect(skipSummary.skippedCount, 1);
      expect(skipSummary.failedCount, 0);
      expect(skipSummary.items[0].status, BatchItemStatus.done);
      expect(skipSummary.items[1].status, BatchItemStatus.skipped);
      expect(skipSummary.items[2].status, BatchItemStatus.done);

      final out1Info = await engine.inspectFile(
        p.join(outputDir.path, 'track1.flac'),
      );
      final out3Info = await engine.inspectFile(
        p.join(outputDir.path, 'track3.flac'),
      );
      expect(out1Info.codec, 'flac');
      expect(out1Info.sampleRateHz, 48000);
      expect(out3Info.codec, 'flac');
      expect(await existingFile.readAsString(), sentinel);

      // 2. Auto-rename policy writes track2 (1).flac without modifying existing track2.flac.
      final renameSummary = await runner.run(
        items: [ConversionQueueItem(sourcePath: track2)],
        outputDirectory: outputDir.path,
        format: AudioOutputFormat.flac,
        existingPolicy: ExistingFilePolicy.autoRename,
      );

      expect(renameSummary.doneCount, 1);
      final renamedPath = p.join(outputDir.path, 'track2 (1).flac');
      final renamedInfo = await engine.inspectFile(renamedPath);
      expect(renamedInfo.codec, 'flac');
      expect(await existingFile.readAsString(), sentinel);
    },
    skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1',
  );
}
