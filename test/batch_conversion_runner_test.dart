import 'dart:async';

import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/conversion_queue_item.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/batch_conversion_runner.dart';
import 'package:audiophile_toolkit/core/services/output_file_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('BatchConversionRunner.appendUniquePaths', () {
    test(
      'deduplicates existing paths, normalized variants, and incoming dupes',
      () {
        final initial = BatchConversionRunner.appendUniquePaths(const [], [
          'C:/music/a.wav',
          'C:/music/b.flac',
          'C:/music/a.wav',
          '   ',
        ]);
        expect(initial.map((e) => e.sourcePath).toList(), [
          'C:/music/a.wav',
          'C:/music/b.flac',
        ]);

        final updated = BatchConversionRunner.appendUniquePaths(initial, [
          'C:/music/../music/a.wav',
          'C:/music/c.mp3',
        ]);
        expect(updated.map((e) => e.sourcePath).toList(), [
          'C:/music/a.wav',
          'C:/music/b.flac',
          'C:/music/c.mp3',
        ]);
      },
    );
  });

  group('BatchConversionRunner.run', () {
    test(
      'executes queued items sequentially with overwrite disabled',
      () async {
        final engine = _FakeBatchEngine();
        final runner = BatchConversionRunner(
          engine: engine,
          outputFiles: _FakeOutputFiles(),
        );
        final snapshots = <List<BatchItemStatus>>[];

        final summary = await runner.run(
          items: const [
            ConversionQueueItem(sourcePath: 'C:/in/one.wav'),
            ConversionQueueItem(sourcePath: 'C:/in/two.wav'),
          ],
          outputDirectory: 'C:/out',
          format: AudioOutputFormat.flac,
          onUpdate: (items) =>
              snapshots.add(items.map((e) => e.status).toList()),
        );

        expect(summary.cancelled, isFalse);
        expect(summary.doneCount, 2);
        expect(summary.skippedCount, 0);
        expect(summary.failedCount, 0);
        expect(engine.maxConcurrent, 1);
        expect(engine.overwrites, [false, false]);
        expect(engine.convertedInputs, ['C:/in/one.wav', 'C:/in/two.wav']);
        expect(engine.convertedOutputs, [
          p.normalize(p.absolute('C:/out/one.flac')),
          p.normalize(p.absolute('C:/out/two.flac')),
        ]);
        expect(snapshots.first, [
          BatchItemStatus.converting,
          BatchItemStatus.pending,
        ]);
        expect(snapshots.last, [BatchItemStatus.done, BatchItemStatus.done]);
      },
    );

    test(
      'isolates per-file failures and continues remaining queued items',
      () async {
        final engine = _FakeBatchEngine(failingInputs: {'C:/in/bad.wav'});
        final runner = BatchConversionRunner(
          engine: engine,
          outputFiles: _FakeOutputFiles(),
        );

        final summary = await runner.run(
          items: const [
            ConversionQueueItem(sourcePath: 'C:/in/good1.wav'),
            ConversionQueueItem(sourcePath: 'C:/in/bad.wav'),
            ConversionQueueItem(sourcePath: 'C:/in/good2.wav'),
          ],
          outputDirectory: 'C:/out',
          format: AudioOutputFormat.opus,
          bitrateKbps: 128,
        );

        expect(summary.doneCount, 2);
        expect(summary.failedCount, 1);
        expect(engine.bitrates, [128, 128]);
        expect(summary.items[0].status, BatchItemStatus.done);
        expect(summary.items[1].status, BatchItemStatus.failed);
        expect(summary.items[1].message, contains('Simulated failure'));
        expect(summary.items[2].status, BatchItemStatus.done);
      },
    );

    test(
      'cancel mid-batch stops remaining items without corrupting completed',
      () async {
        final firstCompleter = Completer<void>();
        final token = BatchCancelToken();
        final engine = _FakeBatchEngine(
          onConvertStart: (input) async {
            if (input == 'C:/in/first.wav') {
              token.cancel();
              await firstCompleter.future;
            }
          },
        );
        final runner = BatchConversionRunner(
          engine: engine,
          outputFiles: _FakeOutputFiles(),
        );

        final future = runner.run(
          items: const [
            ConversionQueueItem(sourcePath: 'C:/in/first.wav'),
            ConversionQueueItem(sourcePath: 'C:/in/second.wav'),
            ConversionQueueItem(sourcePath: 'C:/in/third.wav'),
          ],
          outputDirectory: 'C:/out',
          format: AudioOutputFormat.flac,
          cancelToken: token,
        );

        firstCompleter.complete();
        final summary = await future;

        expect(summary.cancelled, isTrue);
        expect(summary.doneCount, 1);
        expect(engine.convertedInputs, ['C:/in/first.wav']);
        expect(summary.items[0].status, BatchItemStatus.done);
        expect(summary.items[1].status, BatchItemStatus.pending);
        expect(summary.items[2].status, BatchItemStatus.pending);
      },
    );

    test(
      'never overwrites source file under skip or auto-rename policy',
      () async {
        final engineSkip = _FakeBatchEngine();
        final runnerSkip = BatchConversionRunner(
          engine: engineSkip,
          outputFiles: _FakeOutputFiles(),
        );

        final skipSummary = await runnerSkip.run(
          items: const [ConversionQueueItem(sourcePath: 'C:/music/song.flac')],
          outputDirectory: 'C:/music',
          format: AudioOutputFormat.flac,
          existingPolicy: ExistingFilePolicy.skip,
        );

        expect(skipSummary.skippedCount, 1);
        expect(skipSummary.items.single.message, contains('file sumber'));
        expect(engineSkip.convertedInputs, isEmpty);

        final engineRename = _FakeBatchEngine();
        final runnerRename = BatchConversionRunner(
          engine: engineRename,
          outputFiles: _FakeOutputFiles(),
        );

        final renameSummary = await runnerRename.run(
          items: const [ConversionQueueItem(sourcePath: 'C:/music/song.flac')],
          outputDirectory: 'C:/music',
          format: AudioOutputFormat.flac,
          existingPolicy: ExistingFilePolicy.autoRename,
        );

        expect(renameSummary.doneCount, 1);
        expect(
          engineRename.convertedOutputs.single,
          p.normalize(p.absolute('C:/music/song (1).flac')),
        );
        expect(engineRename.overwrites.single, isFalse);
      },
    );

    test(
      'handles existing destination files with skip vs auto-rename policy',
      () async {
        final existing = {
          p.normalize(p.absolute('C:/out/track.flac')),
          p.normalize(p.absolute('C:/out/track (1).flac')),
        };

        final skipEngine = _FakeBatchEngine();
        final skipSummary =
            await BatchConversionRunner(
              engine: skipEngine,
              outputFiles: _FakeOutputFiles(existingPaths: existing),
            ).run(
              items: const [
                ConversionQueueItem(sourcePath: 'C:/in/track.wav'),
                ConversionQueueItem(sourcePath: 'C:/in/fresh.wav'),
              ],
              outputDirectory: 'C:/out',
              format: AudioOutputFormat.flac,
              existingPolicy: ExistingFilePolicy.skip,
            );

        expect(skipSummary.skippedCount, 1);
        expect(skipSummary.doneCount, 1);
        expect(skipSummary.items[0].status, BatchItemStatus.skipped);
        expect(skipSummary.items[0].message, contains('sudah ada'));
        expect(skipEngine.convertedInputs, ['C:/in/fresh.wav']);

        final renameEngine = _FakeBatchEngine();
        final renameSummary =
            await BatchConversionRunner(
              engine: renameEngine,
              outputFiles: _FakeOutputFiles(existingPaths: existing),
            ).run(
              items: const [
                ConversionQueueItem(sourcePath: 'C:/dir1/track.wav'),
                ConversionQueueItem(sourcePath: 'C:/dir2/track.wav'),
              ],
              outputDirectory: 'C:/out',
              format: AudioOutputFormat.flac,
              existingPolicy: ExistingFilePolicy.autoRename,
            );

        expect(renameSummary.doneCount, 2);
        expect(renameEngine.convertedOutputs, [
          p.normalize(p.absolute('C:/out/track (2).flac')),
          p.normalize(p.absolute('C:/out/track (3).flac')),
        ]);
        expect(renameEngine.overwrites, [false, false]);
      },
    );

    test('forwards optional audioFilterGraph to engine.convertAudio', () async {
      final engine = _FakeBatchEngine();
      const filter =
          'volume=-3.000dB:precision=double,lowshelf=f=105:t=q:w=0.71:g=3:p=2:r=f64';
      final summary =
          await BatchConversionRunner(
            engine: engine,
            outputFiles: _FakeOutputFiles(),
          ).run(
            items: const [
              ConversionQueueItem(sourcePath: 'C:/in/a.flac'),
              ConversionQueueItem(sourcePath: 'C:/in/b.flac'),
            ],
            outputDirectory: 'C:/out',
            format: AudioOutputFormat.flac,
            audioFilterGraph: filter,
          );

      expect(summary.doneCount, 2);
      expect(engine.filterGraphs, [filter, filter]);
    });

    test('forwards optional audioFilterGraph to engine.convertAudio', () async {
      final engine = _FakeBatchEngine();
      const filter =
          'volume=-3.000dB:precision=double,lowshelf=f=105:t=q:w=0.71:g=3:p=2:r=f64';
      final summary =
          await BatchConversionRunner(
            engine: engine,
            outputFiles: _FakeOutputFiles(),
          ).run(
            items: const [
              ConversionQueueItem(sourcePath: 'C:/in/a.flac'),
              ConversionQueueItem(sourcePath: 'C:/in/b.flac'),
            ],
            outputDirectory: 'C:/out',
            format: AudioOutputFormat.flac,
            audioFilterGraph: filter,
          );

      expect(summary.doneCount, 2);
      expect(engine.filterGraphs, [filter, filter]);
    });
  });
}

