import 'dart:async';
import 'dart:math';
import '../models/abx_models.dart';
import 'abx_statistics.dart';

class AbxSessionController {
  AbxSessionController({Random? random, DateTime Function()? clock})
    : _random = random ?? Random.secure(),
      _clock = clock ?? DateTime.now;

  final Random _random;
  final DateTime Function() _clock;
  final _stateController = StreamController<AbxPublicSessionState>.broadcast();

  AbxPublicSessionState _state = const AbxPublicSessionState.initial();
  AbxPreparedPair? _preparedPair;
  List<AbxSource> _hiddenTargets = const [];
  final List<AbxTrial> _trials = [];

  Stream<AbxPublicSessionState> get stateStream => _stateController.stream;
  AbxPublicSessionState get state => _state;

  void _emit(AbxPublicSessionState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  void markPreparing() {
    _clearInternal();
    _emit(
      const AbxPublicSessionState(
        status: AbxSessionStatus.preparing,
        currentRound: 0,
        totalRounds: 0,
        hasPlayedXInCurrentRound: false,
        completedRoundsCount: 0,
        result: null,
      ),
    );
  }

  /// Starts a blind ABX session and returns the hidden X source for Round 1
  /// so the caller can route it directly to [AbxAudioPlayer].
  AbxSource startSession({
    required AbxPreparedPair preparedPair,
    required int trialCount,
  }) {
    if (trialCount <= 0) {
      throw ArgumentError.value(
        trialCount,
        'trialCount',
        'Jumlah ronde harus > 0.',
      );
    }

    _preparedPair = preparedPair;
    _trials.clear();
    _hiddenTargets = List<AbxSource>.generate(
      trialCount,
      (_) => _random.nextBool() ? AbxSource.a : AbxSource.b,
      growable: false,
    );

    _emit(
      AbxPublicSessionState(
        status: AbxSessionStatus.active,
        currentRound: 1,
        totalRounds: trialCount,
        hasPlayedXInCurrentRound: false,
        completedRoundsCount: 0,
        result: null,
      ),
    );

    return _hiddenTargets.first;
  }

  /// Records that the listener heard [slot] in the current active round.
  void recordSlotPlayed(AbxSlot slot) {
    if (_state.status != AbxSessionStatus.active) return;
    if (slot == AbxSlot.x && !_state.hasPlayedXInCurrentRound) {
      _emit(
        AbxPublicSessionState(
          status: _state.status,
          currentRound: _state.currentRound,
          totalRounds: _state.totalRounds,
          hasPlayedXInCurrentRound: true,
          completedRoundsCount: _state.completedRoundsCount,
          result: null,
        ),
      );
    }
  }

  /// Submits a guess for the active round.
  /// Returns the hidden X source for the next round, or null once finished.
  AbxSource? submitGuess(AbxSource guess) {
    if (_state.status != AbxSessionStatus.active) {
      throw StateError('Sesi ABX tidak sedang aktif.');
    }
    if (!_state.hasPlayedXInCurrentRound) {
      throw StateError(
        'Putar X minimal sekali sebelum menebak pada ronde ini.',
      );
    }

    final roundIndex = _state.currentRound - 1;
    _trials.add(
      AbxTrial(
        roundNumber: _state.currentRound,
        actualX: _hiddenTargets[roundIndex],
        guess: guess,
        playedX: true,
      ),
    );

    if (_state.currentRound < _state.totalRounds) {
      final nextRound = _state.currentRound + 1;
      _emit(
        AbxPublicSessionState(
          status: AbxSessionStatus.active,
          currentRound: nextRound,
          totalRounds: _state.totalRounds,
          hasPlayedXInCurrentRound: false,
          completedRoundsCount: _trials.length,
          result: null,
        ),
      );
      return _hiddenTargets[nextRound - 1];
    }

    final correctCount = _trials.where((t) => t.isCorrect).length;
    final pValue = AbxStatistics.binomialPValue(
      correctCount,
      _state.totalRounds,
    );
    final interpretation = AbxStatistics.interpret(pValue);
    final result = AbxResult(
      trials: List<AbxTrial>.unmodifiable(_trials),
      correctCount: correctCount,
      totalCount: _state.totalRounds,
      pValue: pValue,
      interpretation: interpretation,
      revealedInfo: _preparedPair!.revealedInfo,
      completedAt: _clock(),
    );

    _emit(
      AbxPublicSessionState(
        status: AbxSessionStatus.finished,
        currentRound: 0,
        totalRounds: _state.totalRounds,
        hasPlayedXInCurrentRound: false,
        completedRoundsCount: _trials.length,
        result: result,
      ),
    );
    return null;
  }

  /// Aborts the current session and discards partial scores/p-values.
  void abort() {
    _clearInternal();
    _emit(
      const AbxPublicSessionState(
        status: AbxSessionStatus.aborted,
        currentRound: 0,
        totalRounds: 0,
        hasPlayedXInCurrentRound: false,
        completedRoundsCount: 0,
        result: null,
      ),
    );
  }

  void resetToSetup() {
    _clearInternal();
    _emit(const AbxPublicSessionState.initial());
  }

  void _clearInternal() {
    _preparedPair = null;
    _hiddenTargets = const [];
    _trials.clear();
  }

  Future<void> dispose() => _stateController.close();
}
