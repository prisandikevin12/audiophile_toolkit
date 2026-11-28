import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/audio_file_info.dart';
import '../../core/models/conversion_queue_item.dart';
import '../../core/services/audio_engine_service.dart';
import '../../core/services/batch_conversion_runner.dart';
import '../../core/services/output_file_service.dart';

enum _ConverterMode { single, batch }

class ConverterScreen extends StatefulWidget {
  const ConverterScreen({
    super.key,
    required this.engine,
    this.outputFiles = const OutputFileService(),
    this.externalSource,
    this.externalSourceToken = 0,
  });

  final AudioEngineService engine;
  final OutputFileService outputFiles;
  final AudioFileInfo? externalSource;
  final int externalSourceToken;

  @override
  State<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends State<ConverterScreen> {
  _ConverterMode _mode = _ConverterMode.single;

  // Single-file converter state.
  AudioFileInfo? _sourceInfo;
  AudioOutputFormat _targetFormat = AudioOutputFormat.flac;
  int? _targetBitrateKbps;
  bool _loadingSource = false;
  bool _converting = false;
  bool _choosingOutput = false;
  String? _statusMessage;
  String? _completedOutputPath;

  bool get _busy => _loadingSource || _converting || _choosingOutput;

  final _titleCtrl = TextEditingController();
  final _artistCtrl = TextEditingController();
  final _albumCtrl = TextEditingController();
  final _albumArtistCtrl = TextEditingController();
  final _trackCtrl = TextEditingController();
  final _yearCtrl = TextEditingController();
  final _genreCtrl = TextEditingController();

  // Batch conversion queue state.
  List<ConversionQueueItem> _batchItems = const [];
  AudioOutputFormat _batchFormat = AudioOutputFormat.flac;
  int? _batchBitrateKbps;
  ExistingFilePolicy _existingPolicy = ExistingFilePolicy.skip;
  String? _batchOutputDir;
  bool _probingBatch = false;
  bool _batchRunning = false;
  bool _cancellingBatch = false;
  bool _batchCancelled = false;
  BatchCancelToken? _batchCancelToken;

  late final BatchConversionRunner _batchRunner = BatchConversionRunner(
    engine: widget.engine,
    outputFiles: widget.outputFiles,
  );

  @override
  void initState() {
    super.initState();
    final initial = widget.externalSource;
    if (initial != null) {
      _applyLoadedSource(initial);
    }
  }

  @override
  void didUpdateWidget(covariant ConverterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.externalSourceToken != oldWidget.externalSourceToken &&
        widget.externalSource != null) {
      setState(() {
        _mode = _ConverterMode.single;
        _applyLoadedSource(widget.externalSource!);
      });
    }
  }

  void _applyLoadedSource(AudioFileInfo info) {
    _sourceInfo = info;
    _titleCtrl.text = info.tags.title ?? '';
    _artistCtrl.text = info.tags.artist ?? '';
    _albumCtrl.text = info.tags.album ?? '';
    _albumArtistCtrl.text = info.tags.albumArtist ?? '';
    _trackCtrl.text = info.tags.track ?? '';
    _yearCtrl.text = info.tags.year ?? '';
    _genreCtrl.text = info.tags.genre ?? '';
    _statusMessage = null;
    _completedOutputPath = null;
  }

  @override
  void dispose() {
    _batchCancelToken?.cancel();
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    _albumArtistCtrl.dispose();
    _trackCtrl.dispose();
    _yearCtrl.dispose();
    _genreCtrl.dispose();
    super.dispose();
  }

  String? _trimOrNull(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _pickSource() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: audioFileExtensions,
      allowMultiple: false,
    );
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;

    setState(() {
      _loadingSource = true;
      _statusMessage = null;
      _completedOutputPath = null;
    });

