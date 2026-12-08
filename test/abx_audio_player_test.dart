import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/services/abx_audio_player.dart';
import 'package:audiophile_toolkit/core/services/soloud_abx_audio_player.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fake_abx_audio_player.dart';

class _FadeCall {
  const _FadeCall(this.handle, this.toVolume, this.duration);

  final SoundHandle handle;
  final double toVolume;
  final Duration duration;
}

class _SeekCall {
  const _SeekCall(this.handle, this.position);

  final SoundHandle handle;
  final Duration position;
}

class _RecordingSoloudBackend implements SoloudBackend {
  final Duration trackLength = const Duration(seconds: 12);
  bool _initialized = false;
  int _nextId = 1;

  final List<int> initSampleRates = [];
  int deinitCount = 0;
  final List<String> loadedPaths = [];
  final List<Object> disposedSources = [];
  final List<SoundHandle> stoppedHandles = [];
  final List<SoundHandle> destroyedGroups = [];
  final List<(SoundHandle handle, bool paused)> pauseCalls = [];
  final List<(SoundHandle handle, double volume)> setVolumeCalls = [];
  final List<_FadeCall> fadeVolumeCalls = [];
  final List<_SeekCall> seekCalls = [];
  final Map<SoundHandle, Duration> handlePositions = {};
  final List<({Object source, double volume, bool looping, bool paused})>
  playCalls = [];
  final List<(SoundHandle group, List<SoundHandle> voices)> addToGroupCalls =
      [];

  @override
  bool get isInitialized => _initialized;

  @override
  Future<void> init({required int sampleRateHz}) async {
    _initialized = true;
    initSampleRates.add(sampleRateHz);
  }

  @override
  void deinit() {
    _initialized = false;
    deinitCount++;
  }

  @override
  Future<Object> loadFile(String path) async {
    loadedPaths.add(path);
    return 'src_${_nextId++}_$path';
  }

  @override
  Duration getLength(Object source) => trackLength;

  @override
  SoundHandle play(
    Object source, {
    required double volume,
    required bool looping,
    required bool paused,
  }) {
    final handle = SoundHandle(_nextId++);
    playCalls.add((
      source: source,
      volume: volume,
      looping: looping,
      paused: paused,
    ));
    handlePositions[handle] = Duration.zero;
    return handle;
  }

  @override
  SoundHandle createVoiceGroup() => SoundHandle(_nextId++);

  @override
  void addVoicesToGroup(
    SoundHandle groupHandle,
    List<SoundHandle> voiceHandles,
  ) {
    addToGroupCalls.add((groupHandle, List.of(voiceHandles)));
  }

  @override
  void destroyVoiceGroup(SoundHandle groupHandle) {
    destroyedGroups.add(groupHandle);
  }

  @override
  void setPause(SoundHandle handle, bool paused) {
    pauseCalls.add((handle, paused));
  }

  @override
  void setVolume(SoundHandle handle, double volume) {
    setVolumeCalls.add((handle, volume));
  }

  @override
  void fadeVolume(SoundHandle handle, double toVolume, Duration duration) {
    fadeVolumeCalls.add(_FadeCall(handle, toVolume, duration));
  }

  @override
  void seek(SoundHandle handle, Duration position) {
    seekCalls.add(_SeekCall(handle, position));
    handlePositions[handle] = position;
  }

  @override
  Duration getPosition(SoundHandle handle) =>
      handlePositions[handle] ?? Duration.zero;

  @override
  Future<void> stop(SoundHandle handle) async {
    stoppedHandles.add(handle);
  }

  @override
  Future<void> disposeSource(Object source) async {
    disposedSources.add(source);
  }
}

void _runPlayerContractTests(
  String label,
  AbxAudioPlayer Function() createPlayer,
) {
  group('AbxAudioPlayer contract ($label)', () {
    test('handles calls before loadPair and after dispose safely', () async {
      final player = createPlayer();
      expect(player.currentState.isLoaded, isFalse);

      // Safe no-ops before loadPair.
      await player.play();
      await player.pause();
      await player.seek(const Duration(seconds: 3));
      await player.switchSlot(AbxSlot.x);
      await player.setHiddenXSource(AbxSource.b);
      await player.unload();
      expect(player.currentState.isLoaded, isFalse);

      await player.dispose();
      await player.dispose(); // idempotent

      // Safe no-ops after dispose, while loadPair throws StateError.
      await player.play();
      await player.pause();
      await player.seek(const Duration(seconds: 2));
      await player.switchSlot(AbxSlot.b);
      await expectLater(
        player.loadPair(
          wavAPath: '/tmp/a.wav',
          wavBPath: '/tmp/b.wav',
          sampleRateHz: 48000,
          initialXSource: AbxSource.a,
        ),
        throwsStateError,
      );
    });

    test(
      'loads pair, switches slots, seeks with clamping, and unloads',
      () async {
        final player = createPlayer();
        addTearDown(player.dispose);

        final states = <AbxPlaybackState>[];
        final sub = player.stateStream.listen(states.add);
        addTearDown(sub.cancel);

        await player.loadPair(
          wavAPath: '/tmp/a.wav',
          wavBPath: '/tmp/b.wav',
          sampleRateHz: 48000,
          initialXSource: AbxSource.b,
        );

        expect(player.currentState.isLoaded, isTrue);
        expect(player.currentState.isPlaying, isFalse);
        expect(player.currentState.activeSlot, AbxSlot.a);
        expect(player.currentState.duration, const Duration(seconds: 12));

        await player.play();
        expect(player.currentState.isPlaying, isTrue);

        await player.switchSlot(AbxSlot.x);
        expect(player.currentState.activeSlot, AbxSlot.x);

        await player.switchSlot(AbxSlot.b);
        expect(player.currentState.activeSlot, AbxSlot.b);

        await player.seek(const Duration(seconds: 30));
        expect(player.currentState.position, const Duration(seconds: 12));

        await player.seek(const Duration(seconds: -5));
        expect(player.currentState.position, Duration.zero);

        await player.pause();
        expect(player.currentState.isPlaying, isFalse);

        await player.unload();
        expect(player.currentState.isLoaded, isFalse);
        expect(states, isNotEmpty);
      },
    );
  });
}

