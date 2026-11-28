import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/audio_file_info.dart';
import '../../core/models/cutoff_estimate.dart';
import '../../core/services/audio_engine_service.dart';
import '../../core/services/output_file_service.dart';
import '../../core/utils/audio_formatters.dart';

class InspectorScreen extends StatefulWidget {
  const InspectorScreen({
    super.key,
    required this.engine,
    this.outputFiles = const OutputFileService(),
    this.onOpenInConverter,
  });

  final AudioEngineService engine;
  final OutputFileService outputFiles;
  final void Function(AudioFileInfo info)? onOpenInConverter;

  @override
  State<InspectorScreen> createState() => _InspectorScreenState();
}

class _InspectorScreenState extends State<InspectorScreen> {
  AudioFileInfo? _info;
  int? _resolvedFileSizeBytes;
  String? _spectrogramPath;
  String? _error;
  bool _loading = false;
  bool _savingSpectrogram = false;
  CutoffEstimate? _cutoff;
  double? _progress;
  String _stage = '';

  int? _resolveFileSize(AudioFileInfo info) {
    if (info.fileSizeBytes != null) return info.fileSizeBytes;
    try {
      final file = File(info.path);
      if (file.existsSync()) return file.lengthSync();
    } catch (_) {
      // Ignore unreadable filesystem metadata; never fabricate size.
    }
    return null;
  }

