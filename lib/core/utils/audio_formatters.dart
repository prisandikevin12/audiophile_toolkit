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

String _formatSampleRateKHz(int sampleRateHz) {
  if (sampleRateHz <= 0) return '-';
  if (sampleRateHz % 1000 == 0) {
    return '${sampleRateHz ~/ 1000} kHz';
  }
  return '${(sampleRateHz / 1000).toStringAsFixed(1)} kHz';
}

String _formatChannelLabel(int channels) {
  if (channels == 1) return 'Mono';
  if (channels == 2) return 'Stereo';
  return '$channels ch';
}

String formatInspectionSummary(
  AudioFileInfo info, {
  CutoffEstimate? cutoff,
  int? fileSizeBytesOverride,
}) {
  final fileSize = fileSizeBytesOverride ?? info.fileSizeBytes;
  final fileName = p.basename(info.path);
  final qualityParts = <String>[
    if (info.sampleRateHz > 0) _formatSampleRateKHz(info.sampleRateHz),
    if (info.bitDepth != null) '${info.bitDepth}-bit',
    if (info.bitrateBps != null && info.bitrateBps! > 0)
      formatBitrate(info.bitrateBps),
    _formatChannelLabel(info.channels),
    formatDuration(info.durationMs),
  ];
  final sizeSuffix = fileSize != null ? ' (${formatFileSize(fileSize)})' : '';

  final lines = <String>[
    'Ringkasan Cepat',
    'File: $fileName',
    'Format: ${info.codec.toUpperCase()} (${info.isLosslessCodec ? 'Lossless' : 'Lossy'})',
    'Kualitas: ${qualityParts.join(' / ')}$sizeSuffix',
  ];

  if (cutoff != null) {
    final quickCutoff = cutoff.isConclusive
        ? 'Perkiraan batas frekuensi di sekitar ${cutoff.estimatedCutoffHz} Hz. ${cutoff.reason}'
        : 'Belum dapat disimpulkan (Inconclusive). ${cutoff.reason}';
    lines.add(
      'Analisis Spektrum: $quickCutoff '
      '(Catatan: petunjuk spektral saja, bukan bukti pasti 100% asal lossless/lossy.)',
    );
  }

  lines.addAll([
    '',
    'Detail Teknis',
    'Lokasi: ${info.path}',
    'Codec: ${info.codec.toUpperCase()} (${info.isLosslessCodec ? 'Codec lossless' : 'Codec lossy'})',
    'Sample Rate: ${info.sampleRateHz} Hz',
    'Bit Depth: ${info.bitDepth != null ? '${info.bitDepth}-bit' : '-'}',
    'Channels: ${info.channels}',
    'Bitrate: ${formatBitrate(info.bitrateBps)}',
    'Durasi: ${formatDuration(info.durationMs)}',
    'Ukuran File: ${formatFileSize(fileSize)}',
    if (cutoff != null)
      'Perkiraan Cutoff: ${cutoff.isConclusive ? '${cutoff.estimatedCutoffHz} Hz' : 'Inconclusive'}',
    '',
  ]);

  final tags = info.tags;
  final tagLines = <String>[
    if (tags.title != null && tags.title!.trim().isNotEmpty)
      'Title: ${tags.title!.trim()}',
    if (tags.artist != null && tags.artist!.trim().isNotEmpty)
      'Artist: ${tags.artist!.trim()}',
    if (tags.album != null && tags.album!.trim().isNotEmpty)
      'Album: ${tags.album!.trim()}',
    if (tags.albumArtist != null && tags.albumArtist!.trim().isNotEmpty)
      'Album Artist: ${tags.albumArtist!.trim()}',
    if (tags.track != null && tags.track!.trim().isNotEmpty)
      'Track: ${tags.track!.trim()}',
    if (tags.year != null && tags.year!.trim().isNotEmpty)
      'Year / Date: ${tags.year!.trim()}',
    if (tags.genre != null && tags.genre!.trim().isNotEmpty)
      'Genre: ${tags.genre!.trim()}',
  ];

  if (tagLines.isEmpty) {
    lines.add('Metadata Tags: Tidak ada');
  } else {
    lines.add('Metadata Tags');
    lines.addAll(tagLines);
  }

  return lines.join('\n');
}
