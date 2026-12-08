import 'dart:io';
import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/peq_profile_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PeqProfileStore', () {
    test(
      'resolves %APPDATA%\\AudiophileToolkit\\peq_profiles.json on Windows',
      () {
        final winFile = PeqProfileStore.resolveDefaultStorageFile(
          environment: {'APPDATA': r'C:\Users\Test\AppData\Roaming'},
          isWindows: true,
        );
        expect(
          winFile.path,
          r'C:\Users\Test\AppData\Roaming\AudiophileToolkit\peq_profiles.json',
        );

        final fallbackWin = PeqProfileStore.resolveDefaultStorageFile(
          environment: {'USERPROFILE': r'C:\Users\Test'},
          isWindows: true,
        );
        expect(
          fallbackWin.path,
          r'C:\Users\Test\.audiophile_toolkit\peq_profiles.json',
        );
      },
    );

    test(
      'supports CRUD, v0.4 optional metadata, and atomic save without .tmp leftover',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'peq-store-crud-test-',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final storageFile = File('${tempDir.path}/nested/peq_profiles.json');
        final store = PeqProfileStore(storageFile: storageFile);

        final initial = await store.loadProfiles();
        expect(initial.profiles, isEmpty);
        expect(initial.recoveredFromCorruption, isFalse);

        final t0 = DateTime.utc(2026, 12, 8, 12, 0);
        final profile = PeqProfile(
          id: 'iem_blessing3',
          name: 'Blessing 3 Harman',
          preampDb: -4.2,
          bands: const [
            PeqBand(
              id: 'b1',
              type: PeqFilterType.lsc,
              frequencyHz: 105.0,
              gainDb: 4.2,
              q: 0.71,
            ),
          ],
          gearName: 'Moondrop Blessing 3',
          targetCurve: 'Harman IE 2019v2',
          source: 'AutoEQ',
          notes: 'Profil uji gear library',
          createdAt: t0,
          updatedAt: t0,
        );

        await store.upsertProfile(profile);
        expect(await File('${storageFile.path}.tmp').exists(), isFalse);

        final loaded = await store.loadProfiles();
        expect(loaded.profiles, [profile]);

        await store.duplicateProfile(
          'iem_blessing3',
          newId: 'iem_blessing3_copy',
          newName: 'Blessing 3 Custom',
          now: t0.add(const Duration(minutes: 5)),
        );
        final afterDup = await store.loadProfiles();
        expect(afterDup.profiles.length, 2);
        expect(afterDup.profiles[1].name, 'Blessing 3 Custom');
        expect(afterDup.profiles[1].gearName, 'Moondrop Blessing 3');

        await store.deleteProfile('iem_blessing3');
        final afterDel = await store.loadProfiles();
        expect(afterDel.profiles.length, 1);
        expect(afterDel.profiles.single.id, 'iem_blessing3_copy');
      },
    );

    test(
      'recovers safely from corrupted JSON by backing up to .corrupt',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'peq-store-corrupt-test-',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final storageFile = File('${tempDir.path}/peq_profiles.json');
        await storageFile.writeAsString('{corrupt-json!!!');

        final store = PeqProfileStore(storageFile: storageFile);
        final loaded = await store.loadProfiles();
        expect(loaded.profiles, isEmpty);
        expect(loaded.recoveredFromCorruption, isTrue);
        expect(loaded.warning, isNotNull);
        expect(await File('${storageFile.path}.corrupt').exists(), isTrue);
      },
    );
  });
}
