import 'dart:async';
import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/services/abx_audio_player.dart';

class FakeAbxLoadCall {
  const FakeAbxLoadCall({
    required this.wavAPath,
    required this.wavBPath,
    required this.sampleRateHz,
    required this.initialXSource,
    required this.loop,
  });

  final String wavAPath;
  final String wavBPath;
  final int sampleRateHz;
  final AbxSource initialXSource;
  final bool loop;
}

class FakeAbxAudioPlayer implements AbxAudioPlayer {
  FakeAbxAudioPlayer({this.pairDuration = const Duration(seconds: 12)});

  final Duration pairDuration;
  final _stateController = StreamController<AbxPlaybackState>.broadcast();

  AbxPlaybackState _state = const AbxPlaybackState.idle();
  bool isDisposed = false;
  int playCount = 0;
  int pauseCount = 0;
  int unloadCount = 0;
  final List<FakeAbxLoadCall> loadPairCalls = [];
  final List<AbxSlot> switchedSlots = [];
  final List<Duration> seekPositions = [];
  final List<AbxSource> setHiddenXSourceCalls = [];

  @override
  Stream<AbxPlaybackState> get stateStream => _stateController.stream;

  @override
  AbxPlaybackState get currentState => _state;

  void _emit(AbxPlaybackState next) {
    _state = next;
    if (!isDisposed && !_stateController.isClosed) {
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
    if (isDisposed) {
      throw StateError('FakeAbxAudioPlayer sudah di-dispose.');
    }
    loadPairCalls.add(
      FakeAbxLoadCall(
        wavAPath: wavAPath,
        wavBPath: wavBPath,
        sampleRateHz: sampleRateHz,
        initialXSource: initialXSource,
        loop: loop,
      ),
    );
    _emit(
      AbxPlaybackState(
        isLoaded: true,
        isPlaying: false,
        activeSlot: AbxSlot.a,
        position: Duration.zero,
        duration: pairDuration,
      ),
    );
  }

  @override
  Future<void> setHiddenXSource(AbxSource source) async {
    if (isDisposed) return;
    setHiddenXSourceCalls.add(source);
  }

  @override
  Future<void> switchSlot(AbxSlot slot) async {
    if (isDisposed || !_state.isLoaded) return;
    switchedSlots.add(slot);
    _emit(_state.copyWith(activeSlot: slot));
  }

  @override
  Future<void> play() async {
    if (isDisposed || !_state.isLoaded || _state.isPlaying) return;
    playCount++;
    _emit(_state.copyWith(isPlaying: true));
  }

  @override
  Future<void> pause() async {
    if (isDisposed || !_state.isLoaded || !_state.isPlaying) return;
    pauseCount++;
    _emit(_state.copyWith(isPlaying: false));
  }

  @override
  Future<void> seek(Duration position) async {
    if (isDisposed || !_state.isLoaded) return;
    final clamped = position < Duration.zero
        ? Duration.zero
        : (position > _state.duration ? _state.duration : position);
    seekPositions.add(clamped);
    _emit(_state.copyWith(position: clamped));
  }

  void simulatePosition(Duration position) {
    if (isDisposed || !_state.isLoaded) return;
    final clamped = position < Duration.zero
        ? Duration.zero
        : (position > _state.duration ? _state.duration : position);
    _emit(_state.copyWith(position: clamped));
  }

  @override
  Future<void> unload() async {
    if (isDisposed) return;
    unloadCount++;
    _emit(const AbxPlaybackState.idle());
  }

  @override
  Future<void> dispose() async {
    if (isDisposed) return;
    isDisposed = true;
    await _stateController.close();
  }
}