void main() {
  _runPlayerContractTests('FakeAbxAudioPlayer', () => FakeAbxAudioPlayer());
  _runPlayerContractTests(
    'SoloudAbxAudioPlayer',
    () => SoloudAbxAudioPlayer(backend: _RecordingSoloudBackend()),
  );

  group('SoloudAbxAudioPlayer lockstep & crossfade behavior', () {
    test('uses single VoiceGroup, synchronized seek, and 6ms fadeVolume', () async {
      final backend = _RecordingSoloudBackend();
      final player = SoloudAbxAudioPlayer(
        backend: backend,
        crossfadeDuration: const Duration(milliseconds: 6),
        positionPollInterval: const Duration(milliseconds: 20),
      );
      addTearDown(player.dispose);

      await player.loadPair(
        wavAPath: '/tmp/a_48.wav',
        wavBPath: '/tmp/b_48.wav',
        sampleRateHz: 48000,
        initialXSource: AbxSource.b,
        loop: true,
      );

      expect(backend.initSampleRates, [48000]);
      expect(backend.playCalls.length, 2);
      expect(backend.playCalls[0].volume, 1.0);
      expect(backend.playCalls[0].paused, isTrue);
      expect(backend.playCalls[0].looping, isTrue);
      expect(backend.playCalls[1].volume, 0.0);
      expect(backend.playCalls[1].paused, isTrue);
      expect(backend.playCalls[1].looping, isTrue);
      expect(backend.addToGroupCalls.length, 1);

      final group = backend.addToGroupCalls.single.$1;
      final handleA = backend.addToGroupCalls.single.$2[0];
      final handleB = backend.addToGroupCalls.single.$2[1];

      // Switching while paused uses immediate setVolume.
      await player.switchSlot(AbxSlot.b);
      expect(backend.setVolumeCalls, [(handleA, 0.0), (handleB, 1.0)]);

      // Play unpauses the entire VoiceGroup atomically.
      await player.play();
      expect(backend.pauseCalls.last, (group, false));

      // Switching while playing uses smooth 6ms fadeVolume crossfade.
      backend.fadeVolumeCalls.clear();
      await player.switchSlot(AbxSlot.x); // X -> B
      expect(backend.fadeVolumeCalls.length, 2);
      expect(backend.fadeVolumeCalls[0].handle, handleA);
      expect(backend.fadeVolumeCalls[0].toVolume, 0.0);
      expect(
        backend.fadeVolumeCalls[0].duration,
        const Duration(milliseconds: 6),
      );
      expect(backend.fadeVolumeCalls[1].handle, handleB);
      expect(backend.fadeVolumeCalls[1].toVolume, 1.0);

      // Reassigning hidden X while currently on X updates routing smoothly.
      backend.fadeVolumeCalls.clear();
      await player.setHiddenXSource(AbxSource.a);
      expect(backend.fadeVolumeCalls.length, 2);
      expect(backend.fadeVolumeCalls[0].handle, handleA);
      expect(backend.fadeVolumeCalls[0].toVolume, 1.0);
      expect(backend.fadeVolumeCalls[1].handle, handleB);
      expect(backend.fadeVolumeCalls[1].toVolume, 0.0);

      // Seek while playing pauses group, seeks both handles, and resumes group.
      backend.pauseCalls.clear();
      backend.seekCalls.clear();
      await player.seek(const Duration(seconds: 5));
      expect(backend.pauseCalls, [(group, true), (group, false)]);
      expect(backend.seekCalls.length, 2);
      expect(backend.seekCalls[0].handle, handleA);
      expect(backend.seekCalls[0].position, const Duration(seconds: 5));
      expect(backend.seekCalls[1].handle, handleB);
      expect(backend.seekCalls[1].position, const Duration(seconds: 5));

      // Reload at different sample rate cleans up old handles/group/sources and reinits.
      await player.loadPair(
        wavAPath: '/tmp/a_96.wav',
        wavBPath: '/tmp/b_96.wav',
        sampleRateHz: 96000,
        initialXSource: AbxSource.a,
      );
      expect(backend.stoppedHandles, [handleA, handleB]);
      expect(backend.destroyedGroups, [group]);
      expect(backend.disposedSources.length, 2);
      expect(backend.deinitCount, 1);
      expect(backend.initSampleRates, [48000, 96000]);

      await player.dispose();
      expect(backend.deinitCount, 2);
    });
  });
}
