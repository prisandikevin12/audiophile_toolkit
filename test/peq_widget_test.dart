import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/core/models/peq_models.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/output_file_service.dart';
import 'package:audiophile_toolkit/core/services/peq_preview_service.dart';
import 'package:audiophile_toolkit/core/services/peq_profile_store.dart';
import 'package:audiophile_toolkit/features/abx/abx_providers.dart';
import 'package:audiophile_toolkit/features/converter/converter_screen.dart';
import 'package:audiophile_toolkit/features/peq/peq_providers.dart';
import 'package:audiophile_toolkit/features/peq/peq_screen.dart';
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

class _RecordingAudioEngine implements AudioEngineService {
  _RecordingAudioEngine({this.durationMs = 60000});

  final int durationMs;
  final List<String?> recordedAudioFilterGraphs = [];

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AudioFileInfo> inspectFile(String filePath) async => AudioFileInfo(
    path: filePath,
    codec: 'flac',
    sampleRateHz: 48000,
    bitDepth: 24,
    channels: 2,
    durationMs: durationMs,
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
  }) async {
    recordedAudioFilterGraphs.add(audioFilterGraph);
  }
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

class _FakePeqPreviewService extends PeqPreviewService {
  _FakePeqPreviewService({required super.engine});

  final List<PeqPreviewRequest> prepareRequests = [];
  final List<String> cleanedDirs = [];
  int staleCleanupCalls = 0;

  @override
  Future<PeqPreparedPreview> prepare(
    PeqPreviewRequest request, {
    void Function(String stage, double progress)? onProgress,
  }) async {
    prepareRequests.add(request);
    onProgress?.call('Menyiapkan preview stub…', 0.5);
    onProgress?.call('Preview siap diputar.', 1.0);
    return PeqPreparedPreview(
      bypassWavPath: '/tmp/audiophile_toolkit_peq_fake/bypass.wav',
      eqWavPath: '/tmp/audiophile_toolkit_peq_fake/eq.wav',
      tempDirPath: '/tmp/audiophile_toolkit_peq_fake',
      sampleRateHz: 48000,
      effectiveDurationMs: request.segment?.durationMs ?? 25000,
      sourceInfo: await _RecordingAudioEngine().inspectFile(request.sourcePath),
      loudnessReport: AbxLoudnessReport(
        applied: request.loudnessMatch,
        sourceALufs: -14.0,
        sourceBLufs: -15.2,
        gainADb: request.loudnessMatch ? -1.2 : 0.0,
        gainBDb: 0.0,
        initialDeltaLu: 1.2,
      ),
      segment: request.segment,
    );
  }

  @override
  Future<void> cleanup(String tempDirPath) async {
    cleanedDirs.add(tempDirPath);
  }

  @override
  Future<int> cleanupStaleTempDirs({
    Duration maxAge = const Duration(hours: 24),
    DateTime? now,
  }) async {
    staleCleanupCalls++;
    return 0;
  }
}

class _FakePeqPreviewPlayer implements PeqPreviewPlayer {
  final _controller = StreamController<PeqPreviewPlaybackState>.broadcast();
  PeqPreviewPlaybackState _state = const PeqPreviewPlaybackState.idle();

  final List<PeqPreparedPreview> loadCalls = [];
  final List<bool> eqToggleCalls = [];
  int playCalls = 0;
  int pauseCalls = 0;
  int unloadCalls = 0;
  int disposeCalls = 0;

  @override
  Stream<PeqPreviewPlaybackState> get stateStream => _controller.stream;

  @override
  PeqPreviewPlaybackState get currentState => _state;

