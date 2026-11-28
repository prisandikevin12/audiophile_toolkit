import 'dart:convert';
import '../models/audio_file_info.dart';
import '../models/cutoff_estimate.dart';

abstract class AudioEngineService {
  Future<bool> isAvailable();
  Future<AudioFileInfo> inspectFile(String filePath);
  Future<CutoffEstimate> estimateCutoff(AudioFileInfo info,
      {void Function(double)? onProgress});
  Future<String> generateSpectrogram(String inputPath, String outputImagePath);
  Future<void> convertAudio({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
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
    final rawTags = format['tags'] as Map<String, dynamic>? ?? {};

    final sampleRate = int.tryParse('${audioStream['sample_rate'] ?? ''}') ?? 0;
    final bitDepth = int.tryParse(
        '${audioStream['bits_per_raw_sample'] ?? audioStream['bits_per_sample'] ?? ''}');
    final bitrate =
        int.tryParse('${audioStream['bit_rate'] ?? format['bit_rate'] ?? ''}');
    final durationSec = double.tryParse('${format['duration'] ?? ''}') ?? 0.0;

    return AudioFileInfo(
      path: filePath,
      codec: '${audioStream['codec_name'] ?? 'unknown'}',
      sampleRateHz: sampleRate,
      bitDepth: bitDepth == 0 ? null : bitDepth,
      bitrateBps: bitrate,
      channels: (audioStream['channels'] as num?)?.toInt() ?? 2,
      durationMs: (durationSec * 1000).round(),
      tags: AudioMetadataTags(
        title: _readTag(rawTags, 'title'),
        artist: _readTag(rawTags, 'artist'),
        album: _readTag(rawTags, 'album'),
        year: _readTag(rawTags, 'date'),
        track: _readTag(rawTags, 'track'),
      ),
    );
  }

  static String? _readTag(Map<String, dynamic> tags, String key) {
    for (final entry in tags.entries) {
      if (entry.key.toLowerCase() == key.toLowerCase()) {
        final value = '${entry.value}'.trim();
        return value.isEmpty ? null : value;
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

    switch (format) {
      case AudioOutputFormat.flac:
        args.addAll(['-c:a', 'flac', '-compression_level', '5']);
      case AudioOutputFormat.wav:
        args.addAll(['-c:a', 'pcm_s24le']);
      case AudioOutputFormat.alac:
        args.addAll(['-c:a', 'alac']);
      case AudioOutputFormat.opus:
        args.addAll(['-c:a', 'libopus', '-b:a', '192k']);
      case AudioOutputFormat.mp3:
        args.addAll(['-c:a', 'libmp3lame', '-b:a', '320k']);
    }

    if (overrideTags != null) {
      if (overrideTags.title != null && overrideTags.title!.isNotEmpty) {
        args.addAll(['-metadata', 'title=${overrideTags.title}']);
      }
      if (overrideTags.artist != null && overrideTags.artist!.isNotEmpty) {
        args.addAll(['-metadata', 'artist=${overrideTags.artist}']);
      }
      if (overrideTags.album != null && overrideTags.album!.isNotEmpty) {
        args.addAll(['-metadata', 'album=${overrideTags.album}']);
      }
      if (overrideTags.year != null && overrideTags.year!.isNotEmpty) {
        args.addAll(['-metadata', 'date=${overrideTags.year}']);
      }
      if (overrideTags.track != null && overrideTags.track!.isNotEmpty) {
        args.addAll(['-metadata', 'track=${overrideTags.track}']);
      }
    }

    args.add(outputPath);
    return args;
  }
}
