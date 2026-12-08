import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/gear_catalog_service.dart';
import '../../core/services/gear_locker_store.dart';
import '../../core/services/rig_pairing_advisor.dart';
import '../../core/services/rig_peq_suggester.dart';

final gearLockerStoreProvider = Provider<GearLockerStore>(
  (ref) => GearLockerStore(),
);

final gearCatalogServiceProvider = Provider<GearCatalogService>(
  (ref) => GearCatalogService(),
);

final rigPairingAdvisorProvider = Provider<RigPairingAdvisor>(
  (ref) => const RigPairingAdvisor(),
);

final rigPeqSuggesterProvider = Provider<RigPeqSuggester>(
  (ref) => const RigPeqSuggester(),
);
