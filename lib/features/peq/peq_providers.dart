import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/peq_models.dart';
import '../../core/services/peq_preview_service.dart';
import '../../core/services/peq_profile_store.dart';
import '../abx/abx_providers.dart';

final peqProfileStoreProvider = Provider<PeqProfileStore>(
  (ref) => PeqProfileStore(),
);

final peqPreviewServiceProvider = Provider<PeqPreviewService>(
  (ref) => PeqPreviewService(engine: ref.watch(audioEngineProvider)),
);

final peqPreviewPlayerProvider = Provider<PeqPreviewPlayer>((ref) {
  final player = LockstepPeqPreviewPlayer();
  ref.onDispose(() {
    unawaited(player.dispose());
  });
  return player;
});

class PeqHandoffRequest {
  const PeqHandoffRequest.openExisting(this.profileId) : newProfile = null;
  const PeqHandoffRequest.upsertAndOpen(this.newProfile) : profileId = null;

  final String? profileId;
  final PeqProfile? newProfile;
}

final activeBakePeqProfileProvider = StateProvider<PeqProfile?>((ref) => null);

final pendingPeqHandoffProvider = StateProvider<PeqHandoffRequest?>(
  (ref) => null,
);
