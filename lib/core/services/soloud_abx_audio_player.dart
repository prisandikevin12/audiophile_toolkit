import 'dart:async';
import 'package:flutter_soloud/flutter_soloud.dart';
import '../models/abx_models.dart';
import 'abx_audio_player.dart';

/// Thin backend wrapper over [SoLoud] so [SoloudAbxAudioPlayer] stays
/// unit-testable without real WASAPI/audio hardware.
abstract class SoloudBackend {
  bool get isInitialized;
  Future<void> init({required int sampleRateHz});
  void deinit();
  Future<Object> loadFile(String path);
  Duration getLength(Object source);
  SoundHandle play(
    Object source, {
    required double volume,
    required bool looping,
    required bool paused,
  });
  SoundHandle createVoiceGroup();
  void addVoicesToGroup(
    SoundHandle groupHandle,
    List<SoundHandle> voiceHandles,
  );
  void destroyVoiceGroup(SoundHandle groupHandle);
  void setPause(SoundHandle handle, bool paused);
  void setVolume(SoundHandle handle, double volume);
  void fadeVolume(SoundHandle handle, double toVolume, Duration duration);
  void seek(SoundHandle handle, Duration position);
  Duration getPosition(SoundHandle handle);
  Future<void> stop(SoundHandle handle);
  Future<void> disposeSource(Object source);
}

class LiveSoloudBackend implements SoloudBackend {
  LiveSoloudBackend([SoLoud? instance]) : _override = instance;

  final SoLoud? _override;
  SoLoud get _soloud => _override ?? SoLoud.instance;

  @override
  bool get isInitialized => _soloud.isInitialized;

  @override
  Future<void> init({required int sampleRateHz}) => _soloud.init(
    sampleRate: sampleRateHz,
    channels: Channels.stereo,
    lowLatency: true,
  );

  @override
  void deinit() => _soloud.deinit();

  @override
  Future<Object> loadFile(String path) =>
      _soloud.loadFile(path, mode: LoadMode.memory);

  @override
  Duration getLength(Object source) => _soloud.getLength(source as AudioSource);

  @override
  SoundHandle play(
    Object source, {
    required double volume,
    required bool looping,
    required bool paused,
  }) => _soloud.play(
    source as AudioSource,
    volume: volume,
    looping: looping,
    paused: paused,
  );

  @override
  SoundHandle createVoiceGroup() => _soloud.createVoiceGroup();

  @override
  void addVoicesToGroup(
    SoundHandle groupHandle,
    List<SoundHandle> voiceHandles,
  ) => _soloud.addVoicesToGroup(groupHandle, voiceHandles);

  @override
  void destroyVoiceGroup(SoundHandle groupHandle) =>
      _soloud.destroyVoiceGroup(groupHandle);

  @override
  void setPause(SoundHandle handle, bool paused) =>
      _soloud.setPause(handle, paused);

  @override
  void setVolume(SoundHandle handle, double volume) =>
      _soloud.setVolume(handle, volume);

  @override
  void fadeVolume(SoundHandle handle, double toVolume, Duration duration) =>
      _soloud.fadeVolume(handle, toVolume, duration);

  @override
  void seek(SoundHandle handle, Duration position) =>
      _soloud.seek(handle, position);

  @override
  Duration getPosition(SoundHandle handle) => _soloud.getPosition(handle);

  @override
  Future<void> stop(SoundHandle handle) => _soloud.stop(handle);

  @override
  Future<void> disposeSource(Object source) =>
      _soloud.disposeSource(source as AudioSource);
}

/// Coordinates ownership of the process-global [SoLoud.instance] across
/// features (ABX Test and PEQ Preview) so loading in one cleanly unloads the other.
class SoloudSessionCoordinator {
  static final SoloudSessionCoordinator shared = SoloudSessionCoordinator();

  Object? _activeOwner;
  Future<void> Function()? _onRelease;

  Object? get activeOwner => _activeOwner;

  Future<void> acquire(Object owner, Future<void> Function() onRelease) async {
    final prevOwner = _activeOwner;
    final prevRelease = _onRelease;
    if (prevOwner != null &&
        !identical(prevOwner, owner) &&
        prevRelease != null) {
      _activeOwner = null;
      _onRelease = null;
      await prevRelease();
    }
    _activeOwner = owner;
    _onRelease = onRelease;
  }

