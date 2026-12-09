import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/core/models/gear_models.dart';
import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/gear_catalog_service.dart';
import 'package:audiophile_toolkit/core/services/gear_locker_store.dart';
import 'package:audiophile_toolkit/core/services/output_file_service.dart';
import 'package:audiophile_toolkit/core/services/peq_profile_store.dart';
import 'package:audiophile_toolkit/features/abx/abx_providers.dart';
import 'package:audiophile_toolkit/features/peq/peq_providers.dart';
import 'package:audiophile_toolkit/features/rig/rig_providers.dart';
import 'package:audiophile_toolkit/features/rig/rig_screen.dart';
import 'package:audiophile_toolkit/main.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _QueuedFilePicker extends FilePicker {
  final Queue<FilePickerResult?> pickQueue = Queue<FilePickerResult?>();
  final Queue<String?> saveQueue = Queue<String?>();

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    if (pickQueue.isEmpty) return null;
    return pickQueue.removeFirst();
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    if (saveQueue.isEmpty) return null;
    return saveQueue.removeFirst();
  }
}

class _StubAudioEngine implements AudioEngineService {
  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AudioFileInfo> inspectFile(String filePath) async => AudioFileInfo(
    path: filePath,
    codec: 'flac',
    sampleRateHz: 48000,
    bitDepth: 24,
    channels: 2,
    durationMs: 30000,
  );

  @override
  Future<CutoffEstimate> estimateCutoff(
    AudioFileInfo info, {
    void Function(double)? onProgress,
  }) async => const CutoffEstimate(reason: 'stub');

  @override
  Future<String> generateSpectrogram(
    String inputPath,
    String outputImagePath,
  ) async => outputImagePath;

  @override
  Future<void> convertAudio({
    required String inputPath,
    required String outputPath,
    required AudioOutputFormat format,
    AudioMetadataTags? overrideTags,
    bool overwrite = false,
    int? bitrateKbps,
    String? audioFilterGraph,
  }) async {}
}

class _FakeOutputFileService extends OutputFileService {
  const _FakeOutputFileService();

  @override
  Future<bool> exists(String path) async => false;

  @override
  Future<bool> isSameFile(String firstPath, String secondPath) async =>
      p.normalize(firstPath).toLowerCase() ==
      p.normalize(secondPath).toLowerCase();
}

class _SyncFileGearLockerStore extends GearLockerStore {
  _SyncFileGearLockerStore({required super.storageFile});

  @override
  Future<GearLockerLoadResult> load() async {
    if (!storageFile.existsSync()) {
      return const GearLockerLoadResult(data: GearLockerData());
    }
    final raw = storageFile.readAsStringSync();
    if (raw.trim().isEmpty) {
      return const GearLockerLoadResult(data: GearLockerData());
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawItems = decoded['customItems'] as List<dynamic>? ?? const [];
    final rawRigs = decoded['savedRigs'] as List<dynamic>? ?? const [];
    return GearLockerLoadResult(
      data: GearLockerData(
        customItems: rawItems
            .map((e) => GearItem.fromJson(e as Map<String, dynamic>))
            .toList(growable: false),
        savedRigs: rawRigs
            .map((e) => RigSetup.fromJson(e as Map<String, dynamic>))
            .toList(growable: false),
      ),
    );
  }

  @override
  Future<void> save(GearLockerData data) async {
    storageFile.parent.createSync(recursive: true);
    final payload = {
      'schemaVersion': GearLockerStore.currentSchemaVersion,
      'customItems': [for (final item in data.customItems) item.toJson()],
      'savedRigs': [for (final rig in data.savedRigs) rig.toJson()],
    };
    storageFile.writeAsStringSync('${jsonEncode(payload)}\n');
  }

  @override
  Future<void> writePackFile(String path, String payload) async {
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(payload);
  }

  @override
  Future<String> readPackFile(String path) async =>
      File(path).readAsStringSync();
}

class _SyncFilePeqProfileStore extends PeqProfileStore {
  _SyncFilePeqProfileStore({required super.storageFile});

