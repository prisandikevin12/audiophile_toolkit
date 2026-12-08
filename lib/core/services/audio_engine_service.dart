import 'dart:convert';
import '../models/audio_file_info.dart';
import '../models/cutoff_estimate.dart';

abstract class AudioEngineService {
  Future<bool> isAvailable();
  Future<AudioFileInfo> inspectFile(String filePath);
  Future<CutoffEstimate> estimateCutoff(
    AudioFileInfo info, {
    void Function(double)? onProgress,
  });
  Future<String> generateSpectrogram(String inputPath, String outputImagePath);
  Future<void> convertAudio({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
    int? bitrateKbps,
    String? audioFilterGraph,
  });
}

class FfprobeParser {
  static AudioFileInfo parse(String filePath, String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final streams = (decoded['streams'] as List<dynamic>? ?? []);
    final audioStream = streams.cast<Map<String, dynamic>>().firstWhere(
      (s) => s['codec_type'] == 'audio',
      orElse: () => throw const FormatException('No audio stream found.'),
    );

    final format = decoded['format'] as Map<String, dynamic>? ?? {};
    final tagSources = [
      _asTagMap(format['tags']),
      _asTagMap(audioStream['tags']),
    ];

    final sampleRate = int.tryParse('${audioStream['sample_rate'] ?? ''}') ?? 0;
    final bitDepth = int.tryParse(
      '${audioStream['bits_per_raw_sample'] ?? audioStream['bits_per_sample'] ?? ''}',
    );
    final bitrate = int.tryParse(
      '${audioStream['bit_rate'] ?? format['bit_rate'] ?? ''}',
    );
    final fileSizeBytes = int.tryParse('${format['size'] ?? ''}');
    final durationSec = double.tryParse('${format['duration'] ?? ''}') ?? 0.0;

    return AudioFileInfo(
      path: filePath,
      codec: '${audioStream['codec_name'] ?? 'unknown'}',
      sampleRateHz: sampleRate,
      bitDepth: bitDepth == 0 ? null : bitDepth,
      bitrateBps: bitrate,
      fileSizeBytes: fileSizeBytes,
      channels: (audioStream['channels'] as num?)?.toInt() ?? 2,
      durationMs: (durationSec * 1000).round(),
      tags: AudioMetadataTags(
        title: _readTag(tagSources, const ['title']),
        artist: _readTag(tagSources, const ['artist']),
        album: _readTag(tagSources, const ['album']),
        albumArtist: _readTag(tagSources, const [
          'album_artist',
          'albumartist',
        ]),
        year: _readTag(tagSources, const ['date', 'year']),
        track: _readTag(tagSources, const ['track', 'tracknumber']),
        genre: _readTag(tagSources, const ['genre']),
      ),
    );
  }

  static Map<String, dynamic> _asTagMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((key, value) => MapEntry('$key', value));
    }
    return const {};
  }

  static String? _readTag(
    List<Map<String, dynamic>> sources,
    List<String> keys,
  ) {
    final normalizedKeys = keys.map((k) => k.toLowerCase()).toList();
    for (final source in sources) {
      for (final targetKey in normalizedKeys) {
        for (final entry in source.entries) {
          if (entry.key.toLowerCase() == targetKey) {
            if (entry.value == null) continue;
            final value = '${entry.value}'.trim();
            if (value.isNotEmpty) return value;
          }
        }
      }
    }
    return null;
  }
}

class FfmpegCommandBuilder {
  static List<String> buildPcmSampleArgs(String path, double startSeconds) => [
    '-v',
    'error',
    '-nostdin',
    '-ss',
    startSeconds.toStringAsFixed(3),
    '-i',
    path,
    '-t',
    '2',
    '-map',
    '0:a:0',
    '-vn',
    '-sn',
    '-dn',
    '-c:a',
    'pcm_f32le',
    '-f',
    'f32le',
    'pipe:1',
  ];

  static List<String> buildSpectrogramArgs({
    required String inputPath,
    required String outputImagePath,
    int width = 1200,
    int height = 600,
  }) {
    return [
      '-y',
      '-i',
      inputPath,
      '-lavfi',
      'showspectrumpic=s=${width}x$height:legend=1:scale=log',
      outputImagePath,
    ];
  }

  static List<String> buildConvertArgs({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
    int? bitrateKbps,
    String? audioFilterGraph,
  }) {
    final args = <String>[
      overwrite ? '-y' : '-n',
      '-i',
      inputPath,
      '-map',
      '0:a:0',
      '-map_metadata',
      '0',
    ];

    final trimmedFilter = audioFilterGraph?.trim();
    if (trimmedFilter != null && trimmedFilter.isNotEmpty) {
      args.addAll(['-af', trimmedFilter]);
    }

    switch (format) {
      case AudioOutputFormat.flac:
        args.addAll(['-c:a', 'flac', '-compression_level', '5']);
      case AudioOutputFormat.wav:
        args.addAll(['-c:a', 'pcm_s24le']);
      case AudioOutputFormat.alac:
        args.addAll(['-c:a', 'alac']);
      case AudioOutputFormat.opus:
        final kbps = bitrateKbps ?? format.defaultBitrateKbps ?? 192;
        args.addAll(['-c:a', 'libopus', '-b:a', '${kbps}k']);
      case AudioOutputFormat.mp3:
        final kbps = bitrateKbps ?? format.defaultBitrateKbps ?? 320;
        args.addAll(['-c:a', 'libmp3lame', '-b:a', '${kbps}k']);
    }

    if (overrideTags != null) {
      _addMetadataArg(args, 'title', overrideTags.title);
      _addMetadataArg(args, 'artist', overrideTags.artist);
      _addMetadataArg(args, 'album', overrideTags.album);
      _addMetadataArg(args, 'album_artist', overrideTags.albumArtist);
      _addMetadataArg(args, 'date', overrideTags.year);
      _addMetadataArg(args, 'track', overrideTags.track);
      _addMetadataArg(args, 'genre', overrideTags.genre);
    }

    args.add(outputPath);
    return args;
  }

  static void _addMetadataArg(List<String> args, String key, String? rawValue) {
    final value = rawValue?.trim();
    if (value != null && value.isNotEmpty) {
      args.addAll(['-metadata', '$key=$value']);
    }
  }
}
