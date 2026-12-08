import 'dart:io';
import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/peq_preview_service.dart';
import 'package:audiophile_toolkit/core/services/soloud_abx_audio_player.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fake_abx_audio_player.dart';

class _StubEngine implements AudioEngineService {
  _StubEngine({this.durationMs = 10000});

  final int durationMs;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AudioFileInfo> inspectFile(String filePath) async => AudioFileInfo(
    path: filePath,
    codec: 'flac',
    sampleRateHz: 48000,
    bitDepth: 24,
    channels: 2,
    durationMs: durationMs,
  );

  @override
  Future<CutoffEstimate> estimateCutoff(
    AudioFileInfo info, {
    void Function(double)? onProgress,
  }) async => const CutoffEstimate(reason: 'stub');

  @override
  Future<String> generateSpectrogram(
    String inputPath,
    String outputImagePath,
  ) async => outputImagePath;

  @override
  Future<void> convertAudio({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
    int? bitrateKbps,
    String? audioFilterGraph,
  }) async {}
}

class _FakeSoloudBackend implements SoloudBackend {
  bool _initialized = false;
  int _nextId = 1;
  int deinitCount = 0;

  @override
  bool get isInitialized => _initialized;

  @override
  Future<void> init({required int sampleRateHz}) async {
    _initialized = true;
  }

  @override
  void deinit() {
    _initialized = false;
    deinitCount++;
  }

  @override
  Future<Object> loadFile(String path) async => 'src_${_nextId++}';

  @override
  Duration getLength(Object source) => const Duration(seconds: 10);

  @override
  SoundHandle play(
    Object source, {
    required double volume,
    required bool looping,
    required bool paused,
  }) => SoundHandle(_nextId++);

  @override
  SoundHandle createVoiceGroup() => SoundHandle(_nextId++);

  @override
  void addVoicesToGroup(
    SoundHandle groupHandle,
    List<SoundHandle> voiceHandles,
  ) {}

  @override
  void destroyVoiceGroup(SoundHandle groupHandle) {}

  @override
  void setPause(SoundHandle handle, bool paused) {}

  @override
  void setVolume(SoundHandle handle, double volume) {}

  @override
  void fadeVolume(SoundHandle handle, double toVolume, Duration duration) {}

  @override
  void seek(SoundHandle handle, Duration position) {}

  @override
  Duration getPosition(SoundHandle handle) => Duration.zero;

  @override
  Future<void> stop(SoundHandle handle) async {}

  @override
  Future<void> disposeSource(Object source) async {}
}

