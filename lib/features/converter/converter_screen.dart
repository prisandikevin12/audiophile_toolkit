import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/audio_file_info.dart';
import '../../core/models/conversion_queue_item.dart';
import '../../core/models/peq_models.dart';
import '../../core/services/audio_engine_service.dart';
import '../../core/services/batch_conversion_runner.dart';
import '../../core/services/output_file_service.dart';
import '../../core/services/peq_ffmpeg_filter.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/theme/studio_widgets.dart';
import '../peq/peq_providers.dart';

enum _ConverterMode { single, batch }

class ConverterScreen extends ConsumerStatefulWidget {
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
  ConsumerState<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends ConsumerState<ConverterScreen> {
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
      final outPath = p.normalize(
        p.absolute(
          p.extension(selectedPath).toLowerCase() == '.${format.extension}'
              ? selectedPath
              : '$selectedPath.${format.extension}',
        ),
      );
      if (await widget.outputFiles.isSameFile(src.path, outPath)) {
        if (mounted) {
          setState(
            () => _statusMessage =
                'Pilih nama atau lokasi lain agar file sumber tetap aman.',
          );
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
              'File ini sudah ada:\n$outPath\n\nMengganti file akan menghapus isi sebelumnya.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Ganti File'),
              ),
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
      final bakeProfile = ref.read(activeBakePeqProfileProvider);
      final audioFilterGraph = bakeProfile == null
          ? null
          : FfmpegPeqFilterBuilder.buildFilterGraph(bakeProfile);
      await widget.engine.convertAudio(
        inputPath: src.path,
        outputPath: outPath,
        format: format,
        overrideTags: tags,
        overwrite: exists,
        bitrateKbps: bitrateKbps,
        audioFilterGraph: audioFilterGraph,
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

    final incomingPaths = picked.files
        .map((f) => f.path)
        .whereType<String>()
        .toList();
    if (incomingPaths.isEmpty) return;

    final previousCount = _batchItems.length;
    final merged = BatchConversionRunner.appendUniquePaths(
      _batchItems,
      incomingPaths,
    );
    if (merged.length == previousCount) return;

    final newlyAddedPaths = merged
        .skip(previousCount)
        .map((item) => item.sourcePath)
        .toList();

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
      _batchItems = _batchItems
          .where((item) => item.sourcePath != sourcePath)
          .toList();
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
    List<ConversionQueueItem> items,
  ) {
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
      final bakeProfile = ref.read(activeBakePeqProfileProvider);
      final audioFilterGraph = bakeProfile == null
          ? null
          : FfmpegPeqFilterBuilder.buildFilterGraph(bakeProfile);
      final summary = await _batchRunner.run(
        items: _batchItems,
        outputDirectory: outputDir,
        format: _batchFormat,
        existingPolicy: _existingPolicy,
        bitrateKbps: batchBitrateKbps,
        audioFilterGraph: audioFilterGraph,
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
    final bakePeq = ref.watch(activeBakePeqProfileProvider);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 10,
            children: [
              Text(
                'Lossless-Aware Converter',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  SegmentedButton<_ConverterMode>(
                    segments: const [
                      ButtonSegment(
                        value: _ConverterMode.single,
                        label: Text('Single File'),
                        icon: Icon(Icons.audio_file, size: 17),
                      ),
                      ButtonSegment(
                        value: _ConverterMode.batch,
                        label: Text('Batch Queue'),
                        icon: Icon(Icons.queue_music, size: 17),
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
                      icon: const Icon(Icons.folder_open, size: 18),
                      label: const Text('Pilih Sumber'),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _mode == _ConverterMode.single
                ? _buildSingleFileView(context, bakePeq)
                : _buildBatchQueueView(context, bakePeq),
          ),
        ],
      ),
    );
  }

  Widget _buildBakePeqBanner(BuildContext context, PeqProfile profile) {
    final hasFilter = FfmpegPeqFilterBuilder.buildFilterGraph(profile) != null;
    final preampLabel = profile.preampDb > 0
        ? '+${profile.preampDb.toStringAsFixed(1)} dB'
        : '${profile.preampDb.toStringAsFixed(1)} dB';

    return Card(
      key: const Key('converter_bake_peq_banner'),
      color: StudioColors.accentTint,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: StudioColors.accent.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.tune,
                      color: StudioColors.accent,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bake PEQ Aktif: ${profile.name}',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(color: StudioColors.accent),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          hasFilter
                              ? '${profile.activeBandCount} band aktif • Preamp $preampLabel • EQ akan di-bake permanen ke audio output.'
                              : 'Profil datar (0 band aktif, preamp $preampLabel) — hasil konversi tetap bit-transparent.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: StudioColors.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              key: const Key('converter_clear_bake_peq_btn'),
              onPressed: (_converting || _batchRunning)
                  ? null
                  : () {
                      ref.read(activeBakePeqProfileProvider.notifier).state =
                          null;
                    },
              icon: const Icon(Icons.close, size: 16),
              label: const Text('Lepas'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSingleFileView(BuildContext context, PeqProfile? bakePeq) {
    final showUpscaleWarning =
        _sourceInfo != null &&
        !_sourceInfo!.isLosslessCodec &&
        _targetFormat.isLossless;
    final isErrorStatus =
        _statusMessage != null &&
        (_statusMessage!.startsWith('Gagal') ||
            _statusMessage!.contains('file sumber tetap aman'));

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (bakePeq != null) ...[
          _buildBakePeqBanner(context, bakePeq),
          const SizedBox(height: 12),
        ],
        if (_loadingSource) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Membaca metadata file sumber…',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  const ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(4)),
                    child: LinearProgressIndicator(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (!_loadingSource && _sourceInfo == null && _statusMessage == null)
          StudioEmptyStateCard(
            icon: Icons.swap_horiz,
            title: 'Pilih file audio untuk dikonversi',
            description:
                'Konversi lokal ke FLAC, WAV, ALAC, Opus, atau MP3 sambil menyunting tag metadata dan menjaga file sumber tetap aman.',
            actionLabel: 'Pilih File Audio Sumber',
            actionIcon: Icons.folder_open,
            onAction: _pickSource,
          ),
        if (_sourceInfo != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Text(
                        'File: ${_sourceInfo!.path} (${_sourceInfo!.codec.toUpperCase()})',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      StudioStatusPill(
                        label: _sourceInfo!.isLosslessCodec
                            ? 'Lossless'
                            : 'Lossy',
                        foreground: _sourceInfo!.isLosslessCodec
                            ? StudioColors.emerald
                            : StudioColors.amber,
                        background: _sourceInfo!.isLosslessCodec
                            ? StudioColors.emeraldBg
                            : StudioColors.amberBg,
                        icon: _sourceInfo!.isLosslessCodec
                            ? Icons.verified_outlined
                            : Icons.compress,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AudioOutputFormat>(
                    key: const ValueKey('single_format_dropdown'),
                    initialValue: _targetFormat,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Format Output',
                    ),
                    items: AudioOutputFormat.values
                        .map(
                          (f) => DropdownMenuItem(
                            value: f,
                            child: Text(
                              f.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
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
                          _targetBitrateKbps ??
                          _targetFormat.defaultBitrateKbps,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Bitrate / Kualitas',
                      ),
                      items: _targetFormat.supportedBitratesKbps
                          .map(
                            (kbps) => DropdownMenuItem(
                              value: kbps,
                              child: Text(
                                '$kbps kbps',
                                overflow: TextOverflow.ellipsis,
                                style: tabularTextStyle(null),
                              ),
                            ),
                          )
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
                    const StudioWarningBanner(
                      message:
                          'Peringatan: Sumber berformat lossy. Mengonversi ke format lossless hanya memperbesar ukuran file tanpa mengembalikan detail audio yang hilang.',
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const StudioSectionHeader(
                    title: 'Metadata Tags',
                    icon: Icons.sell_outlined,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    enabled: !_busy,
                    controller: _titleCtrl,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    enabled: !_busy,
                    controller: _artistCtrl,
                    decoration: const InputDecoration(labelText: 'Artist'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    enabled: !_busy,
                    controller: _albumCtrl,
                    decoration: const InputDecoration(labelText: 'Album'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    enabled: !_busy,
                    controller: _albumArtistCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Album Artist',
                    ),
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final trackField = TextField(
                        enabled: !_busy,
                        controller: _trackCtrl,
                        decoration: const InputDecoration(labelText: 'Track'),
                      );
                      final yearField = TextField(
                        enabled: !_busy,
                        controller: _yearCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Year / Date',
                        ),
                      );
                      if (constraints.maxWidth < 360) {
                        return Column(
                          children: [
                            trackField,
                            const SizedBox(height: 10),
                            yearField,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: trackField),
                          const SizedBox(width: 10),
                          Expanded(child: yearField),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    enabled: !_busy,
                    controller: _genreCtrl,
                    decoration: const InputDecoration(labelText: 'Genre'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _convert,
                icon: Icon(
                  _converting ? Icons.hourglass_top : Icons.save_as_outlined,
                  size: 18,
                ),
                label: Text(_converting ? 'Mengonversi...' : 'Simpan Sebagai…'),
              ),
              if (_completedOutputPath != null)
                TextButton.icon(
                  onPressed: _openOutputLocation,
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: const Text('Buka Lokasi File'),
                ),
            ],
          ),
        ],
        if (_statusMessage != null) ...[
          const SizedBox(height: 12),
          if (isErrorStatus)
            StudioErrorBanner(message: _statusMessage!)
          else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: StudioColors.emeraldBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: StudioColors.emerald.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.check_circle_outline,
                      color: StudioColors.emerald,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _statusMessage!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: StudioColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildBatchQueueView(BuildContext context, PeqProfile? bakePeq) {
    final total = _batchItems.length;
    final doneCount = _batchItems
        .where((item) => item.status == BatchItemStatus.done)
        .length;
    final skippedCount = _batchItems
        .where((item) => item.status == BatchItemStatus.skipped)
        .length;
    final failedCount = _batchItems
        .where((item) => item.status == BatchItemStatus.failed)
        .length;
    final processedCount = doneCount + skippedCount + failedCount;
    final hasPending = _batchItems.any(
      (item) => item.status == BatchItemStatus.pending,
    );
    final lossyCount = _batchItems.where((item) => item.isLossy).length;
    final showBatchUpscaleWarning = _batchFormat.isLossless && lossyCount > 0;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (bakePeq != null) ...[
          _buildBakePeqBanner(context, bakePeq),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _batchRunning ? null : _pickBatchFiles,
              icon: const Icon(Icons.playlist_add, size: 18),
              label: const Text('Tambah File'),
            ),
            OutlinedButton.icon(
              onPressed: _batchRunning ? null : _pickBatchOutputDirectory,
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('Pilih Folder Output'),
            ),
            TextButton.icon(
              onPressed: (_batchRunning || _batchItems.isEmpty)
                  ? null
                  : _clearBatchQueue,
              icon: const Icon(Icons.clear_all, size: 18),
              label: const Text('Kosongkan Antrean'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: StudioColors.surfaceInset,
                    borderRadius: BorderRadius.circular(8),
                    border: const Border.fromBorderSide(
                      BorderSide(color: StudioColors.borderSubtle),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.folder_outlined,
                        size: 16,
                        color: StudioColors.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Folder Output: ${_batchOutputDir ?? 'Belum dipilih'}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: _batchOutputDir != null
                                    ? StudioColors.textPrimary
                                    : StudioColors.textSecondary,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AudioOutputFormat>(
                  key: ValueKey('batch_format_${_batchFormat.name}'),
                  initialValue: _batchFormat,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Format Output Batch',
                  ),
                  items: AudioOutputFormat.values
                      .map(
                        (f) => DropdownMenuItem(
                          value: f,
                          child: Text(f.label, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: _batchRunning
                      ? null
                      : (val) {
                          if (val == null) return;
                          setState(() {
                            _batchFormat = val;
                            _batchBitrateKbps = val.defaultBitrateKbps;
                            _batchCancelled = false;
                            _batchItems = _resetQueueItemsToPending(
                              _batchItems,
                            );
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
                    ),
                    items: _batchFormat.supportedBitratesKbps
                        .map(
                          (kbps) => DropdownMenuItem(
                            value: kbps,
                            child: Text(
                              '$kbps kbps',
                              overflow: TextOverflow.ellipsis,
                              style: tabularTextStyle(null),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _batchRunning
                        ? null
                        : (val) {
                            if (val == null) return;
                            setState(() {
                              _batchBitrateKbps = val;
                              _batchCancelled = false;
                              _batchItems = _resetQueueItemsToPending(
                                _batchItems,
                              );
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
                                _batchItems = _resetQueueItemsToPending(
                                  _batchItems,
                                );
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
                                _batchItems = _resetQueueItemsToPending(
                                  _batchItems,
                                );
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
          StudioWarningBanner(
            message:
                'Peringatan: $lossyCount file dalam antrean berformat lossy. Mengonversi ke format lossless hanya memperbesar ukuran file tanpa mengembalikan detail audio yang hilang.',
          ),
        ],
        const SizedBox(height: 12),
        if (total > 0) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value:
                          (_probingBatch &&
                              !_batchRunning &&
                              processedCount == 0)
                          ? null
                          : processedCount / total,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Progres: $processedCount / $total'
                    '${processedCount > 0 ? ' (Selesai: $doneCount, Dilewati: $skippedCount, Gagal: $failedCount)' : ''}'
                    '${_batchCancelled ? ' • Dibatalkan' : ''}',
                    style: tabularTextStyle(
                      Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: StudioColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed:
                            (!_batchRunning &&
                                _batchOutputDir != null &&
                                hasPending)
                            ? _startBatch
                            : null,
                        icon: const Icon(Icons.play_arrow, size: 18),
                        label: const Text('Mulai Batch'),
                      ),
                      if (_batchRunning)
                        OutlinedButton.icon(
                          onPressed: _cancellingBatch ? null : _cancelBatch,
                          icon: const Icon(Icons.stop, size: 18),
                          label: Text(
                            _cancellingBatch ? 'Membatalkan…' : 'Batalkan',
                          ),
                        ),
                      if (_batchOutputDir != null && doneCount > 0)
                        TextButton.icon(
                          onPressed: _openBatchOutputDirectory,
                          icon: const Icon(Icons.folder_open, size: 18),
                          label: const Text('Buka Folder Output'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ] else ...[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: null,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Mulai Batch'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (_batchItems.isEmpty)
          StudioEmptyStateCard(
            icon: Icons.queue_music,
            title: 'Antrean konversi masih kosong',
            description:
                'Belum ada file dalam antrean. Klik "Tambah File" untuk memilih beberapa file audio.',
            actionLabel: 'Pilih Beberapa File Audio',
            actionIcon: Icons.playlist_add,
            onAction: _pickBatchFiles,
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
    final (statusLabel, statusFg, statusBg, statusIcon) = switch (item.status) {
      BatchItemStatus.pending => (
        'Pending',
        StudioColors.textSecondary,
        StudioColors.neutralPillBg,
        Icons.schedule,
      ),
      BatchItemStatus.converting => (
        'Converting',
        StudioColors.sky,
        StudioColors.skyBg,
        Icons.sync,
      ),
      BatchItemStatus.done => (
        'Done',
        StudioColors.emerald,
        StudioColors.emeraldBg,
        Icons.check_circle_outline,
      ),
      BatchItemStatus.skipped => (
        'Skipped',
        StudioColors.amber,
        StudioColors.amberBg,
        Icons.skip_next,
      ),
      BatchItemStatus.failed => (
        'Failed',
        StudioColors.coralRed,
        StudioColors.coralRedBg,
        Icons.error_outline,
      ),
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
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          StudioStatusPill(
                            label: statusLabel,
                            foreground: statusFg,
                            background: statusBg,
                            icon: statusIcon,
                          ),
                          if (item.info != null)
                            StudioStatusPill(
                              label: item.info!.codec.toUpperCase(),
                              foreground: StudioColors.textPrimary,
                              background: StudioColors.surfaceInset,
                            ),
                          if (item.isLossy)
                            const StudioStatusPill(
                              label: 'Lossy',
                              foreground: StudioColors.amber,
                              background: StudioColors.amberBg,
                              icon: Icons.compress,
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
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: item.status == BatchItemStatus.failed
                      ? StudioColors.coralRed
                      : StudioColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