  void release(Object owner) {
    if (identical(_activeOwner, owner)) {
      _activeOwner = null;
      _onRelease = null;
    }
  }
}

class SoloudAbxAudioPlayer implements AbxAudioPlayer {
  SoloudAbxAudioPlayer({
    SoloudBackend? backend,
    SoloudSessionCoordinator? coordinator,
    this.crossfadeDuration = const Duration(milliseconds: 6),
    this.positionPollInterval = const Duration(milliseconds: 100),
  }) : _backend = backend ?? LiveSoloudBackend(),
       _coordinator =
           coordinator ??
           (backend == null
               ? SoloudSessionCoordinator.shared
               : SoloudSessionCoordinator());

  final SoloudBackend _backend;
  final SoloudSessionCoordinator _coordinator;
  final Duration crossfadeDuration;
  final Duration positionPollInterval;
  final _stateController = StreamController<AbxPlaybackState>.broadcast();

  AbxPlaybackState _state = const AbxPlaybackState.idle();
  AbxSource _hiddenXSource = AbxSource.a;
  int? _initializedSampleRateHz;
  bool _initializedBySelf = false;
  Object? _sourceA;
  Object? _sourceB;
  SoundHandle? _handleA;
  SoundHandle? _handleB;
  SoundHandle? _voiceGroup;
  Timer? _positionTimer;
  bool _disposed = false;

  @override
  Stream<AbxPlaybackState> get stateStream => _stateController.stream;

  @override
  AbxPlaybackState get currentState => _state;

