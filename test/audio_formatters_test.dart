import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/core/utils/audio_formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('audio_formatters', () {
    test('formatDuration formats mm:ss, h:mm:ss, and negative safely', () {
      expect(formatDuration(-1), '-');
      expect(formatDuration(0), '00:00');
      expect(formatDuration(59000), '00:59');
      expect(formatDuration(245500), '04:05');
      expect(formatDuration(3661000), '1:01:01');
    });

    test(
      'formatBitrate formats kbps and handles missing/non-positive values',
      () {
        expect(formatBitrate(null), '-');
        expect(formatBitrate(0), '-');
        expect(formatBitrate(-100), '-');
        expect(formatBitrate(320000), '320 kbps');
        expect(formatBitrate(2850400), '2850 kbps');
      },
    );

    test('formatFileSize formats B, KB, MB, GB and missing values', () {
      expect(formatFileSize(null), '-');
      expect(formatFileSize(-1), '-');
      expect(formatFileSize(512), '512 B');
      expect(formatFileSize(1536), '1.5 KB');
      expect(formatFileSize(5 * 1024 * 1024), '5.00 MB');
      expect(formatFileSize(2 * 1024 * 1024 * 1024), '2.00 GB');
    });

    test('formatInspectionSummary builds clean plain-text report', () {
      const info = AudioFileInfo(
        path: 'C:/music/花になって.flac',
        codec: 'flac',
        sampleRateHz: 96000,
        bitDepth: 24,
        bitrateBps: 2850000,
        fileSizeBytes: 5242880,
        channels: 2,
        durationMs: 245500,
        tags: AudioMetadataTags(title: '花になって', artist: '緑黄色社会', year: '2023'),
      );
      const cutoff = CutoffEstimate(
        estimatedCutoffHz: 16750,
        reason: 'Penurunan energi teramati.',
      );

      final report = formatInspectionSummary(info, cutoff: cutoff);
      expect(report, startsWith('Ringkasan Cepat\n'));
      expect(report, contains('File: 花になって.flac'));
      expect(report, contains('Format: FLAC (Lossless)'));
      expect(
        report,
        contains(
          'Kualitas: 96 kHz / 24-bit / 2850 kbps / Stereo / 04:05 (5.00 MB)',
        ),
      );
      expect(
        report,
        contains(
          'Analisis Spektrum: Perkiraan batas frekuensi di sekitar 16750 Hz.',
        ),
      );
      expect(report, contains('Detail Teknis'));
      expect(report, contains('Codec: FLAC (Codec lossless)'));
      expect(report, contains('Sample Rate: 96000 Hz'));
      expect(report, contains('Bit Depth: 24-bit'));
      expect(report, contains('Bitrate: 2850 kbps'));
      expect(report, contains('Durasi: 04:05'));
      expect(report, contains('Ukuran File: 5.00 MB'));
      expect(report, contains('Perkiraan Cutoff: 16750 Hz'));
      expect(report, contains('Title: 花になって'));
      expect(report, contains('Artist: 緑黄色社会'));
      expect(report, contains('Year / Date: 2023'));
      expect(report, isNot(contains('Album:')));

      const untagged = AudioFileInfo(
        path: 'C:/music/raw.wav',
        codec: 'pcm_s16le',
        sampleRateHz: 44100,
        channels: 2,
        durationMs: 10000,
      );
      final untaggedReport = formatInspectionSummary(
        untagged,
        cutoff: const CutoffEstimate(
          reason: 'Tidak ditemukan batas potong tajam.',
        ),
      );
      expect(untaggedReport, contains('Kualitas: 44.1 kHz / Stereo / 00:10'));
      expect(
        untaggedReport,
        contains('Analisis Spektrum: Belum dapat disimpulkan (Inconclusive).'),
      );
      expect(untaggedReport, contains('Perkiraan Cutoff: Inconclusive'));
      expect(untaggedReport, contains('Metadata Tags: Tidak ada'));
    });
  });
}