PeqProfile _sampleProfile() {
  final now = DateTime.utc(2026, 12, 8);
  return PeqProfile(
    id: 'p1',
    name: 'Test PEQ',
    preampDb: -3.0,
    bands: const [
      PeqBand(
        id: 'b1',
        type: PeqFilterType.pk,
        frequencyHz: 1000.0,
        gainDb: 3.0,
        q: 1.4,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('PeqPreviewSegment & FfmpegPeqPreviewCommandBuilder', () {
    test(
      'suggestDefaultSegment returns null for <= 30s and 25s window for longer tracks',
      () {
        expect(PeqPreviewSegment.suggestDefaultSegment(25000), isNull);
        expect(PeqPreviewSegment.suggestDefaultSegment(30000), isNull);

        final seg = PeqPreviewSegment.suggestDefaultSegment(200000);
        expect(seg, isNotNull);
        expect(seg!.startMs, 30000);
        expect(seg.durationMs, 25000);
        expect(seg.isValid, isTrue);
      },
    );

    test('computeTargetSampleRate caps at 96000 Hz', () {
      expect(
        FfmpegPeqPreviewCommandBuilder.computeTargetSampleRate(44100),
        44100,
      );
      expect(
        FfmpegPeqPreviewCommandBuilder.computeTargetSampleRate(192000),
        96000,
      );
      expect(FfmpegPeqPreviewCommandBuilder.computeTargetSampleRate(0), 48000);
    });

    test(
      'builds loudness measure and WAV render args with optional filter graph',
      () {
        const filter =
            'volume=-3.000dB:precision=double,equalizer=f=1000:t=q:w=1.4:g=3:r=f64';
        final measureArgs =
            FfmpegPeqPreviewCommandBuilder.buildLoudnessMeasureArgs(
              inputPath: '/music/song.flac',
              targetSampleRateHz: 48000,
              startMs: 1000,
              durationMs: 4000,
              peqFilterGraph: filter,
            );
        expect(measureArgs, containsAllInOrder(['-v', 'info']));
        expect(measureArgs, containsAllInOrder(['-f', 'null', '-']));
        final measureAf = measureArgs[measureArgs.indexOf('-af') + 1];
        expect(
          measureAf,
          contains('atrim=start_sample=48000:end_sample=240000'),
        );
        expect(measureAf, contains(filter));
        expect(
          measureAf,
          contains('loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json'),
        );

        final wavArgs = FfmpegPeqPreviewCommandBuilder.buildPreviewWavArgs(
          inputPath: '/music/song.flac',
          outputPath: '/tmp/eq.wav',
          targetSampleRateHz: 48000,
          startMs: 1000,
          durationMs: 4000,
          peqFilterGraph: filter,
          gainDb: -1.25,
        );
        expect(wavArgs, containsAllInOrder(['-c:a', 'pcm_s24le', '-f', 'wav']));
        final wavAf = wavArgs[wavArgs.indexOf('-af') + 1];
        expect(wavAf, contains(filter));
        expect(wavAf, contains('apad=whole_len=192000'));
        expect(wavAf, contains('volume=-1.250dB:precision=double'));
      },
    );
  });

  group('PeqPreviewService validation & cleanup', () {
    test(
      'cleans up temp dir on failure and guards non-prefixed paths',
      () async {
        final root = await Directory.systemTemp.createTemp('peq-unit-fail-');
        final unrelated = await Directory.systemTemp.createTemp(
          'keep-peq-dir-',
        );
        addTearDown(() async {
          if (await root.exists()) await root.delete(recursive: true);
          if (await unrelated.exists()) await unrelated.delete(recursive: true);
        });

        final service = PeqPreviewService(
          engine: _StubEngine(durationMs: 10000),
          tempRoot: root,
          runProcess: (_, __, {stdoutEncoding, stderrEncoding}) async =>
              ProcessResult(0, 1, '', 'ffmpeg boom'),
        );

        await expectLater(
          service.prepare(
            PeqPreviewRequest(
              sourcePath: '/music/song.flac',
              profile: _sampleProfile(),
            ),
          ),
          throwsA(isA<PeqPreviewException>()),
        );
        expect(await root.list().toList(), isEmpty);

        await service.cleanup(unrelated.path);
        expect(await unrelated.exists(), isTrue);
      },
    );
  });

  group('LockstepPeqPreviewPlayer & SoloudSessionCoordinator', () {
    test(
      'maps EQ ON to slot B, Bypass to slot A, and coordinates with ABX player',
      () async {
        final coordinator = SoloudSessionCoordinator();
        final abxPlayer = SoloudAbxAudioPlayer(
          backend: _FakeSoloudBackend(),
          coordinator: coordinator,
        );
        final peqInner = SoloudAbxAudioPlayer(
          backend: _FakeSoloudBackend(),
          coordinator: coordinator,
        );
        final peqPlayer = LockstepPeqPreviewPlayer(player: peqInner);
        addTearDown(() async {
          await abxPlayer.dispose();
          await peqPlayer.dispose();
        });

        // Start an ABX session first.
        await abxPlayer.loadPair(
          wavAPath: '/tmp/abx_a.wav',
          wavBPath: '/tmp/abx_b.wav',
          sampleRateHz: 48000,
          initialXSource: AbxSource.a,
        );
        expect(abxPlayer.currentState.isLoaded, isTrue);

        const fakePreview = PeqPreparedPreview(
          bypassWavPath: '/tmp/bypass.wav',
          eqWavPath: '/tmp/eq.wav',
          tempDirPath: '/tmp/audiophile_toolkit_peq_1',
          sampleRateHz: 48000,
          effectiveDurationMs: 10000,
          sourceInfo: AudioFileInfo(
            path: '/music/song.flac',
            codec: 'flac',
            sampleRateHz: 48000,
            channels: 2,
            durationMs: 10000,
          ),
          loudnessReport: AbxLoudnessReport(applied: false),
        );

        // Loading PEQ preview cleanly unloads the active ABX player via coordinator.
        await peqPlayer.loadPreview(fakePreview, initialEqEnabled: true);
        expect(abxPlayer.currentState.isLoaded, isFalse);
        expect(peqPlayer.currentState.isLoaded, isTrue);
        expect(peqPlayer.currentState.eqEnabled, isTrue);

        await peqPlayer.setEqEnabled(false);
        await Future<void>.delayed(Duration.zero);
        expect(peqPlayer.currentState.eqEnabled, isFalse);

        await peqPlayer.setEqEnabled(true);
        await Future<void>.delayed(Duration.zero);
        expect(peqPlayer.currentState.eqEnabled, isTrue);

        // Loading ABX back cleanly unloads PEQ preview.
        await abxPlayer.loadPair(
          wavAPath: '/tmp/abx_a.wav',
          wavBPath: '/tmp/abx_b.wav',
          sampleRateHz: 48000,
          initialXSource: AbxSource.b,
        );
        expect(abxPlayer.currentState.isLoaded, isTrue);
        expect(peqPlayer.currentState.isLoaded, isFalse);
      },
    );

    test(
      'delegates play, pause, seek, and unload to underlying AbxAudioPlayer',
      () async {
        final fake = FakeAbxAudioPlayer();
        final peqPlayer = LockstepPeqPreviewPlayer(player: fake);
        addTearDown(peqPlayer.dispose);

        await peqPlayer.loadPreview(
          const PeqPreparedPreview(
            bypassWavPath: '/tmp/bypass.wav',
            eqWavPath: '/tmp/eq.wav',
            tempDirPath: '/tmp/audiophile_toolkit_peq_2',
            sampleRateHz: 48000,
            effectiveDurationMs: 12000,
            sourceInfo: AudioFileInfo(
              path: '/music/song.flac',
              codec: 'flac',
              sampleRateHz: 48000,
              channels: 2,
              durationMs: 12000,
            ),
            loudnessReport: AbxLoudnessReport(applied: false),
          ),
        );

        await peqPlayer.play();
        await peqPlayer.seek(const Duration(seconds: 4));
        await peqPlayer.pause();
        await peqPlayer.unload();

        expect(fake.playCount, 1);
        expect(fake.pauseCount, 1);
        expect(fake.seekPositions, [const Duration(seconds: 4)]);
        expect(fake.unloadCount, 1);
      },
    );
  });
}