  Future<void> _pickAndInspect() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: audioFileExtensions,
      allowMultiple: false,
    );
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;

    setState(() {
      _loading = true;
      _error = null;
      _spectrogramPath = null;
      _info = null;
      _resolvedFileSizeBytes = null;
      _cutoff = null;
      _progress = null;
      _stage = 'Membaca metadata dan spektrogram…';
    });

    try {
      final info = await widget.engine.inspectFile(path);
      if (!mounted) return;
      setState(() {
        _info = info;
        _resolvedFileSizeBytes = _resolveFileSize(info);
      });
      final tempOut = p.join(
        Directory.systemTemp.path,
        'spect_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      try {
        final specPath = await widget.engine.generateSpectrogram(path, tempOut);
        if (!mounted) return;
        setState(() => _spectrogramPath = specPath);
      } catch (e) {
        if (!mounted) return;
        setState(() => _error = 'Spektrogram tidak tersedia: $e');
      }
      setState(() => _stage = 'Menganalisis cutoff dari cuplikan PCM…');
      try {
        final cutoff =
            await widget.engine.estimateCutoff(info, onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        });
        if (mounted) setState(() => _cutoff = cutoff);
      } catch (e) {
        if (mounted) {
          setState(() => _cutoff =
              CutoffEstimate(reason: 'Analisis PCM tidak tersedia: $e'));
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal memeriksa file: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copySummary() async {
    final info = _info;
    if (info == null) return;
    final summary = formatInspectionSummary(
      info,
      cutoff: _cutoff,
      fileSizeBytesOverride: _resolvedFileSizeBytes,
    );
    await Clipboard.setData(ClipboardData(text: summary));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Ringkasan teknis disalin ke clipboard.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _saveSpectrogram() async {
    final info = _info;
    final specPath = _spectrogramPath;
    if (info == null || specPath == null || _savingSpectrogram) return;
    final sourceSpecFile = File(specPath);
    if (!sourceSpecFile.existsSync()) return;

    setState(() => _savingSpectrogram = true);
    try {
      final selectedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan Spektrogram…',
        fileName: '${p.basenameWithoutExtension(info.path)}_spectrogram.png',
        initialDirectory: p.dirname(info.path),
        type: FileType.custom,
        allowedExtensions: const ['png'],
        lockParentWindow: true,
      );
      if (!mounted || selectedPath == null || selectedPath.trim().isEmpty) {
        return;
      }
      final outPath = p.normalize(p.absolute(
        p.extension(selectedPath).toLowerCase() == '.png'
            ? selectedPath
            : '$selectedPath.png',
      ));
      if (await widget.outputFiles.isSameFile(info.path, outPath)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content:
                  Text('Pilih lokasi lain agar file audio sumber tetap aman.'),
            ),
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
                'File ini sudah ada:\n$outPath\n\nMengganti file akan menghapus isi sebelumnya.'),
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
      await sourceSpecFile.copy(outPath);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Spektrogram disimpan: $outPath')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menyimpan spektrogram: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingSpectrogram = false);
    }
  }

  Future<void> _openSpectrogramLightbox() async {
    final specPath = _spectrogramPath;
    final info = _info;
    if (specPath == null || info == null || !File(specPath).existsSync()) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => _SpectrogramLightboxDialog(
        imagePath: specPath,
        title: 'Spektrogram — ${p.basename(info.path)}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasSpectrogram =
        _spectrogramPath != null && File(_spectrogramPath!).existsSync();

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
                'Audio Inspector',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              FilledButton.icon(
                onPressed: _loading ? null : _pickAndInspect,
                icon: const Icon(Icons.audio_file),
                label: const Text('Pilih File Audio'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
              child: ListView(
            padding: EdgeInsets.zero,
            children: [
              if (_loading) ...[
                LinearProgressIndicator(value: _progress),
                Text(_stage),
              ],
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              if (_info != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tooltip(
                          message: _info!.path,
                          child: Text(
                            p.basename(_info!.path),
                            style: Theme.of(context).textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          _info!.path,
                          style: Theme.of(context).textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 20,
                          runSpacing: 8,
                          children: [
                            _SpecChip('Codec', _info!.codec.toUpperCase()),
                            _SpecChip(
                                'Sample Rate', '${_info!.sampleRateHz} Hz'),
                            _SpecChip(
                              'Bit Depth',
                              _info!.bitDepth != null
                                  ? '${_info!.bitDepth}-bit'
                                  : '-',
                            ),
                            _SpecChip('Channels', '${_info!.channels}'),
                            _SpecChip(
                                'Bitrate', formatBitrate(_info!.bitrateBps)),
                            _SpecChip(
                                'Duration', formatDuration(_info!.durationMs)),
                            _SpecChip(
                              'File Size',
                              formatFileSize(_resolvedFileSizeBytes),
                            ),
                            _SpecChip(
                              'Jenis codec',
                              _info!.isLosslessCodec
                                  ? 'Codec lossless'
                                  : 'Codec lossy',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: (hasSpectrogram && !_savingSpectrogram)
                          ? _saveSpectrogram
                          : null,
                      icon: const Icon(Icons.save_alt),
                      label: const Text('Simpan Spektrogram'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _copySummary,
                      icon: const Icon(Icons.copy),
                      label: const Text('Salin Ringkasan'),
                    ),
                    if (widget.onOpenInConverter != null)
                      FilledButton.tonalIcon(
                        onPressed: () => widget.onOpenInConverter!(_info!),
                        icon: const Icon(Icons.swap_horiz),
                        label: const Text('Buka di Converter'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_cutoff != null) ...[
                  Card(
                      child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              _cutoff!.isConclusive
                                  ? 'Perkiraan cutoff: ${_cutoff!.estimatedCutoffHz} Hz'
                                  : 'Inconclusive',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 6),
                          Text(_cutoff!.reason),
                          const SizedBox(height: 6),
                          const Text(
                              'Petunjuk spektral saja. Mastering atau filter juga dapat membatasi frekuensi; hasil ini tidak memastikan asal lossy atau lossless.'),
                        ]),
                  )),
                  const SizedBox(height: 12),
                ],
                _MetadataCard(tags: _info!.tags),
                const SizedBox(height: 12),
                if (hasSpectrogram) ...[
                  MouseRegion(
                    cursor: SystemMouseCursors.zoomIn,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _openSpectrogramLightbox,
                      child: SizedBox(
                        height: 400,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            File(_spectrogramPath!),
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Klik spektrogram untuk memperbesar (zoom).',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ],
          )),
        ],
      ),
    );
  }
}

class _SpectrogramLightboxDialog extends StatefulWidget {
  const _SpectrogramLightboxDialog({
    required this.imagePath,
    required this.title,
  });

  final String imagePath;
  final String title;

  @override
  State<_SpectrogramLightboxDialog> createState() =>
      _SpectrogramLightboxDialogState();
}

class _SpectrogramLightboxDialogState
    extends State<_SpectrogramLightboxDialog> {
  final TransformationController _controller = TransformationController();
  double _scale = 1.0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setScale(double target) {
    final clamped = target.clamp(1.0, 6.0);
    setState(() {
      _scale = clamped;
      _controller.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200, maxHeight: 820),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Perkecil',
                    onPressed:
                        _scale > 1.0 ? () => _setScale(_scale - 0.5) : null,
                    icon: const Icon(Icons.zoom_out),
                  ),
                  IconButton(
                    tooltip: 'Reset Zoom',
                    onPressed: _scale != 1.0 ? () => _setScale(1.0) : null,
                    icon: const Icon(Icons.fit_screen),
                  ),
                  IconButton(
                    tooltip: 'Perbesar',
                    onPressed:
                        _scale < 6.0 ? () => _setScale(_scale + 0.5) : null,
                    icon: const Icon(Icons.zoom_in),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: InteractiveViewer(
                    transformationController: _controller,
                    minScale: 1.0,
                    maxScale: 6.0,
                    onInteractionEnd: (_) {
                      setState(() {
                        _scale = _controller.value.getMaxScaleOnAxis();
                      });
                    },
                    child: Center(
                      child: Image.file(
                        File(widget.imagePath),
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetadataCard extends StatelessWidget {
  const _MetadataCard({required this.tags});

  final AudioMetadataTags tags;

  @override
  Widget build(BuildContext context) {
    final entries = <MapEntry<String, String>>[
      if (tags.title != null && tags.title!.trim().isNotEmpty)
        MapEntry('Title', tags.title!.trim()),
      if (tags.artist != null && tags.artist!.trim().isNotEmpty)
        MapEntry('Artist', tags.artist!.trim()),
      if (tags.album != null && tags.album!.trim().isNotEmpty)
        MapEntry('Album', tags.album!.trim()),
      if (tags.albumArtist != null && tags.albumArtist!.trim().isNotEmpty)
        MapEntry('Album Artist', tags.albumArtist!.trim()),
      if (tags.track != null && tags.track!.trim().isNotEmpty)
        MapEntry('Track', tags.track!.trim()),
      if (tags.year != null && tags.year!.trim().isNotEmpty)
        MapEntry('Year / Date', tags.year!.trim()),
      if (tags.genre != null && tags.genre!.trim().isNotEmpty)
        MapEntry('Genre', tags.genre!.trim()),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Metadata Tags',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            if (entries.isEmpty)
              const Text('Tidak ada metadata tag pada file ini.')
            else
              for (var i = 0; i < entries.length; i++) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        entries[i].key,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(entries[i].value)),
                  ],
                ),
                if (i + 1 < entries.length) const SizedBox(height: 6),
              ],
          ],
        ),
      ),
    );
  }
}

class _SpecChip extends StatelessWidget {
  const _SpecChip(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        Text(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }
}
