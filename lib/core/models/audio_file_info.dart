enum InspectionVerdict {
  trueLossless,
  suspectedTranscode,
  lossy,
  inconclusive,
}

enum AudioOutputFormat {
  flac(label: 'FLAC', extension: 'flac', isLossless: true),
  wav(label: 'WAV (PCM)', extension: 'wav', isLossless: true),
  alac(label: 'ALAC (.m4a)', extension: 'm4a', isLossless: true),
  opus(label: 'Opus', extension: 'opus', isLossless: false),
  mp3(label: 'MP3', extension: 'mp3', isLossless: false);

  const AudioOutputFormat({
    required this.label,
    required this.extension,
    required this.isLossless,
  });

  final String label;
  final String extension;
  final bool isLossless;

  List<int> get supportedBitratesKbps => switch (this) {
        AudioOutputFormat.mp3 => const [320, 256, 192, 128],
        AudioOutputFormat.opus => const [256, 192, 128, 96],
        AudioOutputFormat.flac ||
        AudioOutputFormat.wav ||
        AudioOutputFormat.alac =>
          const [],
      };

  int? get defaultBitrateKbps => switch (this) {
        AudioOutputFormat.mp3 => 320,
        AudioOutputFormat.opus => 192,
        AudioOutputFormat.flac ||
        AudioOutputFormat.wav ||
        AudioOutputFormat.alac =>
          null,
      };
}

class AudioMetadataTags {
  const AudioMetadataTags({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.year,
    this.track,
    this.genre,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? year;
  final String? track;
  final String? genre;

  String? get trackNumber => track;

  bool get isEmpty =>
      _isBlank(title) &&
      _isBlank(artist) &&
      _isBlank(album) &&
      _isBlank(albumArtist) &&
      _isBlank(track) &&
      _isBlank(year) &&
      _isBlank(genre);

  bool get hasAny => !isEmpty;

  static bool _isBlank(String? value) => value == null || value.trim().isEmpty;
}

class AudioFileInfo {
  const AudioFileInfo({
    required this.path,
    required this.codec,
    required this.sampleRateHz,
    this.bitDepth,
    this.bitrateBps,
    this.fileSizeBytes,
    required this.channels,
    required this.durationMs,
    this.tags = const AudioMetadataTags(),
  });

  final String path;
  final String codec;
  final int sampleRateHz;
  final int? bitDepth;
  final int? bitrateBps;
  final int? fileSizeBytes;
  final int channels;
  final int durationMs;
  final AudioMetadataTags tags;

  bool get isLosslessCodec {
    final normalized = codec.toLowerCase();
    return normalized == 'flac' ||
        normalized == 'alac' ||
        normalized.startsWith('pcm_');
  }
}

class InspectionResult {
  const InspectionResult({
    required this.fileInfo,
    required this.verdict,
    this.estimatedCutoffHz,
    this.spectrogramPath,
    this.note,
  });

  final AudioFileInfo fileInfo;
  final InspectionVerdict verdict;
  final int? estimatedCutoffHz;
  final String? spectrogramPath;
  final String? note;
}
