import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/abx_audio_player.dart';
import '../../core/services/abx_prep_service.dart';
import '../../core/services/abx_session_controller.dart';
import '../../core/services/audio_engine_service.dart';
import '../../core/services/desktop_audio_engine_service.dart';
import '../../core/services/output_file_service.dart';
import '../../core/services/soloud_abx_audio_player.dart';

final audioEngineProvider = Provider<AudioEngineService>(
  (ref) => DesktopAudioEngineService(),
);

final outputFileServiceProvider = Provider<OutputFileService>(
  (ref) => const OutputFileService(),
);

final abxAudioPlayerProvider = Provider<AbxAudioPlayer>((ref) {
  final player = SoloudAbxAudioPlayer();
  ref.onDispose(() {
    unawaited(player.dispose());
  });
  return player;
});

final abxPrepServiceProvider = Provider<AbxPrepService>(
  (ref) => AbxPrepService(
    engine: ref.watch(audioEngineProvider),
    outputFiles: ref.watch(outputFileServiceProvider),
  ),
);

final abxSessionControllerProvider = Provider<AbxSessionController>((ref) {
  final controller = AbxSessionController();
  ref.onDispose(() {
    unawaited(controller.dispose());
  });
  return controller;
});
