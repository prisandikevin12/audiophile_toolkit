import 'package:path/path.dart' as p;
import '../models/audio_file_info.dart';
import '../models/conversion_queue_item.dart';
import 'audio_engine_service.dart';
import 'output_file_service.dart';

class BatchCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

class BatchConversionSummary {
  const BatchConversionSummary({required this.items, required this.cancelled});

  final List<ConversionQueueItem> items;
  final bool cancelled;

  int get total => items.length;
  int get doneCount =>
      items.where((item) => item.status == BatchItemStatus.done).length;
  int get skippedCount =>
      items.where((item) => item.status == BatchItemStatus.skipped).length;
  int get failedCount =>
      items.where((item) => item.status == BatchItemStatus.failed).length;
  int get processedCount => doneCount + skippedCount + failedCount;
}

class BatchConversionRunner {
  const BatchConversionRunner({
    required this.engine,
    this.outputFiles = const OutputFileService(),
  });

  final AudioEngineService engine;
  final OutputFileService outputFiles;

  static const int _maxRenameAttempts = 9999;

  /// Appends incoming file paths while deduplicating against existing queue
  /// entries and duplicates within [incomingPaths].
  static List<ConversionQueueItem> appendUniquePaths(
    List<ConversionQueueItem> current,
    Iterable<String> incomingPaths,
  ) {
    final result = List<ConversionQueueItem>.from(current);
    final seen = current
        .map((item) => _normalizePath(item.sourcePath))
        .toList();

    for (final rawPath in incomingPaths) {
      final trimmed = rawPath.trim();
      if (trimmed.isEmpty) continue;
      final normalized = _normalizePath(trimmed);
      final alreadyPresent = seen.any(
        (existing) => p.equals(existing, normalized),
      );
      if (alreadyPresent) continue;
      seen.add(normalized);
      result.add(ConversionQueueItem(sourcePath: trimmed));
    }
    return result;
  }

  /// Runs all [BatchItemStatus.pending] items sequentially.
  ///
  /// - Always preserves FFmpeg `-n` protection (`overwrite: false`).
  /// - Never overwrites a source file or an existing destination file.
  /// - Isolates per-file failures so remaining queued items still run.
  /// - Stops starting new items when [cancelToken] is cancelled.
  Future<BatchConversionSummary> run({
    required List<ConversionQueueItem> items,
    required String outputDirectory,
    required AudioOutputFormat format,
    ExistingFilePolicy existingPolicy = ExistingFilePolicy.skip,
    int? bitrateKbps,
    String? audioFilterGraph,
    BatchCancelToken? cancelToken,
    void Function(List<ConversionQueueItem> snapshot)? onUpdate,
  }) async {
    final working = List<ConversionQueueItem>.from(items);
    final claimedOutputs = <String>[
      for (final item in working)
        if (item.status == BatchItemStatus.done && item.outputPath != null)
          _normalizePath(item.outputPath!),
    ];

    void emit() =>
        onUpdate?.call(List<ConversionQueueItem>.unmodifiable(working));

    for (var i = 0; i < working.length; i++) {
      if (cancelToken?.isCancelled ?? false) {
        break;
      }
      final item = working[i];
      if (item.status != BatchItemStatus.pending) {
        continue;
      }

      final resolution = await _resolveDestination(
        sourcePath: item.sourcePath,
        outputDirectory: outputDirectory,
        format: format,
        existingPolicy: existingPolicy,
        claimedOutputs: claimedOutputs,
      );

      if (resolution.skipReason != null) {
        working[i] = item.copyWith(
          status: BatchItemStatus.skipped,
          outputPath: resolution.candidatePath,
          message: resolution.skipReason,
        );
        emit();
        continue;
      }

      final targetPath = resolution.candidatePath!;
      working[i] = item.copyWith(
        status: BatchItemStatus.converting,
        outputPath: targetPath,
        clearMessage: true,
      );
      emit();

      try {
        await engine.convertAudio(
          inputPath: item.sourcePath,
          outputPath: targetPath,
          format: format,
          overwrite: false,
          bitrateKbps: bitrateKbps,
          audioFilterGraph: audioFilterGraph,
        );
        claimedOutputs.add(_normalizePath(targetPath));
        working[i] = working[i].copyWith(
          status: BatchItemStatus.done,
          outputPath: targetPath,
          message: resolution.renamed
              ? 'Disimpan sebagai ${p.basename(targetPath)}'
              : null,
          clearMessage: !resolution.renamed,
        );
      } catch (e) {
        working[i] = working[i].copyWith(
          status: BatchItemStatus.failed,
          message: '$e',
        );
      }
      emit();
    }

    return BatchConversionSummary(
      items: List<ConversionQueueItem>.unmodifiable(working),
      cancelled: cancelToken?.isCancelled ?? false,
    );
  }

  Future<({String? candidatePath, String? skipReason, bool renamed})>
  _resolveDestination({
    required String sourcePath,
    required String outputDirectory,
    required AudioOutputFormat format,
    required ExistingFilePolicy existingPolicy,
    required List<String> claimedOutputs,
  }) async {
    final baseName = p.basenameWithoutExtension(sourcePath);
    final ext = format.extension;
    final initialPath = _normalizePath(
      p.join(outputDirectory, '$baseName.$ext'),
    );

    bool isClaimed(String path) =>
        claimedOutputs.any((claimed) => p.equals(claimed, path));

    final sameAsSource = await outputFiles.isSameFile(sourcePath, initialPath);
    if (sameAsSource && existingPolicy == ExistingFilePolicy.skip) {
      return (
        candidatePath: initialPath,
        skipReason: 'Tujuan sama dengan file sumber; dilewati demi keamanan.',
        renamed: false,
      );
    }

    final initialCollision =
        sameAsSource ||
        isClaimed(initialPath) ||
        await outputFiles.exists(initialPath);
    if (!initialCollision) {
      return (candidatePath: initialPath, skipReason: null, renamed: false);
    }

    if (existingPolicy == ExistingFilePolicy.skip) {
      return (
        candidatePath: initialPath,
        skipReason: 'File tujuan sudah ada; dilewati.',
        renamed: false,
      );
    }

    for (var suffix = 1; suffix <= _maxRenameAttempts; suffix++) {
      final candidate = _normalizePath(
        p.join(outputDirectory, '$baseName ($suffix).$ext'),
      );
      if (isClaimed(candidate)) continue;
      if (await outputFiles.isSameFile(sourcePath, candidate)) continue;
      if (await outputFiles.exists(candidate)) continue;
      return (candidatePath: candidate, skipReason: null, renamed: true);
    }

    return (
      candidatePath: initialPath,
      skipReason: 'Tidak dapat menentukan nama file tujuan yang unik.',
      renamed: false,
    );
  }

  static String _normalizePath(String path) => p.normalize(p.absolute(path));
}