  void _emit(PeqPreviewPlaybackState next) {
    _state = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  @override
  Future<void> loadPreview(
    PeqPreparedPreview preview, {
    bool initialEqEnabled = true,
    bool loop = true,
  }) async {
    loadCalls.add(preview);
    _emit(
      PeqPreviewPlaybackState(
        isLoaded: true,
        isPlaying: false,
        eqEnabled: initialEqEnabled,
        position: Duration.zero,
        duration: Duration(milliseconds: preview.effectiveDurationMs),
      ),
    );
  }

  @override
  Future<void> setEqEnabled(bool enabled) async {
    eqToggleCalls.add(enabled);
    if (!_state.isLoaded) return;
    _emit(
      PeqPreviewPlaybackState(
        isLoaded: _state.isLoaded,
        isPlaying: _state.isPlaying,
        eqEnabled: enabled,
        position: _state.position,
        duration: _state.duration,
      ),
    );
  }

  @override
  Future<void> play() async {
    playCalls++;
    if (!_state.isLoaded) return;
    _emit(
      PeqPreviewPlaybackState(
        isLoaded: _state.isLoaded,
        isPlaying: true,
        eqEnabled: _state.eqEnabled,
        position: _state.position,
        duration: _state.duration,
      ),
    );
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    if (!_state.isLoaded) return;
    _emit(
      PeqPreviewPlaybackState(
        isLoaded: _state.isLoaded,
        isPlaying: false,
        eqEnabled: _state.eqEnabled,
        position: _state.position,
        duration: _state.duration,
      ),
    );
  }

  @override
  Future<void> seek(Duration position) async {
    if (!_state.isLoaded) return;
    _emit(
      PeqPreviewPlaybackState(
        isLoaded: _state.isLoaded,
        isPlaying: _state.isPlaying,
        eqEnabled: _state.eqEnabled,
        position: position,
        duration: _state.duration,
      ),
    );
  }

  @override
  Future<void> unload() async {
    unloadCalls++;
    _emit(const PeqPreviewPlaybackState.idle());
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _controller.close();
  }
}

Widget _buildTestApp({
  required _SyncFilePeqProfileStore store,
  required _RecordingAudioEngine engine,
  required _FakePeqPreviewService previewService,
  required _FakePeqPreviewPlayer previewPlayer,
}) {
  return ProviderScope(
    overrides: [
      audioEngineProvider.overrideWithValue(engine),
      outputFileServiceProvider.overrideWithValue(
        const _FakeOutputFileService(),
      ),
      peqProfileStoreProvider.overrideWithValue(store),
      peqPreviewServiceProvider.overrideWithValue(previewService),
      peqPreviewPlayerProvider.overrideWithValue(previewPlayer),
    ],
    child: const AudiophileToolkitApp(),
  );
}

Future<void> _ensureVisibleInScreen<T extends Widget>(
  WidgetTester tester,
  Finder finder,
) async {
  final screenScrollable = find.descendant(
    of: find.byType(T),
    matching: find.byType(Scrollable),
  );
  if (finder.evaluate().isEmpty && screenScrollable.evaluate().isNotEmpty) {
    final count = screenScrollable.evaluate().length;
    for (var i = 0; i < count && finder.evaluate().isEmpty; i++) {
      final targetScrollable = screenScrollable.at(i);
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

Future<void> _ensureVisibleInPeq(WidgetTester tester, Finder finder) =>
    _ensureVisibleInScreen<PeqScreen>(tester, finder);

Future<void> _scrollAndTapInPeq(WidgetTester tester, Finder finder) async {
  await _ensureVisibleInPeq(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _scrollAndTapInConverter(
  WidgetTester tester,
  Finder finder,
) async {
  await _ensureVisibleInScreen<ConverterScreen>(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late _QueuedFilePicker picker;
  late Directory tempDir;

  setUp(() async {
    picker = _QueuedFilePicker();
    FilePicker.platform = picker;
    tempDir = await Directory.systemTemp.createTemp('peq_widget_test_');
  });

  tearDown(() async {
    FilePickerIO.registerWith();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'profile CRUD (create, duplicate, rename/details, delete) persists to store',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final engine = _RecordingAudioEngine();
      final previewService = _FakePeqPreviewService(engine: engine);
      final player = _FakePeqPreviewPlayer();

      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          engine: engine,
          previewService: previewService,
          previewPlayer: player,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('PEQ'));
      await tester.pumpAndSettle();
      expect(find.text('Parametric EQ'), findsOneWidget);

      // Create new profile.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_new_profile_btn')),
      );
      await tester.enterText(
        find.byKey(const Key('peq_new_profile_name_field')),
        'Kurva Studio',
      );
      await tester.tap(find.byKey(const Key('peq_new_profile_confirm')));
      await tester.pumpAndSettle();

      var loaded = await store.loadProfiles();
      expect(loaded.profiles.any((p) => p.name == 'Kurva Studio'), isTrue);

      // Duplicate it.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_duplicate_profile_btn')),
      );
      loaded = await store.loadProfiles();
      expect(
        loaded.profiles.any((p) => p.name == 'Kurva Studio (Salinan)'),
        isTrue,
      );

      // Edit details (rename + gear metadata).
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_rename_profile_btn')),
      );
      await tester.enterText(
        find.byKey(const Key('peq_detail_name_field')),
        'HD 600 Harman',
      );
      await tester.enterText(
        find.byKey(const Key('peq_detail_gear_field')),
        'Sennheiser HD 600',
      );
      await tester.enterText(
        find.byKey(const Key('peq_detail_target_field')),
        'Harman 2018',
      );
      await tester.tap(find.byKey(const Key('peq_detail_save_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Gear: Sennheiser HD 600'), findsOneWidget);
      expect(find.text('Target: Harman 2018'), findsOneWidget);

      loaded = await store.loadProfiles();
      final renamed = loaded.profiles.firstWhere(
        (p) => p.name == 'HD 600 Harman',
      );
      expect(renamed.gearName, 'Sennheiser HD 600');
      expect(renamed.targetCurve, 'Harman 2018');

      // Delete it.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_delete_profile_btn')),
      );
      await tester.tap(find.byKey(const Key('peq_delete_confirm_btn')));
      await tester.pumpAndSettle();

      loaded = await store.loadProfiles();
      expect(loaded.profiles.any((p) => p.name == 'HD 600 Harman'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Equalizer APO paste import surfaces warnings, triggers Auto Preamp, and copies .txt',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? copiedClipboardText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedClipboardText = (call.arguments as Map)['text'] as String?;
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

      final store = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final engine = _RecordingAudioEngine();
      final previewService = _FakePeqPreviewService(engine: engine);
      final player = _FakePeqPreviewPlayer();

      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          engine: engine,
          previewService: previewService,
          previewPlayer: player,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('PEQ'));
      await tester.pumpAndSettle();

      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_paste_apo_btn')),
      );
      await tester.enterText(
        find.byKey(const Key('peq_paste_name_field')),
        'APO Bass Boost',
      );
      await tester.enterText(
        find.byKey(const Key('peq_paste_apo_field')),
        'Preamp: 0 dB\n'
        'GraphicEQ: 25 0; 100 2\n'
        'Filter 1: ON LS Fc 105 Hz Gain 4.5 dB\n'
        'Filter 2: ON PK Fc 1000 Hz Gain 2.0 dB Q 1.5\n',
      );
      await tester.tap(find.byKey(const Key('peq_paste_import_submit')));
      await tester.pumpAndSettle();

      // Unsupported directive warning + clipping warning both appear.
      await _ensureVisibleInPeq(tester, find.textContaining('GraphicEQ'));
      expect(find.textContaining('GraphicEQ'), findsOneWidget);
      await _ensureVisibleInPeq(
        tester,
        find.byKey(const Key('peq_clipping_banner')),
      );
      expect(find.byKey(const Key('peq_clipping_banner')), findsOneWidget);

      // Apply Auto Preamp -> removes clipping warning.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_auto_preamp_btn')),
      );
      expect(find.byKey(const Key('peq_clipping_banner')), findsNothing);

      // Copy to clipboard as Equalizer APO .txt.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_copy_apo_btn')),
      );
      expect(copiedClipboardText, isNotNull);
      expect(copiedClipboardText, contains('Preamp: -'));
      expect(
        copiedClipboardText,
        contains('LSC Fc 105 Hz Gain 4.5 dB Q 0.7071'),
      );
      expect(copiedClipboardText, contains('PK Fc 1000 Hz Gain 2.0 dB Q 1.5'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('band editor adds, edits, toggles ON/OFF, and deletes bands', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = _SyncFilePeqProfileStore(
      storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
    );
    final engine = _RecordingAudioEngine();
    final previewService = _FakePeqPreviewService(engine: engine);
    final player = _FakePeqPreviewPlayer();

    await tester.pumpWidget(
      _buildTestApp(
        store: store,
        engine: engine,
        previewService: previewService,
        previewPlayer: player,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('PEQ'));
    await tester.pumpAndSettle();

    // Starter profile 0 is Flat (0 bands). Add a band.
    await _scrollAndTapInPeq(tester, find.byKey(const Key('peq_add_band_btn')));
    expect(find.byKey(const Key('peq_band_edit_0')), findsOneWidget);

    // Edit band 0 parameters via Edit dialog.
    await _scrollAndTapInPeq(tester, find.byKey(const Key('peq_band_edit_0')));
    await tester.enterText(find.byKey(const Key('peq_band_dialog_fc')), '3200');
    await tester.enterText(
      find.byKey(const Key('peq_band_dialog_gain')),
      '-3.5',
    );
    await tester.enterText(find.byKey(const Key('peq_band_dialog_q')), '2.00');
    await tester.tap(find.byKey(const Key('peq_band_dialog_save')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Fc 3200 Hz'), findsOneWidget);
    expect(find.textContaining('Gain -3.5 dB'), findsOneWidget);

    // Toggle band OFF -> active band count drops to 0.
    await _scrollAndTapInPeq(
      tester,
      find.byKey(const Key('peq_band_toggle_0')),
    );
    expect(find.text('0 Band Aktif'), findsOneWidget);

    // Delete band 0.
    await _scrollAndTapInPeq(
      tester,
      find.byKey(const Key('peq_band_delete_0')),
    );
    expect(find.byKey(const Key('peq_band_edit_0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'preview prepares suggested 25s segment, toggles Bypass/EQ ON, and auto-pauses on tab switch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final engine = _RecordingAudioEngine(durationMs: 60000);
      final previewService = _FakePeqPreviewService(engine: engine);
      final player = _FakePeqPreviewPlayer();

      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          engine: engine,
          previewService: previewService,
          previewPlayer: player,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('PEQ'));
      await tester.pumpAndSettle();

      picker.pickQueue.add(
        FilePickerResult([
          PlatformFile(
            name: 'track.flac',
            size: 1024,
            path: 'C:/music/track.flac',
          ),
        ]),
      );
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_pick_audio_btn')),
      );

      // 60 s track suggests 25 s segment automatically (15% = 9 s to 34 s).
      final segSwitch = tester.widget<Switch>(
        find.byKey(const Key('peq_segment_toggle')),
      );
      expect(segSwitch.value, isTrue);

      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_prepare_preview_btn')),
      );

      expect(previewService.prepareRequests.length, 1);
      expect(previewService.prepareRequests.single.segment?.durationMs, 25000);
      expect(player.loadCalls.length, 1);

      // Toggle Bypass <-> EQ ON.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_preview_bypass')),
      );
      await _scrollAndTapInPeq(tester, find.byKey(const Key('peq_preview_eq')));
      expect(player.eqToggleCalls, [false, true]);

      // Start playback and switch away to Inspector -> auto-pauses.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_preview_play_pause')),
      );
      expect(player.playCalls, 1);
      expect(player.currentState.isPlaying, isTrue);

      await tester.tap(find.text('Inspector'));
      await tester.pumpAndSettle();
      expect(player.pauseCalls, 1);
      expect(player.currentState.isPlaying, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Bake PEQ handoff to Converter forwards audioFilterGraph until Lepas is clicked',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final engine = _RecordingAudioEngine();
      final previewService = _FakePeqPreviewService(engine: engine);
      final player = _FakePeqPreviewPlayer();

      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          engine: engine,
          previewService: previewService,
          previewPlayer: player,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('PEQ'));
      await tester.pumpAndSettle();

      // Select the second starter profile ("Bass Shelf Halus (+3 dB)") with 1 active LSC band.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_profile_dropdown')),
      );
      await tester.tap(find.textContaining('Bass Shelf Halus (+3 dB)').last);
      await tester.pumpAndSettle();

      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_bake_converter_btn')),
      );

      // Switched to Converter tab with removable Bake PEQ banner visible.
      expect(
        find.byKey(const Key('converter_bake_peq_banner')),
        findsOneWidget,
      );
      expect(
        find.text('Bake PEQ Aktif: Bass Shelf Halus (+3 dB)'),
        findsOneWidget,
      );

      // Run Single File conversion -> forwards PEQ filter graph.
      picker.pickQueue.add(
        FilePickerResult([
          PlatformFile(name: 'src.flac', size: 1024, path: 'C:/music/src.flac'),
        ]),
      );
      picker.saveQueue.add(p.join(tempDir.path, 'baked_out.flac'));

      await tester.tap(find.text('Pilih Sumber'));
      await tester.pumpAndSettle();
      await _scrollAndTapInConverter(tester, find.text('Simpan Sebagai…'));

      expect(engine.recordedAudioFilterGraphs.length, 1);
      expect(engine.recordedAudioFilterGraphs.single, contains('lowshelf='));
      expect(engine.recordedAudioFilterGraphs.single, contains('volume='));

      // Click Lepas -> banner removed; next conversion is bit-transparent (null graph).
      await _scrollAndTapInConverter(
        tester,
        find.byKey(const Key('converter_clear_bake_peq_btn')),
      );
      expect(find.byKey(const Key('converter_bake_peq_banner')), findsNothing);

      picker.saveQueue.add(p.join(tempDir.path, 'clean_out.flac'));
      await _scrollAndTapInConverter(tester, find.text('Simpan Sebagai…'));

      expect(engine.recordedAudioFilterGraphs.length, 2);
      expect(engine.recordedAudioFilterGraphs.last, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'zero RenderFlex overflow in PeqScreen and Converter Bake PEQ at 420x600 and 1280x800',
    (tester) async {
      final store = _SyncFilePeqProfileStore(
        storageFile: File(p.join(tempDir.path, 'peq_profiles.json')),
      );
      final engine = _RecordingAudioEngine();
      final previewService = _FakePeqPreviewService(engine: engine);
      final player = _FakePeqPreviewPlayer();

      await tester.binding.setSurfaceSize(const Size(420, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _buildTestApp(
          store: store,
          engine: engine,
          previewService: previewService,
          previewPlayer: player,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('PEQ'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('peq_narrow_layout')), findsOneWidget);
      expect(find.byKey(const Key('peq_wide_layout')), findsNothing);

      // Select warm shelf profile & load preview so all sections render at 420x600.
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_profile_dropdown')),
      );
      await tester.tap(find.textContaining('Bass Shelf Halus (+3 dB)').last);
      await tester.pumpAndSettle();

      picker.pickQueue.add(
        FilePickerResult([
          PlatformFile(
            name: 'track.flac',
            size: 1024,
            path: 'C:/music/track.flac',
          ),
        ]),
      );
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_pick_audio_btn')),
      );
      await _scrollAndTapInPeq(
        tester,
        find.byKey(const Key('peq_prepare_preview_btn')),
      );
      await _ensureVisibleInPeq(
        tester,
        find.byKey(const Key('peq_bake_converter_btn')),
      );
      expect(tester.takeException(), isNull);

      // Hand off to Converter at 420x600 -> zero overflow.
      await tester.tap(find.byKey(const Key('peq_bake_converter_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('converter_bake_peq_banner')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // Resize to desktop 1280x800 and switch back to PEQ -> 2-column layout with zero overflow.
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PEQ'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('peq_wide_layout')), findsOneWidget);
      expect(find.byKey(const Key('peq_narrow_layout')), findsNothing);
      expect(find.byKey(const Key('peq_left_pane')), findsOneWidget);
      expect(find.byKey(const Key('peq_right_pane')), findsOneWidget);
      expect(
        find.text('Penahan volume agar puncak EQ tidak pecah (clipping).'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Q = lebar/sempitnya lengkungan'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