  void _emit(AbxPlaybackState next) {
    _state = next;
    if (!_disposed && !_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  @override
  Future<void> loadPair({
    required String wavAPath,
    required String wavBPath,
    required int sampleRateHz,
    required AbxSource initialXSource,
    bool loop = true,
  }) async {
    if (_disposed) {
      throw StateError('SoloudAbxAudioPlayer sudah di-dispose.');
    }

    await _coordinator.acquire(this, unload);
    await _unloadInternal(emitIdle: false);

    if (!_backend.isInitialized || _initializedSampleRateHz != sampleRateHz) {
      if (_backend.isInitialized) {
        _backend.deinit();
      }
      await _backend.init(sampleRateHz: sampleRateHz);
      _initializedSampleRateHz = sampleRateHz;
      _initializedBySelf = true;
    }

    Object? loadedA;
    Object? loadedB;
    try {
      loadedA = await _backend.loadFile(wavAPath);
      loadedB = await _backend.loadFile(wavBPath);

      final duration = _backend.getLength(loadedA);
      _sourceA = loadedA;
      _sourceB = loadedB;
      _hiddenXSource = initialXSource;

      // Default initial slot is A (1.0 / 0.0). Both voices start paused in lockstep.
      _handleA = _backend.play(
        loadedA,
        volume: 1.0,
        looping: loop,
        paused: true,
      );
      _handleB = _backend.play(
        loadedB,
        volume: 0.0,
        looping: loop,
        paused: true,
      );
      _voiceGroup = _backend.createVoiceGroup();
      _backend.addVoicesToGroup(_voiceGroup!, [_handleA!, _handleB!]);

      _emit(
        AbxPlaybackState(
          isLoaded: true,
          isPlaying: false,
          activeSlot: AbxSlot.a,
          position: Duration.zero,
          duration: duration,
        ),
      );
    } catch (_) {
      await _unloadInternal(emitIdle: false);
      if (_sourceA == null && loadedA != null) {
        await _backend.disposeSource(loadedA);
      }
      if (_sourceB == null && loadedB != null) {
        await _backend.disposeSource(loadedB);
      }
      rethrow;
    }
  }

  @override
  Future<void> setHiddenXSource(AbxSource source) async {
    if (_disposed) return;
    _hiddenXSource = source;
    if (_state.isLoaded && _state.activeSlot == AbxSlot.x) {
      _applyTargetSource(source);
    }
  }

  @override
  Future<void> switchSlot(AbxSlot slot) async {
    if (_disposed || !_state.isLoaded) return;
    final target = switch (slot) {
      AbxSlot.a => AbxSource.a,
      AbxSlot.b => AbxSource.b,
      AbxSlot.x => _hiddenXSource,
    };
    _applyTargetSource(target);
    _emit(_state.copyWith(activeSlot: slot));
  }

  void _applyTargetSource(AbxSource target) {
    final handleA = _handleA;
    final handleB = _handleB;
    if (handleA == null || handleB == null) return;

    final volA = target == AbxSource.a ? 1.0 : 0.0;
    final volB = target == AbxSource.b ? 1.0 : 0.0;
    if (_state.isPlaying) {
      _backend.fadeVolume(handleA, volA, crossfadeDuration);
      _backend.fadeVolume(handleB, volB, crossfadeDuration);
    } else {
      _backend.setVolume(handleA, volA);
      _backend.setVolume(handleB, volB);
    }
  }

  @override
  Future<void> play() async {
    if (_disposed || !_state.isLoaded || _state.isPlaying) return;
    final group = _voiceGroup;
    if (group == null) return;
    _backend.setPause(group, false);
    _startPositionPolling();
    _emit(_state.copyWith(isPlaying: true));
  }

  @override
  Future<void> pause() async {
    if (_disposed || !_state.isLoaded || !_state.isPlaying) return;
    _stopPositionPolling();
    final group = _voiceGroup;
    if (group != null) {
      _backend.setPause(group, true);
    }
    final pos = _readClampedPosition();
    _emit(_state.copyWith(isPlaying: false, position: pos));
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed || !_state.isLoaded) return;
    final handleA = _handleA;
    final handleB = _handleB;
    final group = _voiceGroup;
    if (handleA == null || handleB == null || group == null) return;

    final clamped = _clampDuration(position, _state.duration);
    final wasPlaying = _state.isPlaying;
    if (wasPlaying) {
      _backend.setPause(group, true);
    }
    _backend.seek(handleA, clamped);
    _backend.seek(handleB, clamped);
    if (wasPlaying) {
      _backend.setPause(group, false);
    }
    _emit(_state.copyWith(position: clamped));
  }

  @override
  Future<void> unload() async {
    if (_disposed) return;
    _coordinator.release(this);
    await _unloadInternal(emitIdle: true);
  }

  Future<void> _unloadInternal({required bool emitIdle}) async {
    _stopPositionPolling();

    final handleA = _handleA;
    final handleB = _handleB;
    final group = _voiceGroup;
    final sourceA = _sourceA;
    final sourceB = _sourceB;

    _handleA = null;
    _handleB = null;
    _voiceGroup = null;
    _sourceA = null;
    _sourceB = null;

    final hasResources =
        handleA != null ||
        handleB != null ||
        group != null ||
        sourceA != null ||
        sourceB != null;
    if (hasResources && _backend.isInitialized) {
      // Stop individual voices before destroying the group to avoid waiting on
      // voice-ended completers for the virtual group handle.
      if (handleA != null) {
        await _backend.stop(handleA);
      }
      if (handleB != null) {
        await _backend.stop(handleB);
      }
      if (group != null) {
        _backend.destroyVoiceGroup(group);
      }
      if (sourceA != null) {
        await _backend.disposeSource(sourceA);
      }
      if (sourceB != null) {
        await _backend.disposeSource(sourceB);
      }
    }

    if (emitIdle) {
      _emit(const AbxPlaybackState.idle());
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _coordinator.release(this);
    await _unloadInternal(emitIdle: false);
    if (_initializedBySelf && _backend.isInitialized) {
      _backend.deinit();
    }
    _initializedBySelf = false;
    _initializedSampleRateHz = null;
    await _stateController.close();
  }

  void _startPositionPolling() {
    _stopPositionPolling();
    _positionTimer = Timer.periodic(positionPollInterval, (_) {
      if (_disposed || !_state.isLoaded || !_state.isPlaying) return;
      final pos = _readClampedPosition();
      if (pos != _state.position) {
        _emit(_state.copyWith(position: pos));
      }
    });
  }

  void _stopPositionPolling() {
    _positionTimer?.cancel();
    _positionTimer = null;
  }

  Duration _readClampedPosition() {
    final handleA = _handleA;
    if (handleA == null || !_backend.isInitialized) return _state.position;
    final raw = _backend.getPosition(handleA);
    if (_state.duration > Duration.zero && raw > _state.duration) {
      final wrappedUs = raw.inMicroseconds % _state.duration.inMicroseconds;
      return Duration(microseconds: wrappedUs);
    }
    return _clampDuration(raw, _state.duration);
  }

  static Duration _clampDuration(Duration value, Duration maxDuration) {
    if (value < Duration.zero) return Duration.zero;
    if (maxDuration > Duration.zero && value > maxDuration) {
      return maxDuration;
    }
    return value;
  }
}