  @override
  Future<PeqStoreLoadResult> loadProfiles() async {
    if (!storageFile.existsSync()) {
      return const PeqStoreLoadResult(profiles: []);
    }
    final raw = storageFile.readAsStringSync();
    if (raw.trim().isEmpty) {
      return const PeqStoreLoadResult(profiles: []);
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawList = decoded['profiles'] as List<dynamic>;
    return PeqStoreLoadResult(
      profiles: rawList
          .map((item) => PeqProfile.fromJson(item as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  @override
  Future<void> saveProfiles(List<PeqProfile> profiles) async {
    storageFile.parent.createSync(recursive: true);
    final payload = {
      'schemaVersion': PeqProfileStore.currentSchemaVersion,
      'profiles': [for (final profile in profiles) profile.toJson()],
    };
    storageFile.writeAsStringSync('${jsonEncode(payload)}\n');
  }
}

class _SyncCatalogAssetBundle extends CachingAssetBundle {
  _SyncCatalogAssetBundle(this.rawCatalogJson);

  final String rawCatalogJson;

  @override
  Future<ByteData> load(String key) async => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      rawCatalogJson;
}

Widget _buildTestApp({
  required _SyncFileGearLockerStore lockerStore,
  required _SyncFilePeqProfileStore peqStore,
  required GearCatalogService catalogService,
}) {
  return ProviderScope(
    overrides: [
      audioEngineProvider.overrideWithValue(_StubAudioEngine()),
      outputFileServiceProvider.overrideWithValue(
        const _FakeOutputFileService(),
      ),
      gearLockerStoreProvider.overrideWithValue(lockerStore),
      peqProfileStoreProvider.overrideWithValue(peqStore),
      gearCatalogServiceProvider.overrideWithValue(catalogService),
    ],
    child: const AudiophileToolkitApp(),
  );
}

Future<void> _ensureVisibleInRig(WidgetTester tester, Finder finder) async {
  final scrollable = find.descendant(
    of: find.byType(RigScreen),
    matching: find.byType(Scrollable),
  );
  if (finder.evaluate().isEmpty && scrollable.evaluate().isNotEmpty) {
    final count = scrollable.evaluate().length;
    for (var i = 0; i < count && finder.evaluate().isEmpty; i++) {
      final targetScrollable = scrollable.at(i);
      final scrollableState = tester.state<ScrollableState>(targetScrollable);
      scrollableState.position.jumpTo(0);
      await tester.pumpAndSettle();
      if (finder.evaluate().isEmpty) {
        try {
          await tester.scrollUntilVisible(
            finder,
            200,
            scrollable: targetScrollable,
          );
        } catch (_) {
          // Widget may belong to a sibling pane scrollable.
        }
      }
    }
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _scrollAndTapInRig(WidgetTester tester, Finder finder) async {
  await _ensureVisibleInRig(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pickCatalogItem(
  WidgetTester tester, {
  required Finder openButtonFinder,
  required String searchQuery,
  required String expectedItemId,
}) async {
  await _scrollAndTapInRig(tester, openButtonFinder);
  await tester.enterText(
    find.byKey(const Key('rig_picker_search')),
    searchQuery,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('rig_picker_item_$expectedItemId')));
  await tester.pumpAndSettle();
}

void main() {
  late _QueuedFilePicker picker;
  late Directory tempDir;
  late String rawCatalogJson;

  setUpAll(() {
    rawCatalogJson = File('assets/data/gear_catalog.json').readAsStringSync();
  });

  setUp(() async {
    picker = _QueuedFilePicker();
    FilePicker.platform = picker;
    tempDir = await Directory.systemTemp.createTemp('rig_widget_test_');
  });

  tearDown(() async {
    FilePickerIO.registerWith();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'searches and picks all 4 built-in catalog slots and shows objective audit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final lockerStore = _SyncFileGearLockerStore(
        storageFile: File(p.join(tempDir.path, 'gear_locker.json')),
      );
      final peqStore = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final catalogService = GearCatalogService(
        assetBundle: _SyncCatalogAssetBundle(rawCatalogJson),
      );

      await tester.pumpWidget(
        _buildTestApp(
          lockerStore: lockerStore,
          peqStore: peqStore,
          catalogService: catalogService,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rig'));
      await tester.pumpAndSettle();
      expect(find.text('Rig & Pairing Advisor'), findsOneWidget);

      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_slot_transducer')),
        searchQuery: 'Truthear Hexa',
        expectedItemId: 'iem_truthear_hexa',
      );
      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_slot_dacAmp')),
        searchQuery: 'Dawn Pro',
        expectedItemId: 'dac_moondrop_dawn_pro',
      );
      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_slot_cable')),
        searchQuery: 'Zonie 4.4',
        expectedItemId: 'cable_tripowin_zonie_2pin_44',
      );
      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_slot_eartipFilter')),
        searchQuery: 'SpinFit W1',
        expectedItemId: 'tip_spinfit_w1',
      );

      await _ensureVisibleInRig(tester, find.text('Audit Pairing Objektif'));
      expect(find.text('Damping Memenuhi Aturan 1/8'), findsOneWidget);
      expect(find.text('Konektor Fisik & Terminasi Cocok'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Quick-Add Custom Gear from search populates slot and uses GearArchetype guidance',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final lockerStore = _SyncFileGearLockerStore(
        storageFile: File(p.join(tempDir.path, 'gear_locker.json')),
      );
      final peqStore = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final catalogService = GearCatalogService(
        assetBundle: _SyncCatalogAssetBundle(rawCatalogJson),
      );

      await tester.pumpWidget(
        _buildTestApp(
          lockerStore: lockerStore,
          peqStore: peqStore,
          catalogService: catalogService,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rig'));
      await tester.pumpAndSettle();

      // Pick generic laptop/phone jack first so archetype damping caution activates.
      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_slot_dacAmp')),
        searchQuery: 'Laptop',
        expectedItemId: 'dac_generic_phone_laptop_jack',
      );

      // Search unknown IEM -> Quick-Add directly from search bar.
      await _scrollAndTapInRig(
        tester,
        find.byKey(const Key('rig_slot_transducer')),
      );
      await tester.enterText(
        find.byKey(const Key('rig_picker_search')),
        'MyCustomBoutiqueBA',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('+ Tambah "MyCustomBoutiqueBA" sebagai Gear Baru'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('rig_picker_quick_add_btn')));
      await tester.pumpAndSettle();

      // Choose Multi-BA archetype, leave numeric specs empty -> strictly null.
      await tester.tap(find.byKey(const Key('rig_custom_archetype')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('IEM Multi-BA / Hybrid').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('rig_custom_save_btn')));
      await tester.pumpAndSettle();

      final savedLocker = await lockerStore.load();
      expect(savedLocker.data.customItems.length, 1);
      expect(savedLocker.data.customItems.single.model, 'MyCustomBoutiqueBA');
      expect(
        savedLocker.data.customItems.single.transducerSpecs?.impedanceOhm,
        isNull,
      );

      await _ensureVisibleInRig(tester, find.text('Panduan Arketipe'));
      expect(find.text('Panduan Arketipe'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('saves named rig and exports/imports Locker JSON pack offline', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final lockerStore = _SyncFileGearLockerStore(
      storageFile: File(p.join(tempDir.path, 'gear_locker.json')),
    );
    final peqStore = _SyncFilePeqProfileStore(
      storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
    );
    final catalogService = GearCatalogService(
      assetBundle: _SyncCatalogAssetBundle(rawCatalogJson),
    );

    await tester.pumpWidget(
      _buildTestApp(
        lockerStore: lockerStore,
        peqStore: peqStore,
        catalogService: catalogService,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rig'));
    await tester.pumpAndSettle();

    await _pickCatalogItem(
      tester,
      openButtonFinder: find.byKey(const Key('rig_slot_transducer')),
      searchQuery: 'Cadenza',
      expectedItemId: 'iem_kiwi_ears_cadenza',
    );

    await _scrollAndTapInRig(tester, find.byKey(const Key('rig_save_btn')));
    await tester.enterText(
      find.byKey(const Key('rig_save_name_field')),
      'Setup Kerja',
    );
    await tester.tap(find.byKey(const Key('rig_save_confirm_btn')));
    await tester.pumpAndSettle();

    final loadedAfterSave = await lockerStore.load();
    expect(loadedAfterSave.data.savedRigs.single.name, 'Setup Kerja');

    // Export pack via Gear Locker dialog.
    final packPath = p.join(tempDir.path, 'exported_pack.json');
    picker.saveQueue.add(packPath);
    await _scrollAndTapInRig(
      tester,
      find.byKey(const Key('rig_open_locker_btn')),
    );
    await tester.tap(find.byKey(const Key('rig_locker_export_btn')));
    await tester.pumpAndSettle();
    expect(File(packPath).existsSync(), isTrue);

    // Import an external pack containing a new rig + custom cable.
    final incomingPackPath = p.join(tempDir.path, 'incoming_pack.json');
    File(incomingPackPath).writeAsStringSync(
      lockerStore.exportPackJson(
        customItems: const [
          GearItem(
            id: 'pack_cable_1',
            category: GearCategory.cable,
            brand: 'CustomPack',
            model: 'Braided 4.4',
            isCustom: true,
            cableSpecs: CableSpecs(
              transducerConnector: TransducerConnector.twoPin078,
              sourcePlug: SourceTermination.bal44,
              isBalanced: true,
            ),
          ),
        ],
        savedRigs: [
          RigSetup(
            id: 'pack_rig_1',
            name: 'Setup Malam',
            cableId: 'pack_cable_1',
            createdAt: DateTime.utc(2026, 12, 8),
            updatedAt: DateTime.utc(2026, 12, 8),
          ),
        ],
      ),
    );
    picker.pickQueue.add(
      FilePickerResult([
        PlatformFile(
          name: 'incoming_pack.json',
          size: 512,
          path: incomingPackPath,
        ),
      ]),
    );

    await _scrollAndTapInRig(
      tester,
      find.byKey(const Key('rig_open_locker_btn')),
    );
    await tester.tap(find.byKey(const Key('rig_locker_import_btn')));
    await tester.pumpAndSettle();

    final afterImport = await lockerStore.load();
    expect(
      afterImport.data.customItems.any((i) => i.id == 'pack_cable_1'),
      isTrue,
    );
    expect(
      afterImport.data.savedRigs.any((r) => r.name == 'Setup Malam'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'What-If swap compares headroom delta, copies summary, and handles PEQ/ABX handoffs',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final lockerStore = _SyncFileGearLockerStore(
        storageFile: File(p.join(tempDir.path, 'gear_locker.json')),
      );
      final peqStore = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final catalogService = GearCatalogService(
        assetBundle: _SyncCatalogAssetBundle(rawCatalogJson),
      );

      await tester.pumpWidget(
        _buildTestApp(
          lockerStore: lockerStore,
          peqStore: peqStore,
          catalogService: catalogService,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rig'));
      await tester.pumpAndSettle();

      // HD 600 + Apple EU dongle (0.5 Vrms -> underpowered)
      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_slot_transducer')),
        searchQuery: 'HD 600',
        expectedItemId: 'hp_sennheiser_hd600',
      );
      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_slot_dacAmp')),
        searchQuery: 'EU A2155',
        expectedItemId: 'dac_apple_usbc_eu',
      );

      // Switch to Simulasi What-If sub-mode and swap DAC -> Topping DX3 Pro+
      await tester.tap(find.text('Simulasi What-If'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rig_whatif_view')), findsOneWidget);

      await _pickCatalogItem(
        tester,
        openButtonFinder: find.byKey(const Key('rig_whatif_pick_btn')),
        searchQuery: 'DX3 Pro+',
        expectedItemId: 'dac_topping_dx3_pro_plus',
      );
      await _ensureVisibleInRig(tester, find.text('Delta Headroom SPL'));
      expect(find.textContaining('Headroom puncak SPL: +'), findsOneWidget);

      await _scrollAndTapInRig(
        tester,
        find.byKey(const Key('rig_whatif_apply_btn')),
      );
      expect(find.byKey(const Key('rig_wide_layout')), findsOneWidget);
      await _ensureVisibleInRig(tester, find.text('Topping DX3 Pro+'));
      expect(find.text('Topping DX3 Pro+'), findsOneWidget);

      // Copy Markdown Rig Summary
      await _scrollAndTapInRig(
        tester,
        find.byKey(const Key('rig_copy_summary_btn')),
      );
      expect(copiedText, contains('Sennheiser HD 600'));
      expect(copiedText, contains('Topping DX3 Pro+'));

      // Set preference to Warm/Bassy and tap Buat / Buka Preset PEQ -> opens new draft in PEQ tab.
      await _scrollAndTapInRig(
        tester,
        find.byKey(const Key('rig_pref_warmBassy')),
      );
      await _scrollAndTapInRig(
        tester,
        find.byKey(const Key('rig_open_peq_btn')),
      );
      expect(find.text('Parametric EQ'), findsOneWidget);
      expect(
        find.text('Sennheiser HD 600 — Warm / Bassy (2 band)'),
        findsOneWidget,
      );

      // Return to Rig tab and click PEQ button again -> choice dialog appears for existing profile.
      await tester.tap(find.text('Rig'));
      await tester.pumpAndSettle();
      await _scrollAndTapInRig(
        tester,
        find.byKey(const Key('rig_open_peq_btn')),
      );
      expect(find.text('Profil PEQ Cocok Ditemukan'), findsOneWidget);
      await tester.tap(find.byKey(const Key('rig_peq_open_existing_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Parametric EQ'), findsOneWidget);

      // Return to Rig tab and tap Uji di ABX -> switches to ABX Test tab.
      await tester.tap(find.text('Rig'));
      await tester.pumpAndSettle();
      await _scrollAndTapInRig(
        tester,
        find.byKey(const Key('rig_open_abx_btn')),
      );
      expect(find.text('Blind ABX Test'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('zero RenderFlex overflow in RigScreen at 420x600 and 1280x800', (
    tester,
  ) async {
    final lockerStore = _SyncFileGearLockerStore(
      storageFile: File(p.join(tempDir.path, 'gear_locker.json')),
    );
    final peqStore = _SyncFilePeqProfileStore(
      storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
    );
    final catalogService = GearCatalogService(
      assetBundle: _SyncCatalogAssetBundle(rawCatalogJson),
    );

    await tester.binding.setSurfaceSize(const Size(420, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _buildTestApp(
        lockerStore: lockerStore,
        peqStore: peqStore,
        catalogService: catalogService,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rig'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rig_narrow_layout')), findsOneWidget);
    expect(find.byKey(const Key('rig_wide_layout')), findsNothing);

    await _pickCatalogItem(
      tester,
      openButtonFinder: find.byKey(const Key('rig_slot_transducer')),
      searchQuery: 'SuperMix 4',
      expectedItemId: 'iem_simgot_supermix4',
    );
    await _pickCatalogItem(
      tester,
      openButtonFinder: find.byKey(const Key('rig_slot_dacAmp')),
      searchQuery: 'KA17',
      expectedItemId: 'dac_fiio_ka17',
    );

    await tester.tap(find.text('Simulasi What-If'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rig_whatif_view')), findsOneWidget);
    await _pickCatalogItem(
      tester,
      openButtonFinder: find.byKey(const Key('rig_whatif_pick_btn')),
      searchQuery: 'DX3 Pro+',
      expectedItemId: 'dac_topping_dx3_pro_plus',
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Rakit & Audit'));
    await tester.pumpAndSettle();
    await _ensureVisibleInRig(
      tester,
      find.byKey(const Key('rig_open_peq_btn')),
    );
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rig_wide_layout')), findsOneWidget);
    expect(find.byKey(const Key('rig_narrow_layout')), findsNothing);
    expect(find.byKey(const Key('rig_left_pane')), findsOneWidget);
    expect(find.byKey(const Key('rig_right_pane')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Simulasi What-If'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rig_whatif_view')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Rakit & Audit'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rig_wide_layout')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