class _FakeBatchEngine implements AudioEngineService {
  _FakeBatchEngine({this.failingInputs = const {}, this.onConvertStart});

  final Set<String> failingInputs;
  final Future<void> Function(String inputPath)? onConvertStart;
  final convertedInputs = <String>[];
  final convertedOutputs = <String>[];
  final overwrites = <bool>[];
  final bitrates = <int?>[];
  final filterGraphs = <String?>[];
  int _active = 0;
  int maxConcurrent = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AudioFileInfo> inspectFile(String filePath) async => AudioFileInfo(
    path: filePath,
    codec: 'pcm_s16le',
    sampleRateHz: 48000,
    channels: 2,
    durationMs: 1000,
  );

  @override
  Future<CutoffEstimate> estimateCutoff(
    AudioFileInfo info, {
    void Function(double)? onProgress,
  }) async => const CutoffEstimate(reason: 'unused');

  @override
  Future<String> generateSpectrogram(
    String inputPath,
    String outputImagePath,
  ) async => outputImagePath;

  @override
  Future<void> convertAudio({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
    int? bitrateKbps,
    String? audioFilterGraph,
  }) async {
    _active++;
    if (_active > maxConcurrent) maxConcurrent = _active;
    try {
      await onConvertStart?.call(inputPath);
      if (failingInputs.contains(inputPath)) {
        throw StateError('Simulated failure for $inputPath');
      }
      convertedInputs.add(inputPath);
      convertedOutputs.add(outputPath);
      overwrites.add(overwrite);
      bitrates.add(bitrateKbps);
      filterGraphs.add(audioFilterGraph);
    } finally {
      _active--;
    }
  }
}

class _FakeOutputFiles extends OutputFileService {
  _FakeOutputFiles({Set<String> existingPaths = const {}})
    : _existing = existingPaths.map((e) => p.normalize(p.absolute(e))).toSet();

  final Set<String> _existing;

  @override
  Future<bool> exists(String path) async {
    final normalized = p.normalize(p.absolute(path));
    return _existing.any((e) => p.equals(e, normalized));
  }

  @override
  Future<bool> isSameFile(String source, String output) async => p.equals(
    p.normalize(p.absolute(source)),
    p.normalize(p.absolute(output)),
  );
}
