import 'dart:math';
import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/abx_session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

AbxPreparedPair _dummyPreparedPair() {
  return const AbxPreparedPair(
    wavAPath: '/tmp/audiophile_toolkit_abx_1/a_prepared.wav',
    wavBPath: '/tmp/audiophile_toolkit_abx_1/b_prepared.wav',
    tempDirPath: '/tmp/audiophile_toolkit_abx_1',
    sampleRateHz: 48000,
    effectiveDurationMs: 10000,
    revealedInfo: AbxRevealedPairInfo(
      trackA: AudioFileInfo(
        path: '/music/secret_lossless.flac',
        codec: 'flac',
        sampleRateHz: 48000,
        bitDepth: 24,
        channels: 2,
        durationMs: 10000,
      ),
      trackB: AudioFileInfo(
        path: '/music/secret_lossy.mp3',
        codec: 'mp3',
        sampleRateHz: 48000,
        bitrateBps: 128000,
        channels: 2,
        durationMs: 10000,
      ),
      mode: AbxSetupMode.twoFiles,
      loudnessReport: AbxLoudnessReport(applied: true, initialDeltaLu: 0.4),
      targetSampleRateHz: 48000,
      effectiveDurationMs: 10000,
    ),
  );
}

void main() {
  test(
    'enforces play-X-first guard, hides result while active, and reveals on finish',
    () async {
      final seedRng = Random(42);
      final expectedRng = Random(42);
      final expectedTargets = List<AbxSource>.generate(
        10,
        (_) => expectedRng.nextBool() ? AbxSource.a : AbxSource.b,
      );

      final controller = AbxSessionController(
        random: seedRng,
        clock: () => DateTime(2026, 12, 8, 12, 0),
      );
      addTearDown(controller.dispose);

      expect(controller.state.status, AbxSessionStatus.setup);
      expect(controller.state.result, isNull);

      controller.markPreparing();
      expect(controller.state.status, AbxSessionStatus.preparing);
      expect(controller.state.result, isNull);

      final firstTarget = controller.startSession(
        preparedPair: _dummyPreparedPair(),
        trialCount: 10,
      );
      expect(firstTarget, expectedTargets[0]);
      expect(controller.state.status, AbxSessionStatus.active);
      expect(controller.state.currentRound, 1);
      expect(controller.state.totalRounds, 10);
      expect(controller.state.hasPlayedXInCurrentRound, isFalse);
      expect(controller.state.canSubmitGuess, isFalse);
      expect(controller.state.result, isNull);

      // Playing A or B must NOT unlock guessing.
      controller.recordSlotPlayed(AbxSlot.a);
      controller.recordSlotPlayed(AbxSlot.b);
      expect(controller.state.canSubmitGuess, isFalse);
      expect(() => controller.submitGuess(AbxSource.a), throwsStateError);

      for (var i = 0; i < 10; i++) {
        expect(controller.state.currentRound, i + 1);
        expect(controller.state.hasPlayedXInCurrentRound, isFalse);
        expect(controller.state.result, isNull);

        controller.recordSlotPlayed(AbxSlot.x);
        expect(controller.state.hasPlayedXInCurrentRound, isTrue);
        expect(controller.state.canSubmitGuess, isTrue);

        final nextTarget = controller.submitGuess(expectedTargets[i]);
        if (i < 9) {
          expect(nextTarget, expectedTargets[i + 1]);
          expect(controller.state.status, AbxSessionStatus.active);
          expect(controller.state.result, isNull);
        } else {
          expect(nextTarget, isNull);
          expect(controller.state.status, AbxSessionStatus.finished);
        }
      }

      final result = controller.state.result;
      expect(result, isNotNull);
      expect(result!.correctCount, 10);
      expect(result.totalCount, 10);
      expect(result.pValue, closeTo(1 / 1024, 1e-12));
      expect(result.trials.length, 10);
      expect(result.revealedInfo.trackA.path, '/music/secret_lossless.flac');
      expect(result.revealedInfo.trackB.path, '/music/secret_lossy.mp3');
    },
  );

  test('aborting mid-session discards partial score and p-value', () async {
    final controller = AbxSessionController(random: Random(7));
    addTearDown(controller.dispose);

    controller.startSession(preparedPair: _dummyPreparedPair(), trialCount: 16);

    for (var i = 0; i < 3; i++) {
      controller.recordSlotPlayed(AbxSlot.x);
      controller.submitGuess(AbxSource.a);
    }
    expect(controller.state.completedRoundsCount, 3);
    expect(controller.state.result, isNull);

    controller.abort();
    expect(controller.state.status, AbxSessionStatus.aborted);
    expect(controller.state.completedRoundsCount, 0);
    expect(controller.state.currentRound, 0);
    expect(controller.state.result, isNull);
    expect(() => controller.submitGuess(AbxSource.a), throwsStateError);

    controller.resetToSetup();
    expect(controller.state.status, AbxSessionStatus.setup);
    expect(controller.state.result, isNull);
  });

  test(
    'default constructor uses Random.secure() and rejects non-positive rounds',
    () async {
      final controller = AbxSessionController();
      addTearDown(controller.dispose);

      expect(
        () => controller.startSession(
          preparedPair: _dummyPreparedPair(),
          trialCount: 0,
        ),
        throwsArgumentError,
      );
      final target = controller.startSession(
        preparedPair: _dummyPreparedPair(),
        trialCount: 16,
      );
      expect(target == AbxSource.a || target == AbxSource.b, isTrue);
    },
  );
}
