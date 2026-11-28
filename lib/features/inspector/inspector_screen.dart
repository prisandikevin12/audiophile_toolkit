import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/audio_file_info.dart';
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

  Future<void> _pickAndInspect() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: audioFileExtensions,
      allowMultiple: false,
    );
    final path = picked?.files.single.path;
    if (path == null) return;

    setState(() {
      _loading = true;
      _error = null;
      _spectrogramPath = null;
    });

    try {
      final info = await widget.engine.inspectFile(path);
      final tempOut = p.join(
        Directory.systemTemp.path,
        'spect_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      final specPath = await widget.engine.generateSpectrogram(path, tempOut);
      setState(() {
        _info = info;
        _spectrogramPath = specPath;
      });
    } catch (e) {
      setState(() => _error = 'Gagal memeriksa file: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
          if (_loading) const LinearProgressIndicator(),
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
                      'Status Dasar',
                      _info!.isLosslessCodec
                          ? 'Lossless Container'
                          : 'Lossy Source',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_spectrogramPath != null &&
                File(_spectrogramPath!).existsSync())
              Expanded(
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
