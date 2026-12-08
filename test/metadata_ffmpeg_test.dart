import 'dart:io';

import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'edited UTF-8 metadata tags survive real FFmpeg conversion and ffprobe readback',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'metadata-roundtrip-',
      );
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      final sourceFlac = '${directory.path}/source.flac';
      final created = await Process.run('ffmpeg', [
        '-v',
        'error',
        '-y',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:sample_rate=48000:duration=1',
        '-c:a',
        'flac',
        '-metadata',
        'title=Original Title',
        '-metadata',
        'artist=Original Artist',
        '-metadata',
        'album=Original Album',
        '-metadata',
        'album_artist=Original Album Artist',
        '-metadata',
        'track=1',
        '-metadata',
        'date=2020',
        '-metadata',
        'genre=Ambient',
        sourceFlac,
      ]);
      expect(created.exitCode, 0, reason: '${created.stderr}');

      final engine = DesktopAudioEngineService();

      // 1. Full UTF-8 metadata override on FLAC conversion.
      final editedFlac = '${directory.path}/edited.flac';
      await engine.convertAudio(
        inputPath: sourceFlac,
        outputPath: editedFlac,
        format: AudioOutputFormat.flac,
        overrideTags: const AudioMetadataTags(
          title: '花になって',
          artist: '緑黄色社会',
          album: 'ピンクブルー',
          albumArtist: 'Ryokuoushoku Shakai',
          track: '3/12',
          year: '2023',
          genre: 'J-Pop',
        ),
      );
      final flacInfo = await engine.inspectFile(editedFlac);
      expect(flacInfo.tags.title, '花になって');
      expect(flacInfo.tags.artist, '緑黄色社会');
      expect(flacInfo.tags.album, 'ピンクブルー');
      expect(flacInfo.tags.albumArtist, 'Ryokuoushoku Shakai');
      expect(flacInfo.tags.track, '3/12');
      expect(flacInfo.tags.year, '2023');
      expect(flacInfo.tags.genre, 'J-Pop');

      // 2. Partial override on MP3 conversion preserves existing tags via -map_metadata 0.
      final partialMp3 = '${directory.path}/partial.mp3';
      await engine.convertAudio(
        inputPath: sourceFlac,
        outputPath: partialMp3,
        format: AudioOutputFormat.mp3,
        overrideTags: const AudioMetadataTags(
          title: 'Remastered Title',
          genre: 'Electronic',
        ),
      );
      final mp3Info = await engine.inspectFile(partialMp3);
      expect(mp3Info.tags.title, 'Remastered Title');
      expect(mp3Info.tags.artist, 'Original Artist');
      expect(mp3Info.tags.album, 'Original Album');
      expect(mp3Info.tags.albumArtist, 'Original Album Artist');
      expect(mp3Info.tags.track, '1');
      expect(mp3Info.tags.year, '2020');
      expect(mp3Info.tags.genre, 'Electronic');

      // 3. Opus conversion stores Vorbis comments in stream.tags; ffprobe readback must find them.
      final editedOpus = '${directory.path}/edited.opus';
      await engine.convertAudio(
        inputPath: sourceFlac,
        outputPath: editedOpus,
        format: AudioOutputFormat.opus,
        overrideTags: const AudioMetadataTags(
          title: '夜に駆ける',
          artist: 'YOASOBI',
          album: 'THE BOOK',
          albumArtist: 'YOASOBI',
          track: '2',
          year: '2021',
          genre: 'Pop',
        ),
      );
      final opusInfo = await engine.inspectFile(editedOpus);
      expect(opusInfo.tags.title, '夜に駆ける');
      expect(opusInfo.tags.artist, 'YOASOBI');
      expect(opusInfo.tags.album, 'THE BOOK');
      expect(opusInfo.tags.albumArtist, 'YOASOBI');
      expect(opusInfo.tags.track, '2');
      expect(opusInfo.tags.year, '2021');
      expect(opusInfo.tags.genre, 'Pop');
    },
    skip: Platform.environment['RUN_FFMPEG_TESTS'] != '1',
  );
}
