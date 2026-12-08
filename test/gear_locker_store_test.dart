import 'dart:io';
import 'package:audiophile_toolkit/core/models/gear_models.dart';
import 'package:audiophile_toolkit/core/services/gear_locker_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('gear_locker_store_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('resolves platform-appropriate default storage file paths', () {
    final winFile = GearLockerStore.resolveDefaultStorageFile(
      isWindows: true,
      environment: const {'APPDATA': r'C:\Users\Tester\AppData\Roaming'},
    );
    expect(
      winFile.path,
      p.join(
        r'C:\Users\Tester\AppData\Roaming',
        'AudiophileToolkit',
        'gear_locker.json',
      ),
    );

    final linuxFile = GearLockerStore.resolveDefaultStorageFile(
      isWindows: false,
      environment: const {'XDG_CONFIG_HOME': '/home/tester/.config'},
    );
    expect(
      linuxFile.path,
      p.join('/home/tester/.config', 'audiophile_toolkit', 'gear_locker.json'),
    );
  });

  test(
    'performs atomic CRUD, catalog duplication, and delete for items & rigs',
    () async {
      final file = File(p.join(tempDir.path, 'gear_locker.json'));
      final store = GearLockerStore(storageFile: file);

      final initial = await store.load();
      expect(initial.data.customItems, isEmpty);
      expect(initial.data.savedRigs, isEmpty);

      const customIem = GearItem(
        id: 'custom_iem_1',
        category: GearCategory.transducer,
        brand: 'CustomAudio',
        model: 'OneDD',
        archetype: GearArchetype.singleDdIem,
        isCustom: true,
      );
      await store.upsertCustomItem(customIem);

      const catalogDac = GearItem(
        id: 'cat_dac_1',
        category: GearCategory.dacAmp,
        brand: 'CatBrand',
        model: 'Dongle 1',
        specSource: 'Spec',
        dacAmpSpecs: DacAmpSpecs(
          formFactor: DacAmpFormFactor.dongle,
          outputs: [
            DacOutputSpec(
              termination: SourceTermination.se35,
              outputImpedanceOhm: 0.5,
              maxVoltageVrms: 2.0,
            ),
          ],
        ),
      );
      await store.duplicateCatalogItem(catalogDac, newId: 'dup_dac_1');

      final rig = RigSetup(
        id: 'rig_work',
        name: 'Setup Kerja',
        dacAmpId: 'dup_dac_1',
        transducerId: 'custom_iem_1',
        soundPreference: SoundPreference.vocalForward,
        targetPeakSplDb: 110.0,
        createdAt: DateTime.utc(2026, 12, 8),
        updatedAt: DateTime.utc(2026, 12, 8),
      );
      await store.upsertRig(rig);

      final reloaded = await store.load();
      expect(reloaded.recoveredFromCorruption, isFalse);
      expect(reloaded.data.customItems.length, 2);
      expect(
        reloaded.data.customItems
            .firstWhere((i) => i.id == 'dup_dac_1')
            .catalogOriginId,
        'cat_dac_1',
      );
      expect(reloaded.data.savedRigs.single.name, 'Setup Kerja');
      expect(
        reloaded.data.savedRigs.single.soundPreference,
        SoundPreference.vocalForward,
      );

      await store.deleteCustomItem('dup_dac_1');
      await store.deleteRig('rig_work');
      final afterDelete = await store.load();
      expect(afterDelete.data.customItems.length, 1);
      expect(afterDelete.data.savedRigs, isEmpty);
    },
  );

  test(
    'recovers safely from corrupted JSON by backing up to .corrupt',
    () async {
      final file = File(p.join(tempDir.path, 'gear_locker.json'));
      await file.writeAsString('{corrupted json!!!');
      final store = GearLockerStore(storageFile: file);

      final loaded = await store.load();
      expect(loaded.recoveredFromCorruption, isTrue);
      expect(loaded.warning, contains('.corrupt'));
      expect(loaded.data.customItems, isEmpty);
      expect(await File('${file.path}.corrupt').exists(), isTrue);
    },
  );

  test(
    'exports and imports offline JSON pack cleanly with duplicate handling & partial warning',
    () async {
      final file = File(p.join(tempDir.path, 'gear_locker.json'));
      final store = GearLockerStore(storageFile: file);

      const existingItem = GearItem(
        id: 'item_shared',
        category: GearCategory.eartipFilter,
        brand: 'SpinFit',
        model: 'CP100',
        isCustom: true,
        eartipFilterSpecs: EartipFilterSpecs(
          kind: EartipFilterKind.eartip,
          boreProfile: EartipBoreProfile.narrow,
          acousticTendency: AcousticTendency.bassFocus,
        ),
      );
      await store.upsertCustomItem(existingItem);

      final exportedJson = store.exportPackJson(
        customItems: const [
          existingItem,
          GearItem(
            id: 'item_new',
            category: GearCategory.cable,
            brand: 'Tripowin',
            model: 'Zonie 4.4',
            cableSpecs: CableSpecs(
              transducerConnector: TransducerConnector.twoPin078,
              sourcePlug: SourceTermination.bal44,
              isBalanced: true,
            ),
          ),
        ],
        savedRigs: [
          RigSetup(
            id: 'rig_import_1',
            name: 'Setup Malam',
            cableId: 'item_new',
            eartipFilterId: 'item_shared',
            createdAt: DateTime.utc(2026, 12, 8),
            updatedAt: DateTime.utc(2026, 12, 8),
          ),
        ],
      );

      final resultSkip = await store.importPackJson(
        exportedJson,
        keepDuplicatesAsCopy: false,
      );
      expect(resultSkip.addedItems, 1);
      expect(resultSkip.skippedItems, 1);
      expect(resultSkip.addedRigs, 1);
      expect(resultSkip.mergedData.customItems.length, 2);

      final resultCopy = await store.importPackJson(
        exportedJson,
        keepDuplicatesAsCopy: true,
      );
      expect(resultCopy.addedItems, 2);
      expect(resultCopy.addedRigs, 1);
      expect(resultCopy.mergedData.customItems.length, 4);
      expect(resultCopy.mergedData.savedRigs.length, 2);
    },
  );
}
