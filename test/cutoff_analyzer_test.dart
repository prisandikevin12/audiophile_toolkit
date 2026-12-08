import 'support/cutoff_signal.dart';
import 'dart:typed_data';
import 'dart:io';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/desktop_audio_engine_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:audiophile_toolkit/core/services/cutoff_analyzer.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';

void main() {
  const info = AudioFileInfo(
    path: 'music.flac',
    codec: 'flac',
    sampleRateHz: 48000,
    channels: 1,
    durationMs: 16000,
    tags: AudioMetadataTags(),
  );
  test(
    'desktop reads binary PCM at multiple positions and reports progress',
    () async {
      final pcm = signal(16000);
      final positions = <String>[];
      final progress = <double>[];
      final engine = DesktopAudioEngineService(
        runProcess: (executable, args, {stdoutEncoding, stderrEncoding}) async {
          expect(stdoutEncoding, isNull);
          positions.add(args[args.indexOf('-ss') + 1]);
          return ProcessResult(1, 0, pcm, '');
        },
      );
      final result = await engine.estimateCutoff(
        info,
        onProgress: progress.add,
      );
      expect(result.estimatedCutoffHz, closeTo(16000, 250));
      expect(positions.toSet().length, 7);
      expect(progress.first, 0);
      expect(progress.last, 1);
      expect(result.activeSections, 7);
    },
  );
  test('decoder failure is inconclusive', () async {
    final engine = DesktopAudioEngineService(
      runProcess: (executable, args, {stdoutEncoding, stderrEncoding}) async =>
          ProcessResult(1, 1, <int>[], 'Corrupt input'),
    );
    final result = await engine.estimateCutoff(info);
    expect(result.isConclusive, isFalse);
    expect(result.reason, contains('Corrupt input'));
  });
  test('changing spectral boundary inside a section is inconclusive', () {
    final a = signal(8000);
    final b = signal(16000);
    a.setRange(a.length ~/ 2, a.length, b.sublist(b.length ~/ 2));
    final section = CutoffAnalyzer.analyzeSection(a, 48000, 1);
    expect(section.active, isTrue);
    expect(section.cutoffHz, isNull);
  });
  for (final cutoff in [8000, 16000, 20000]) {
    test('known synthetic cutoff $cutoff Hz', () {
      final section = CutoffAnalyzer.analyzeSection(signal(cutoff), 48000, 1);
      expect(section.active, isTrue);
      expect(section.cutoffHz, closeTo(cutoff, 250));
      final result = CutoffAnalyzer.summarize(List.filled(3, section));
      expect(result.isConclusive, isTrue);
    });
  }
  test('antiphase stereo preserves spectral evidence', () {
    expect(
      CutoffAnalyzer.analyzeSection(
        signal(16000, channels: 2),
        48000,
        2,
      ).cutoffHz,
      closeTo(16000, 250),
    );
  });
  test('broadband without sharp cutoff is inconclusive', () {
    final section = CutoffAnalyzer.analyzeSection(signal(24000), 48000, 1);
    expect(section.active, isTrue);
    expect(
      CutoffAnalyzer.summarize(List.filled(3, section)).isConclusive,
      isFalse,
    );
  });
  test(
    'pink-tilted broadband with 1-band transition shoulder detects cutoff',
    () {
      final fullBand = CutoffAnalyzer.analyzeSection(
        broadbandStereoSignal(pinkTilt: true),
        48000,
        2,
      );
      expect(fullBand.active, isTrue);
      expect(fullBand.cutoffHz, isNull);

      final withShoulder = CutoffAnalyzer.analyzeSection(
        broadbandStereoSignal(
          cutoffHz: 16750,
          pinkTilt: true,
          transitionBandHz: 250,
        ),
        48000,
        2,
      );
      expect(withShoulder.active, isTrue);
      expect(withShoulder.cutoffHz, closeTo(16750, 250));
      expect(
        CutoffAnalyzer.summarize(List.filled(3, withShoulder)).isConclusive,
        isTrue,
      );
    },
  );
  test('gradual roll-off and sparse tonal signals remain inconclusive', () {
    for (final order in [2, 4, 8]) {
      final section = CutoffAnalyzer.analyzeSection(
        gradualRolloffSignal(cornerHz: 14000, order: order),
        48000,
        2,
      );
      expect(section.active, isTrue);
      expect(section.cutoffHz, isNull);
    }
    final tonal = CutoffAnalyzer.analyzeSection(sparseTonalSignal(), 48000, 1);
    expect(tonal.active, isTrue);
    expect(tonal.cutoffHz, isNull);
  });
  test('short and silent samples are inconclusive', () {
    expect(CutoffAnalyzer.sectionStarts(7999), isEmpty);
    for (final pcm in [Uint8List(100), Uint8List(48000 * 8)]) {
      final section = CutoffAnalyzer.analyzeSection(pcm, 48000, 1);
      expect(section.active, isFalse);
      expect(
        CutoffAnalyzer.summarize(List.filled(7, section)).isConclusive,
        isFalse,
      );
    }
  });
  test('inconsistent sections and insufficient evidence are inconclusive', () {
    const a = CutoffSection(active: true, cutoffHz: 16000);
    const b = CutoffSection(active: true, cutoffHz: 12000);
    expect(CutoffAnalyzer.summarize([a, a, b]).isConclusive, isFalse);
    expect(CutoffAnalyzer.summarize([a, a]).isConclusive, isFalse);
    expect(
      CutoffAnalyzer.summarize([
        a,
        a,
        const CutoffSection(active: true),
      ]).isConclusive,
      isFalse,
    );
  });
  test('sampling covers track and PCM args preserve rate and channels', () {
    final starts = CutoffAnalyzer.sectionStarts(60000);
    expect(starts.length, 7);
    expect(starts.first, 0);
    expect(starts.last, 58);
    expect(FfmpegCommandBuilder.buildPcmSampleArgs('花.flac', 12.5), [
      '-v',
      'error',
      '-nostdin',
      '-ss',
      '12.500',
      '-i',
      '花.flac',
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
    ]);
  });
}
