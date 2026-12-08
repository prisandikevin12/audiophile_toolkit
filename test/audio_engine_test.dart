import 'dart:convert';
import 'dart:io';

import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ffprobe decodes UTF-8 stdout before parsing Japanese tags', () async {
    final bytes = utf8.encode(
      jsonEncode({
        'streams': [
          {
            'codec_type': 'audio',
            'codec_name': 'flac',
            'sample_rate': '44100',
            'channels': 2,
          },
        ],
        'format': {
          'tags': {'TITLE': '花になって', 'ALBUM': '緑黄色社会', 'artist': '日本語 🎵'},
        },
      }),
    );
    final engine = DesktopAudioEngineService(
      runProcess:
          (executable, arguments, {stdoutEncoding, stderrEncoding}) async {
            // A non-UTF-8 system encoding reproduces the Windows regression.
            return ProcessResult(
              1,
              0,
              (stdoutEncoding ?? latin1).decode(bytes),
              '',
            );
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
          "size": "5242880",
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
      expect(info.bitrateBps, 2850000);
      expect(info.fileSizeBytes, 5242880);
      expect(info.channels, 2);
      expect(info.durationMs, 245500);
      expect(info.isLosslessCodec, isTrue);
      expect(info.tags.title, 'Test Track');
      expect(info.tags.artist, 'Test Artist');
      expect(info.tags.album, 'Test Album');
      expect(info.tags.albumArtist, isNull);
      expect(info.tags.track, isNull);
      expect(info.tags.year, isNull);
      expect(info.tags.genre, isNull);
      expect(info.tags.hasAny, isTrue);
    });

    test(
      'extracts all common tags case-insensitively with format/stream fallback and UTF-8',
      () {
        const opusJson = '''
      {
        "streams": [
          {
            "codec_type": "audio",
            "codec_name": "opus",
            "sample_rate": "48000",
            "channels": 2,
            "tags": {
              "TITLE": "夜に駆ける",
              "ArTiSt": "YOASOBI",
              "album": "THE BOOK",
              "ALBUMARTIST": "YOASOBI 🎵",
              "TRACKNUMBER": "03/09",
              "YEAR": "2021",
              "GeNrE": "J-Pop"
            }
          }
        ],
        "format": {
          "duration": "261.0",
          "tags": {
            "title": "   ",
            "ALBUM": "THE BOOK (Format Priority)"
          }
        }
      }
      ''';

        final info = FfprobeParser.parse('/tmp/track.opus', opusJson);

        expect(info.tags.title, '夜に駆ける');
        expect(info.tags.artist, 'YOASOBI');
        expect(info.tags.album, 'THE BOOK (Format Priority)');
        expect(info.tags.albumArtist, 'YOASOBI 🎵');
        expect(info.tags.track, '03/09');
        expect(info.tags.trackNumber, '03/09');
        expect(info.tags.year, '2021');
        expect(info.tags.genre, 'J-Pop');
        expect(info.tags.isEmpty, isFalse);
      },
    );

    test(
      'leaves missing and whitespace-only tags null without fabricating',
      () {
        const untaggedJson = '''
      {
        "streams": [
          {
            "codec_type": "audio",
            "codec_name": "pcm_s16le",
            "sample_rate": "44100",
            "bits_per_sample": 16,
            "channels": 2,
            "tags": {"title": "   "}
          }
        ],
        "format": {
          "duration": "12.0"
        }
      }
      ''';

        final info = FfprobeParser.parse('/tmp/untagged.wav', untaggedJson);

        expect(info.tags.isEmpty, isTrue);
        expect(info.tags.hasAny, isFalse);
        expect(info.tags.title, isNull);
        expect(info.tags.artist, isNull);
        expect(info.tags.album, isNull);
        expect(info.tags.albumArtist, isNull);
        expect(info.tags.track, isNull);
        expect(info.tags.year, isNull);
        expect(info.tags.genre, isNull);
      },
    );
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

      expect(
        args,
        containsAllInOrder(['-c:a', 'flac', '-compression_level', '5']),
      );
      expect(args, containsAllInOrder(['-metadata', 'title=My Song']));
      expect(args, containsAllInOrder(['-metadata', 'artist=My Band']));
      expect(args.last, '/out/song.flac');
    });

    test('includes all trimmed UTF-8 metadata overrides and skips blanks', () {
      final args = FfmpegCommandBuilder.buildConvertArgs(
        inputPath: '/in/source.flac',
        outputPath: '/out/edited.flac',
        format: AudioOutputFormat.flac,
        overrideTags: const AudioMetadataTags(
          title: ' 花になって ',
          artist: '緑黄色社会',
          album: '   ',
          albumArtist: 'Ryokuoushoku Shakai',
          track: '4/12',
          year: '2023',
          genre: 'J-Pop',
        ),
      );

      expect(args, containsAllInOrder(['-map_metadata', '0']));
      expect(args, containsAllInOrder(['-metadata', 'title=花になって']));
      expect(args, containsAllInOrder(['-metadata', 'artist=緑黄色社会']));
      expect(
        args,
        containsAllInOrder(['-metadata', 'album_artist=Ryokuoushoku Shakai']),
      );
      expect(args, containsAllInOrder(['-metadata', 'date=2023']));
      expect(args, containsAllInOrder(['-metadata', 'track=4/12']));
      expect(args, containsAllInOrder(['-metadata', 'genre=J-Pop']));
      expect(args.where((a) => a.startsWith('album=')), isEmpty);
    });

    test(
      'applies explicit MP3/Opus bitrates and ignores bitrate for lossless',
      () {
        final mp3Default = FfmpegCommandBuilder.buildConvertArgs(
          inputPath: '/in/song.flac',
          outputPath: '/out/song.mp3',
          format: AudioOutputFormat.mp3,
        );
        expect(
          mp3Default,
          containsAllInOrder(['-c:a', 'libmp3lame', '-b:a', '320k']),
        );

        final mp3Custom = FfmpegCommandBuilder.buildConvertArgs(
          inputPath: '/in/song.flac',
          outputPath: '/out/song.mp3',
          format: AudioOutputFormat.mp3,
          bitrateKbps: 192,
        );
        expect(
          mp3Custom,
          containsAllInOrder(['-c:a', 'libmp3lame', '-b:a', '192k']),
        );

        final opusCustom = FfmpegCommandBuilder.buildConvertArgs(
          inputPath: '/in/song.flac',
          outputPath: '/out/song.opus',
          format: AudioOutputFormat.opus,
          bitrateKbps: 128,
        );
        expect(
          opusCustom,
          containsAllInOrder(['-c:a', 'libopus', '-b:a', '128k']),
        );

        for (final format in [
          AudioOutputFormat.flac,
          AudioOutputFormat.wav,
          AudioOutputFormat.alac,
        ]) {
          final losslessArgs = FfmpegCommandBuilder.buildConvertArgs(
            inputPath: '/in/song.wav',
            outputPath: '/out/song.${format.extension}',
            format: format,
            bitrateKbps: 128,
          );
          expect(losslessArgs, isNot(contains('-b:a')));
        }
      },
    );

    test(
      'emits -af only when audioFilterGraph is non-empty while keeping -n and metadata',
      () {
        final plainArgs = FfmpegCommandBuilder.buildConvertArgs(
          inputPath: '/in/song.flac',
          outputPath: '/out/song.flac',
          format: AudioOutputFormat.flac,
          audioFilterGraph: '   ',
        );
        expect(plainArgs, isNot(contains('-af')));
        expect(plainArgs.first, '-n');
        expect(plainArgs, containsAllInOrder(['-map_metadata', '0']));

        const filter =
            'volume=-4.200dB:precision=double,equalizer=f=1000:t=q:w=1.4:g=4.2:r=f64';
        final eqArgs = FfmpegCommandBuilder.buildConvertArgs(
          inputPath: '/in/song.flac',
          outputPath: '/out/song.mp3',
          format: AudioOutputFormat.mp3,
          bitrateKbps: 320,
          audioFilterGraph: filter,
        );
        expect(eqArgs.first, '-n');
        expect(eqArgs, containsAllInOrder(['-map_metadata', '0']));
        expect(eqArgs, containsAllInOrder(['-af', filter]));
        expect(
          eqArgs,
          containsAllInOrder(['-c:a', 'libmp3lame', '-b:a', '320k']),
        );
      },
    );
  });

  group('DesktopAudioEngineService binary errors', () {
    test(
      'throws user-friendly MissingAudioBinaryException when executable is missing',
      () async {
        final engine = DesktopAudioEngineService(
          runProcess:
              (executable, arguments, {stdoutEncoding, stderrEncoding}) async {
                throw ProcessException(
                  executable,
                  arguments,
                  'The system cannot find the file specified.',
                  2,
                );
              },
        );

        await expectLater(
          engine.inspectFile('C:/music/song.flac'),
          throwsA(
            isA<MissingAudioBinaryException>().having(
              (e) => e.toString(),
              'message',
              allOf(contains('ffprobe'), contains('PATH')),
            ),
          ),
        );
        await expectLater(
          engine.convertAudio(
            inputPath: 'C:/music/song.flac',
            outputPath: 'C:/out/song.mp3',
            format: AudioOutputFormat.mp3,
          ),
          throwsA(
            isA<MissingAudioBinaryException>().having(
              (e) => e.toString(),
              'message',
              allOf(contains('ffmpeg'), contains('PATH')),
            ),
          ),
        );
      },
    );

    test(
      'preserves real stderr ProcessException for non-zero exit codes',
      () async {
        final engine = DesktopAudioEngineService(
          runProcess:
              (executable, arguments, {stdoutEncoding, stderrEncoding}) async {
                return ProcessResult(
                  1,
                  1,
                  '',
                  'Invalid data found when processing input',
                );
              },
        );

        await expectLater(
          engine.inspectFile('C:/music/corrupt.flac'),
          throwsA(
            isA<ProcessException>().having(
              (e) => e.message,
              'stderr',
              contains('Invalid data found when processing input'),
            ),
          ),
        );
      },
    );
  });
}