    try {
      final info = await widget.engine.inspectFile(path);
      if (!mounted) return;
      setState(() => _applyLoadedSource(info));
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Gagal membaca metadata file: $e');
      }
    } finally {
      if (mounted) setState(() => _loadingSource = false);
    }
  }

  Future<void> _convert() async {
    final src = _sourceInfo;
    if (src == null || _busy) return;
    final format = _targetFormat;
    final bitrateKbps = format.isLossless
        ? null
        : (_targetBitrateKbps ?? format.defaultBitrateKbps);
    final tags = AudioMetadataTags(
      title: _trimOrNull(_titleCtrl.text),
      artist: _trimOrNull(_artistCtrl.text),
      album: _trimOrNull(_albumCtrl.text),
      albumArtist: _trimOrNull(_albumArtistCtrl.text),
      track: _trimOrNull(_trackCtrl.text),
      year: _trimOrNull(_yearCtrl.text),
      genre: _trimOrNull(_genreCtrl.text),
    );
    setState(() => _choosingOutput = true);

    try {
      final selectedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan Sebagai…',
        fileName:
            '${p.basenameWithoutExtension(src.path)}_converted.${format.extension}',
        initialDirectory: p.dirname(src.path),
        type: FileType.custom,
        allowedExtensions: [format.extension],
        lockParentWindow: true,
      );
      if (!mounted || selectedPath == null || selectedPath.trim().isEmpty) {
        return;
      }
      final outPath = p.normalize(p.absolute(
        p.extension(selectedPath).toLowerCase() == '.${format.extension}'
            ? selectedPath
            : '$selectedPath.${format.extension}',
      ));
      if (await widget.outputFiles.isSameFile(src.path, outPath)) {
        if (mounted) {
          setState(() => _statusMessage =
              'Pilih nama atau lokasi lain agar file sumber tetap aman.');
        }
        return;
      }
      final exists = await widget.outputFiles.exists(outPath);
      if (!mounted) return;
      if (exists) {
        final replace = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Ganti file yang sudah ada?'),
            content: Text(
                'File ini sudah ada:\n$outPath\n\nMengganti file akan menghapus isi sebelumnya.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Batal')),
              TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Ganti File')),
            ],
          ),
        );
        if (!mounted || replace != true) return;
      }
      setState(() {
        _choosingOutput = false;
        _converting = true;
        _statusMessage = null;
        _completedOutputPath = null;
      });
      await widget.engine.convertAudio(
        inputPath: src.path,
        outputPath: outPath,
        format: format,
        overrideTags: tags,
        overwrite: exists,
        bitrateKbps: bitrateKbps,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Selesai: $outPath';
        _completedOutputPath = outPath;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMessage = 'Gagal konversi: $e');
    } finally {
      if (mounted) {
        setState(() {
          _converting = false;
          _choosingOutput = false;
        });
      }
    }
  }

  Future<void> _openOutputLocation() async {
    final path = _completedOutputPath;
    if (path == null) return;
    try {
      await widget.outputFiles.reveal(path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tidak dapat membuka lokasi file: $e')),
        );
      }
    }
  }

  Future<void> _pickBatchFiles() async {
    if (_batchRunning) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: audioFileExtensions,
      allowMultiple: true,
    );
    if (picked == null || !mounted) return;

    final incomingPaths =
        picked.files.map((f) => f.path).whereType<String>().toList();
    if (incomingPaths.isEmpty) return;

    final previousCount = _batchItems.length;
    final merged =
        BatchConversionRunner.appendUniquePaths(_batchItems, incomingPaths);
    if (merged.length == previousCount) return;

    final newlyAddedPaths =
        merged.skip(previousCount).map((item) => item.sourcePath).toList();

    setState(() {
      _batchItems = merged;
      _batchCancelled = false;
      _probingBatch = true;
    });

    try {
      for (final path in newlyAddedPaths) {
        if (!mounted) return;
        try {
          final info = await widget.engine.inspectFile(path);
          if (!mounted) return;
          setState(() {
            _batchItems = [
              for (final item in _batchItems)
                if (item.sourcePath == path)
                  item.copyWith(info: info)
                else
                  item,
            ];
          });
        } catch (_) {
          // Keep unprobed items in queue; conversion will surface detailed errors.
        }
      }
    } finally {
      if (mounted) setState(() => _probingBatch = false);
    }
  }

  Future<void> _pickBatchOutputDirectory() async {
    if (_batchRunning) return;
    final selectedDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Pilih Folder Output',
      lockParentWindow: true,
    );
    if (!mounted || selectedDir == null || selectedDir.trim().isEmpty) return;

    setState(() {
      _batchOutputDir = p.normalize(p.absolute(selectedDir));
      _batchCancelled = false;
      _batchItems = _resetQueueItemsToPending(_batchItems);
    });
  }

  void _removeBatchItem(String sourcePath) {
    if (_batchRunning) return;
    setState(() {
      _batchItems =
          _batchItems.where((item) => item.sourcePath != sourcePath).toList();
    });
  }

  void _clearBatchQueue() {
    if (_batchRunning) return;
    setState(() {
      _batchItems = const [];
      _batchCancelled = false;
    });
  }

  List<ConversionQueueItem> _resetQueueItemsToPending(
      List<ConversionQueueItem> items) {
    return [
      for (final item in items)
        item.copyWith(
          status: BatchItemStatus.pending,
          clearOutputPath: true,
          clearMessage: true,
        ),
    ];
  }

  Future<void> _startBatch() async {
    final outputDir = _batchOutputDir;
    if (_batchRunning || outputDir == null) return;
    if (!_batchItems.any((item) => item.status == BatchItemStatus.pending)) {
      return;
    }

    final token = BatchCancelToken();
    setState(() {
      _batchRunning = true;
      _cancellingBatch = false;
      _batchCancelled = false;
      _batchCancelToken = token;
    });

    try {
      final batchBitrateKbps = _batchFormat.isLossless
          ? null
          : (_batchBitrateKbps ?? _batchFormat.defaultBitrateKbps);
      final summary = await _batchRunner.run(
        items: _batchItems,
        outputDirectory: outputDir,
        format: _batchFormat,
        existingPolicy: _existingPolicy,
        bitrateKbps: batchBitrateKbps,
        cancelToken: token,
        onUpdate: (snapshot) {
          if (mounted) setState(() => _batchItems = snapshot);
        },
      );
      if (!mounted) return;
      setState(() {
        _batchItems = summary.items;
        _batchCancelled = summary.cancelled;
      });
    } finally {
      if (mounted) {
        setState(() {
          _batchRunning = false;
          _cancellingBatch = false;
          _batchCancelToken = null;
        });
      }
    }
  }

  void _cancelBatch() {
    if (!_batchRunning || _cancellingBatch) return;
    _batchCancelToken?.cancel();
    setState(() => _cancellingBatch = true);
  }

  Future<void> _openBatchOutputDirectory() async {
    final dir = _batchOutputDir;
    if (dir == null) return;
    try {
      await widget.outputFiles.openDirectory(dir);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tidak dapat membuka folder output: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: [
              Text(
                'Lossless-Aware Converter',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  SegmentedButton<_ConverterMode>(
                    segments: const [
                      ButtonSegment(
                        value: _ConverterMode.single,
                        label: Text('Single File'),
                        icon: Icon(Icons.audio_file),
                      ),
                      ButtonSegment(
                        value: _ConverterMode.batch,
                        label: Text('Batch Queue'),
                        icon: Icon(Icons.queue_music),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (selection) {
                      setState(() => _mode = selection.first);
                    },
                  ),
                  if (_mode == _ConverterMode.single)
                    FilledButton.icon(
                      onPressed: _busy ? null : _pickSource,
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Pilih Sumber'),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _mode == _ConverterMode.single
                ? _buildSingleFileView(context)
                : _buildBatchQueueView(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSingleFileView(BuildContext context) {
    final showUpscaleWarning = _sourceInfo != null &&
        !_sourceInfo!.isLosslessCodec &&
        _targetFormat.isLossless;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (_loadingSource) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
        ],
        if (_sourceInfo != null) ...[
          Text(
              'File: ${_sourceInfo!.path} (${_sourceInfo!.codec.toUpperCase()})'),
          const SizedBox(height: 16),
          DropdownButtonFormField<AudioOutputFormat>(
            key: const ValueKey('single_format_dropdown'),
            initialValue: _targetFormat,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Format Output',
              border: OutlineInputBorder(),
            ),
            items: AudioOutputFormat.values
                .map((f) => DropdownMenuItem(
                      value: f,
                      child: Text(f.label, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: _busy
                ? null
                : (val) {
                    if (val != null) {
                      setState(() {
                        _targetFormat = val;
                        _targetBitrateKbps = val.defaultBitrateKbps;
                      });
                    }
                  },
          ),
          if (_targetFormat.supportedBitratesKbps.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey('single_bitrate_${_targetFormat.name}'),
              initialValue:
                  _targetBitrateKbps ?? _targetFormat.defaultBitrateKbps,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Bitrate / Kualitas',
                border: OutlineInputBorder(),
              ),
              items: _targetFormat.supportedBitratesKbps
                  .map((kbps) => DropdownMenuItem(
                        value: kbps,
                        child:
                            Text('$kbps kbps', overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: _busy
                  ? null
                  : (val) {
                      if (val != null) {
                        setState(() => _targetBitrateKbps = val);
                      }
                    },
            ),
          ],
          if (showUpscaleWarning) ...[
            const SizedBox(height: 12),
            const Card(
              color: Color(0x33FFA000),
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Peringatan: Sumber berformat lossy. Mengonversi ke format lossless hanya memperbesar ukuran file tanpa mengembalikan detail audio yang hilang.',
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            enabled: !_busy,
            controller: _titleCtrl,
            decoration: const InputDecoration(
                labelText: 'Title', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            enabled: !_busy,
            controller: _artistCtrl,
            decoration: const InputDecoration(
                labelText: 'Artist', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            enabled: !_busy,
            controller: _albumCtrl,
            decoration: const InputDecoration(
                labelText: 'Album', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            enabled: !_busy,
            controller: _albumArtistCtrl,
            decoration: const InputDecoration(
                labelText: 'Album Artist', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final trackField = TextField(
                enabled: !_busy,
                controller: _trackCtrl,
                decoration: const InputDecoration(
                    labelText: 'Track', border: OutlineInputBorder()),
              );
              final yearField = TextField(
                enabled: !_busy,
                controller: _yearCtrl,
                decoration: const InputDecoration(
                    labelText: 'Year / Date', border: OutlineInputBorder()),
              );
              if (constraints.maxWidth < 360) {
                return Column(
                  children: [
                    trackField,
                    const SizedBox(height: 12),
                    yearField,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: trackField),
                  const SizedBox(width: 12),
                  Expanded(child: yearField),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          TextField(
            enabled: !_busy,
            controller: _genreCtrl,
            decoration: const InputDecoration(
                labelText: 'Genre', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _convert,
            child: Text(_converting ? 'Mengonversi...' : 'Simpan Sebagai…'),
          ),
        ],
        if (_statusMessage != null) ...[
          const SizedBox(height: 16),
          Text(_statusMessage!),
        ],
        if (_completedOutputPath != null)
          TextButton.icon(
            onPressed: _openOutputLocation,
            icon: const Icon(Icons.folder_open),
            label: const Text('Buka Lokasi File'),
          ),
      ],
    );
  }

  Widget _buildBatchQueueView(BuildContext context) {
    final total = _batchItems.length;
    final doneCount =
        _batchItems.where((item) => item.status == BatchItemStatus.done).length;
    final skippedCount = _batchItems
        .where((item) => item.status == BatchItemStatus.skipped)
        .length;
    final failedCount = _batchItems
        .where((item) => item.status == BatchItemStatus.failed)
        .length;
    final processedCount = doneCount + skippedCount + failedCount;
    final hasPending =
        _batchItems.any((item) => item.status == BatchItemStatus.pending);
    final lossyCount = _batchItems.where((item) => item.isLossy).length;
    final showBatchUpscaleWarning = _batchFormat.isLossless && lossyCount > 0;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _batchRunning ? null : _pickBatchFiles,
              icon: const Icon(Icons.playlist_add),
              label: const Text('Tambah File'),
            ),
            OutlinedButton.icon(
              onPressed: _batchRunning ? null : _pickBatchOutputDirectory,
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Pilih Folder Output'),
            ),
            TextButton.icon(
              onPressed: (_batchRunning || _batchItems.isEmpty)
                  ? null
                  : _clearBatchQueue,
              icon: const Icon(Icons.clear_all),
              label: const Text('Kosongkan Antrean'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Folder Output: ${_batchOutputDir ?? 'Belum dipilih'}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AudioOutputFormat>(
                  key: ValueKey('batch_format_${_batchFormat.name}'),
                  initialValue: _batchFormat,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Format Output Batch',
                    border: OutlineInputBorder(),
                  ),
                  items: AudioOutputFormat.values
                      .map((f) => DropdownMenuItem(
                            value: f,
                            child:
                                Text(f.label, overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: _batchRunning
                      ? null
                      : (val) {
                          if (val == null) return;
                          setState(() {
                            _batchFormat = val;
                            _batchBitrateKbps = val.defaultBitrateKbps;
                            _batchCancelled = false;
                            _batchItems =
                                _resetQueueItemsToPending(_batchItems);
                          });
                        },
                ),
                if (_batchFormat.supportedBitratesKbps.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    key: ValueKey('batch_bitrate_${_batchFormat.name}'),
                    initialValue:
                        _batchBitrateKbps ?? _batchFormat.defaultBitrateKbps,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Bitrate / Kualitas Batch',
                      border: OutlineInputBorder(),
                    ),
                    items: _batchFormat.supportedBitratesKbps
                        .map((kbps) => DropdownMenuItem(
                              value: kbps,
                              child: Text('$kbps kbps',
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: _batchRunning
                        ? null
                        : (val) {
                            if (val == null) return;
                            setState(() {
                              _batchBitrateKbps = val;
                              _batchCancelled = false;
                              _batchItems =
                                  _resetQueueItemsToPending(_batchItems);
                            });
                          },
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Jika file tujuan sudah ada:',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Lewati yang ada'),
                      selected: _existingPolicy == ExistingFilePolicy.skip,
                      onSelected: _batchRunning
                          ? null
                          : (_) {
                              setState(() {
                                _existingPolicy = ExistingFilePolicy.skip;
                                _batchCancelled = false;
                                _batchItems =
                                    _resetQueueItemsToPending(_batchItems);
                              });
                            },
                    ),
                    ChoiceChip(
                      label: const Text('Ganti nama otomatis'),
                      selected:
                          _existingPolicy == ExistingFilePolicy.autoRename,
                      onSelected: _batchRunning
                          ? null
                          : (_) {
                              setState(() {
                                _existingPolicy = ExistingFilePolicy.autoRename;
                                _batchCancelled = false;
                                _batchItems =
                                    _resetQueueItemsToPending(_batchItems);
                              });
                            },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (showBatchUpscaleWarning) ...[
          const SizedBox(height: 12),
          Card(
            color: const Color(0x33FFA000),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Peringatan: $lossyCount file dalam antrean berformat lossy. Mengonversi ke format lossless hanya memperbesar ukuran file tanpa mengembalikan detail audio yang hilang.',
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (total > 0) ...[
          LinearProgressIndicator(
            value: (_probingBatch && !_batchRunning && processedCount == 0)
                ? null
                : processedCount / total,
          ),
          const SizedBox(height: 8),
          Text(
            'Progres: $processedCount / $total'
            '${processedCount > 0 ? ' (Selesai: $doneCount, Dilewati: $skippedCount, Gagal: $failedCount)' : ''}'
            '${_batchCancelled ? ' • Dibatalkan' : ''}',
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed:
                  (!_batchRunning && _batchOutputDir != null && hasPending)
                      ? _startBatch
                      : null,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Mulai Batch'),
            ),
            if (_batchRunning)
              OutlinedButton.icon(
                onPressed: _cancellingBatch ? null : _cancelBatch,
                icon: const Icon(Icons.stop),
                label: Text(_cancellingBatch ? 'Membatalkan…' : 'Batalkan'),
              ),
            if (_batchOutputDir != null && doneCount > 0)
              TextButton.icon(
                onPressed: _openBatchOutputDirectory,
                icon: const Icon(Icons.folder_open),
                label: const Text('Buka Folder Output'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_batchItems.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Belum ada file dalam antrean. Klik "Tambah File" untuk memilih beberapa file audio.',
              ),
            ),
          )
        else
          for (final item in _batchItems)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _BatchQueueItemCard(
                item: item,
                canRemove: !_batchRunning,
                onRemove: () => _removeBatchItem(item.sourcePath),
              ),
            ),
      ],
    );
  }
}

class _BatchQueueItemCard extends StatelessWidget {
  const _BatchQueueItemCard({
    required this.item,
    required this.canRemove,
    required this.onRemove,
  });

  final ConversionQueueItem item;
  final bool canRemove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = switch (item.status) {
      BatchItemStatus.pending => ('Pending', Colors.grey),
      BatchItemStatus.converting => ('Converting', Colors.lightBlueAccent),
      BatchItemStatus.done => ('Done', Colors.tealAccent),
      BatchItemStatus.skipped => ('Skipped', Colors.amberAccent),
      BatchItemStatus.failed => ('Failed', Colors.redAccent),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.fileName,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          _StatusBadge(
                            label: statusLabel,
                            color: statusColor,
                          ),
                          if (item.info != null)
                            _StatusBadge(
                              label: item.info!.codec.toUpperCase(),
                              color: Colors.white70,
                            ),
                          if (item.isLossy)
                            const _StatusBadge(
                              label: 'Lossy',
                              color: Colors.amberAccent,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: canRemove ? onRemove : null,
                  tooltip: 'Hapus dari antrean',
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            if (item.message != null && item.message!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                item.message!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
      ),
    );
  }
}
