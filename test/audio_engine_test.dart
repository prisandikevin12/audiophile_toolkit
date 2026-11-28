import 'dart:convert';
import 'dart:io';

import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ffprobe decodes UTF-8 stdout before parsing Japanese tags', () async {
    final bytes = utf8.encode(jsonEncode({
      'streams': [
        {
          'codec_type': 'audio',
          'codec_name': 'flac',
          'sample_rate': '44100',
          'channels': 2
        },
      ],
      'format': {
        'tags': {'TITLE': '花になって', 'ALBUM': '緑黄色社会', 'artist': '日本語 🎵'}
      },
    }));
    final engine = DesktopAudioEngineService(
      runProcess: (executable, arguments,
          {stdoutEncoding, stderrEncoding}) async {
        // A non-UTF-8 system encoding reproduces the Windows regression.
        return ProcessResult(
            1, 0, (stdoutEncoding ?? latin1).decode(bytes), '');
      },
    );

    final info = await engine.inspectFile('C:/音楽/花になって.flac');
    expect(info.path, 'C:/音楽/花になって.flac');
    expect(info.tags.title, '花になって');
    expect(info.tags.album, '緑黄色社会');
    expect(info.tags.artist, '日本語 🎵');
  });

  group('FfprobeParser', () {
    test('parses FLAC stream metadata and tags accurately', () {
      const sampleJson = '''
      {
        "streams": [
          {
            "codec_type": "audio",
            "codec_name": "flac",
            "sample_rate": "96000",
            "bits_per_raw_sample": "24",
            "channels": 2
          }
        ],
        "format": {
          "duration": "245.5",
          "bit_rate": "2850000",
          "tags": {
            "TITLE": "Test Track",
            "artist": "Test Artist",
            "ALBUM": "Test Album"
          }
        }
      }
      ''';

      final info = FfprobeParser.parse('/tmp/test.flac', sampleJson);

      expect(info.codec, 'flac');
      expect(info.sampleRateHz, 96000);
      expect(info.bitDepth, 24);
      expect(info.channels, 2);
      expect(info.durationMs, 245500);
      expect(info.isLosslessCodec, isTrue);
      expect(info.tags.title, 'Test Track');
      expect(info.tags.artist, 'Test Artist');
      expect(info.tags.album, 'Test Album');
    });
  });

  group('FfmpegCommandBuilder', () {
    test('conversion overwrites only when explicitly enabled', () {
      final args = FfmpegCommandBuilder.buildConvertArgs(
        inputPath: '/in/song.wav',
        outputPath: '/out/song.flac',
        format: AudioOutputFormat.flac,
        overwrite: true,
      );
      expect(args, contains('-y'));
      expect(args, isNot(contains('-n')));
    });
    test('conversion refuses overwriting by default', () {
      final args = FfmpegCommandBuilder.buildConvertArgs(
        inputPath: '/in/song.wav',
        outputPath: '/out/song.flac',
        format: AudioOutputFormat.flac,
      );
      expect(args, contains('-n'));
      expect(args, isNot(contains('-y')));
    });

    test('builds FLAC conversion command with metadata overrides', () {
      final args = FfmpegCommandBuilder.buildConvertArgs(
        inputPath: '/in/song.wav',
        outputPath: '/out/song.flac',
        format: AudioOutputFormat.flac,
        overrideTags: const AudioMetadataTags(
          title: 'My Song',
          artist: 'My Band',
        ),
      );

      expect(args,
          containsAllInOrder(['-c:a', 'flac', '-compression_level', '5']));
      expect(args, containsAllInOrder(['-metadata', 'title=My Song']));
      expect(args, containsAllInOrder(['-metadata', 'artist=My Band']));
      expect(args.last, '/out/song.flac');
    });
  });
}
