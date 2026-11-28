import 'package:path/path.dart' as p;
import '../models/audio_file_info.dart';
import '../models/cutoff_estimate.dart';

String formatDuration(int durationMs) {
  if (durationMs < 0) return '-';
  final totalSeconds = durationMs ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}

String formatBitrate(int? bitrateBps) {
  if (bitrateBps == null || bitrateBps <= 0) return '-';
  return '${(bitrateBps / 1000).round()} kbps';
}

String formatFileSize(int? bytes) {
  if (bytes == null || bytes < 0) return '-';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String formatInspectionSummary(
  AudioFileInfo info, {
  CutoffEstimate? cutoff,
  int? fileSizeBytesOverride,
}) {
  final fileSize = fileSizeBytesOverride ?? info.fileSizeBytes;
  final lines = <String>[
    'File: ${p.basename(info.path)}',
    'Path: ${info.path}',
    'Codec: ${info.codec.toUpperCase()} (${info.isLosslessCodec ? 'Codec lossless' : 'Codec lossy'})',
    'Sample Rate: ${info.sampleRateHz} Hz',
    'Bit Depth: ${info.bitDepth != null ? '${info.bitDepth}-bit' : '-'}',
    'Channels: ${info.channels}',
    'Bitrate: ${formatBitrate(info.bitrateBps)}',
    'Duration: ${formatDuration(info.durationMs)}',
    'File Size: ${formatFileSize(fileSize)}',
  ];

  if (cutoff != null) {
    lines.add(
      'Spectral Cutoff: ${cutoff.isConclusive ? '${cutoff.estimatedCutoffHz} Hz' : 'Inconclusive'}',
    );
    lines.add('Cutoff Note: ${cutoff.reason}');
  }

  final tags = info.tags;
  final tagLines = <String>[
    if (tags.title != null && tags.title!.trim().isNotEmpty)
      '  Title: ${tags.title!.trim()}',
    if (tags.artist != null && tags.artist!.trim().isNotEmpty)
      '  Artist: ${tags.artist!.trim()}',
    if (tags.album != null && tags.album!.trim().isNotEmpty)
      '  Album: ${tags.album!.trim()}',
    if (tags.albumArtist != null && tags.albumArtist!.trim().isNotEmpty)
      '  Album Artist: ${tags.albumArtist!.trim()}',
    if (tags.track != null && tags.track!.trim().isNotEmpty)
      '  Track: ${tags.track!.trim()}',
    if (tags.year != null && tags.year!.trim().isNotEmpty)
      '  Year / Date: ${tags.year!.trim()}',
    if (tags.genre != null && tags.genre!.trim().isNotEmpty)
      '  Genre: ${tags.genre!.trim()}',
  ];

  if (tagLines.isEmpty) {
    lines.add('Metadata Tags: None');
  } else {
    lines.add('Metadata Tags:');
    lines.addAll(tagLines);
  }

  return lines.join('\n');
}
