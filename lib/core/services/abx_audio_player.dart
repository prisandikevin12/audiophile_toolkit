import '../models/abx_models.dart';

/// Public playback telemetry exposed to the UI.
/// Intentionally omits any reference to [AbxSource] or source paths so X stays blind.
class AbxPlaybackState {
  const AbxPlaybackState({
    required this.isLoaded,
    required this.isPlaying,
    required this.activeSlot,
    required this.position,
    required this.duration,
  });

  const AbxPlaybackState.idle()
      : isLoaded = false,
        isPlaying = false,
        activeSlot = AbxSlot.a,
        position = Duration.zero,
        duration = Duration.zero;

  final bool isLoaded;
  final bool isPlaying;
  final AbxSlot activeSlot;
  final Duration position;
  final Duration duration;

  AbxPlaybackState copyWith({
    bool? isLoaded,
    bool? isPlaying,
    AbxSlot? activeSlot,
    Duration? position,
    Duration? duration,
  }) {
    return AbxPlaybackState(
      isLoaded: isLoaded ?? this.isLoaded,
      isPlaying: isPlaying ?? this.isPlaying,
      activeSlot: activeSlot ?? this.activeSlot,
      position: position ?? this.position,
      duration: duration ?? this.duration,
    );
  }
}

/// Abstract audio engine for synchronized ABX playback.
abstract class AbxAudioPlayer {
  Stream<AbxPlaybackState> get stateStream;
  AbxPlaybackState get currentState;

  /// Loads a synchronized pair of prepared PCM WAV files.
  Future<void> loadPair({
    required String wavAPath,
    required String wavBPath,
    required int sampleRateHz,
    required AbxSource initialXSource,
    bool loop = true,
  });

  /// Updates which underlying source (A or B) backs slot X for the active round.
  Future<void> setHiddenXSource(AbxSource source);

  /// Switches listening focus cleanly among A, B, and X at the current timestamp.
  Future<void> switchSlot(AbxSlot slot);

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> unload();
  Future<void> dispose();
}
