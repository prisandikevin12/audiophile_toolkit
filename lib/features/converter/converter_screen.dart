import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/audio_file_info.dart';
import '../../core/services/audio_engine_service.dart';
import '../../core/services/output_file_service.dart';

class ConverterScreen extends StatefulWidget {
  const ConverterScreen(
      {super.key,
      required this.engine,
      this.outputFiles = const OutputFileService()});

  final AudioEngineService engine;
  final OutputFileService outputFiles;

  @override
  State<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends State<ConverterScreen> {
  AudioFileInfo? _sourceInfo;
  AudioOutputFormat _targetFormat = AudioOutputFormat.flac;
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

  @override
  void dispose() {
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
      setState(() {
        _sourceInfo = info;
        _titleCtrl.text = info.tags.title ?? '';
        _artistCtrl.text = info.tags.artist ?? '';
        _albumCtrl.text = info.tags.album ?? '';
        _albumArtistCtrl.text = info.tags.albumArtist ?? '';
        _trackCtrl.text = info.tags.track ?? '';
        _yearCtrl.text = info.tags.year ?? '';
        _genreCtrl.text = info.tags.genre ?? '';
      });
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

  @override
  Widget build(BuildContext context) {
    final showUpscaleWarning = _sourceInfo != null &&
        !_sourceInfo!.isLosslessCodec &&
        _targetFormat.isLossless;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: ListView(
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
              FilledButton.icon(
                onPressed: _busy ? null : _pickSource,
                icon: const Icon(Icons.folder_open),
                label: const Text('Pilih Sumber'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loadingSource) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
          if (_sourceInfo != null) ...[
            Text(
                'File: ${_sourceInfo!.path} (${_sourceInfo!.codec.toUpperCase()})'),
            const SizedBox(height: 16),
            DropdownButtonFormField<AudioOutputFormat>(
              initialValue: _targetFormat,
              decoration: const InputDecoration(
                labelText: 'Format Output',
                border: OutlineInputBorder(),
              ),
              items: AudioOutputFormat.values
                  .map((f) => DropdownMenuItem(value: f, child: Text(f.label)))
                  .toList(),
              onChanged: _busy
                  ? null
                  : (val) {
                      if (val != null) setState(() => _targetFormat = val);
                    },
            ),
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
      ),
    );
  }
}
