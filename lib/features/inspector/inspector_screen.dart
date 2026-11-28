import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/audio_file_info.dart';
import '../../core/models/cutoff_estimate.dart';
import '../../core/services/audio_engine_service.dart';

class InspectorScreen extends StatefulWidget {
  const InspectorScreen({super.key, required this.engine});

  final AudioEngineService engine;

  @override
  State<InspectorScreen> createState() => _InspectorScreenState();
}

class _InspectorScreenState extends State<InspectorScreen> {
  AudioFileInfo? _info;
  String? _spectrogramPath;
  String? _error;
  bool _loading = false;
  CutoffEstimate? _cutoff;
  double? _progress;
  String _stage = '';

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
      _cutoff = null;
      _progress = null;
      _stage = 'Membaca metadata dan spektrogram…';
    });

    try {
      final info = await widget.engine.inspectFile(path);
      if (!mounted) return;
      setState(() => _info = info);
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
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 24,
                      runSpacing: 12,
                      children: [
                        _SpecChip('Codec', _info!.codec.toUpperCase()),
                        _SpecChip('Sample Rate', '${_info!.sampleRateHz} Hz'),
                        _SpecChip(
                            'Bit Depth',
                            _info!.bitDepth != null
                                ? '${_info!.bitDepth}-bit'
                                : '-'),
                        _SpecChip('Channels', '${_info!.channels}'),
                        _SpecChip(
                          'Jenis codec',
                          _info!.isLosslessCodec
                              ? 'Codec lossless'
                              : 'Codec lossy',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _MetadataCard(tags: _info!.tags),
                const SizedBox(height: 16),
                if (_cutoff != null) ...[
                  Card(
                      child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              _cutoff!.isConclusive
                                  ? 'Perkiraan cutoff: ${_cutoff!.estimatedCutoffHz} Hz'
                                  : 'Inconclusive',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 8),
                          Text(_cutoff!.reason),
                          const SizedBox(height: 8),
                          const Text(
                              'Petunjuk spektral saja. Mastering atau filter juga dapat membatasi frekuensi; hasil ini tidak memastikan asal lossy atau lossless.'),
                        ]),
                  )),
                  const SizedBox(height: 16),
                ],
                if (_spectrogramPath != null &&
                    File(_spectrogramPath!).existsSync())
                  SizedBox(
                    height: 400,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        File(_spectrogramPath!),
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
              ],
            ],
          )),
        ],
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
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Metadata Tags',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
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
