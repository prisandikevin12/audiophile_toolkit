import 'dart:collection';
import 'dart:math';
import 'package:audiophile_toolkit/core/models/abx_models.dart';
import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';
import 'package:audiophile_toolkit/core/services/abx_prep_service.dart';
import 'package:audiophile_toolkit/core/services/abx_session_controller.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/features/abx/abx_providers.dart';
import 'package:audiophile_toolkit/features/abx/abx_screen.dart';
import 'package:audiophile_toolkit/main.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fake_abx_audio_player.dart';

class _QueuedFilePicker extends FilePicker {
  final Queue<FilePickerResult?> queue = Queue<FilePickerResult?>();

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
    if (queue.isEmpty) return null;
    return queue.removeFirst();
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
    durationMs: 12000,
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

class _FakeAbxPrepService extends AbxPrepService {
  _FakeAbxPrepService() : super(engine: _StubAudioEngine());

  final List<AbxConfig> preparedConfigs = [];
  final List<String> cleanedDirs = [];
  int staleCleanupCalls = 0;

  @override
  Future<AbxPreparedPair> prepare(
    AbxConfig config, {
    void Function(String stage, double progress)? onProgress,
  }) async {
    preparedConfigs.add(config);
    onProgress?.call('Menyiapkan buffer test…', 0.5);
    onProgress?.call('Sesi siap dimulai.', 1.0);

    final isQuick = config.mode == AbxSetupMode.quickCompare;
    final preset = config.quickComparePreset;
    return AbxPreparedPair(
      wavAPath: '/tmp/audiophile_toolkit_abx_fake/a.wav',
      wavBPath: '/tmp/audiophile_toolkit_abx_fake/b.wav',
      tempDirPath: '/tmp/audiophile_toolkit_abx_fake',
      sampleRateHz: 48000,
      effectiveDurationMs: 12000,
      revealedInfo: AbxRevealedPairInfo(
        trackA: AudioFileInfo(
          path: config.sourceAPath,
          codec: 'flac',
          sampleRateHz: 48000,
          bitDepth: 24,
          channels: 2,
          durationMs: 12000,
        ),
        trackB: AudioFileInfo(
          path: isQuick
              ? '/tmp/audiophile_toolkit_abx_fake/quick_b.${preset?.format.extension ?? 'mp3'}'
              : (config.sourceBPath ?? 'C:/music/file_b.mp3'),
          codec: isQuick ? (preset?.format.name ?? 'mp3') : 'mp3',
          sampleRateHz: 48000,
          bitrateBps: (preset?.bitrateKbps ?? 128) * 1000,
          channels: 2,
          durationMs: 12000,
        ),
        mode: config.mode,
        quickComparePreset: preset,
        loudnessReport: AbxLoudnessReport(
          applied: config.loudnessMatch,
          sourceALufs: -14.0,
          sourceBLufs: -14.85,
          gainADb: config.loudnessMatch ? -0.85 : 0.0,
          gainBDb: 0.0,
          initialDeltaLu: 0.85,
        ),
        loopSegment: config.loopSegment,
        targetSampleRateHz: 48000,
        effectiveDurationMs: 12000,
      ),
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

Widget _buildTestApp({
  required FakeAbxAudioPlayer player,
  required _FakeAbxPrepService prep,
  required AbxSessionController controller,
}) {
  return ProviderScope(
    overrides: [
      audioEngineProvider.overrideWithValue(_StubAudioEngine()),
      abxAudioPlayerProvider.overrideWithValue(player),
      abxPrepServiceProvider.overrideWithValue(prep),
      abxSessionControllerProvider.overrideWithValue(controller),
    ],
    child: const AudiophileToolkitApp(),
  );
}

Future<void> _ensureVisibleInAbx(WidgetTester tester, Finder finder) async {
  final abxScrollable = find.descendant(
    of: find.byType(AbxScreen),
    matching: find.byType(Scrollable),
  );
  if (finder.evaluate().isEmpty && abxScrollable.evaluate().isNotEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: abxScrollable.first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await _ensureVisibleInAbx(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late _QueuedFilePicker picker;

  setUp(() {
    picker = _QueuedFilePicker();
    FilePicker.platform = picker;
  });
  tearDown(FilePickerIO.registerWith);

  testWidgets(
    'setup supports Mode 1, Mode 2 presets, and loop segment fields',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final player = FakeAbxAudioPlayer();
      final prep = _FakeAbxPrepService();
      final controller = AbxSessionController(random: Random(42));
      addTearDown(() async {
        await player.dispose();
        await controller.dispose();
      });

      await tester.pumpWidget(
        _buildTestApp(player: player, prep: prep, controller: controller),
      );
      await tester.tap(find.text('ABX Test'));
      await tester.pumpAndSettle();

      expect(find.text('Blind ABX Test'), findsOneWidget);
      expect(find.text('Pilih File A'), findsOneWidget);
      expect(find.text('Pilih File B'), findsOneWidget);
      expect(find.text('10 Ronde'), findsOneWidget);
      expect(find.text('16 Ronde'), findsOneWidget);
      expect(find.text('20 Ronde'), findsOneWidget);
      expect(find.text('Samakan Volume (Loudness Matching)'), findsOneWidget);

      await tester.tap(find.text('Uji Cepat dari 1 File'));
      await tester.pumpAndSettle();
      expect(find.text('Pilih File Sumber'), findsOneWidget);
      for (final preset in AbxQuickComparePreset.defaults) {
        expect(find.text(preset.label), findsOneWidget);
      }

      await _scrollAndTap(tester, find.text('Segmen Loop (Opsional)'));
      await _ensureVisibleInAbx(tester, find.text('Akhir (detik)'));
      expect(find.text('Mulai (detik)'), findsOneWidget);
      expect(find.text('Akhir (detik)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final surfaceSize in const [Size(420, 600), Size(1280, 800)]) {
    testWidgets(
      'full blind ABX flow enforces anti-spoiler, play-X-first, reveals results, and copies report ($surfaceSize)',
      (tester) async {
        await tester.binding.setSurfaceSize(surfaceSize);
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

        final expectedRng = Random(42);
        final expectedTargets = List<AbxSource>.generate(
          10,
          (_) => expectedRng.nextBool() ? AbxSource.a : AbxSource.b,
        );

        final player = FakeAbxAudioPlayer();
        final prep = _FakeAbxPrepService();
        final controller = AbxSessionController(random: Random(42));
        addTearDown(() async {
          await player.dispose();
          await controller.dispose();
        });

        picker.queue.add(
          FilePickerResult([
            PlatformFile(
              name: 'secret_master.flac',
              size: 1024,
              path: 'C:/music/secret_master.flac',
            ),
          ]),
        );

        await tester.pumpWidget(
          _buildTestApp(player: player, prep: prep, controller: controller),
        );
        await tester.tap(find.text('ABX Test'));
        await tester.pumpAndSettle();

        await _scrollAndTap(tester, find.text('Uji Cepat dari 1 File'));
        await _scrollAndTap(tester, find.text('Pilih File Sumber'));
        await _scrollAndTap(tester, find.text('10 Ronde'));
        await _scrollAndTap(tester, find.text('Mulai Tes ABX'));

        expect(find.text('Ronde 1 / 10'), findsWidgets);
        // Anti-spoiler checks during active test.
        expect(find.textContaining('secret_master.flac'), findsNothing);
        expect(find.textContaining('FLAC'), findsNothing);
        expect(find.textContaining('128 kbps'), findsNothing);
        expect(find.textContaining('0.85 LU'), findsNothing);

        FilledButton guessAButton() => tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('X adalah A'),
            matching: find.byType(FilledButton),
          ),
        );
        FilledButton guessBButton() => tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('X adalah B'),
            matching: find.byType(FilledButton),
          ),
        );

        // Play-X-first guard: disabled initially and after playing A or B.
        await _ensureVisibleInAbx(tester, find.text('X adalah A'));
        expect(guessAButton().onPressed, isNull);
        expect(guessBButton().onPressed, isNull);
        await _scrollAndTap(tester, find.text('Putar'));
        await _ensureVisibleInAbx(tester, find.text('X adalah A'));
        expect(guessAButton().onPressed, isNull);
        await _scrollAndTap(tester, find.byKey(const Key('abx_slot_b')));
        await _ensureVisibleInAbx(tester, find.text('X adalah A'));
        expect(guessAButton().onPressed, isNull);

        for (var i = 0; i < 10; i++) {
          expect(find.text('Ronde ${i + 1} / 10'), findsWidgets);
          await _ensureVisibleInAbx(tester, find.text('X adalah A'));
          expect(guessAButton().onPressed, isNull);

          await _scrollAndTap(tester, find.byKey(const Key('abx_slot_x')));
          await _ensureVisibleInAbx(tester, find.text('X adalah A'));
          expect(guessAButton().onPressed, isNotNull);
          expect(guessBButton().onPressed, isNotNull);

          final guessLabel = expectedTargets[i] == AbxSource.a
              ? 'X adalah A'
              : 'X adalah B';
          await _scrollAndTap(tester, find.text(guessLabel));

          if (i < 9) {
            // Ensure next round requires tapping X again.
            await _scrollAndTap(tester, find.byKey(const Key('abx_slot_a')));
          }
        }

        // Results view reveals score, p-value, filenames, and loudness delta.
        expect(find.text('Hasil Sesi'), findsOneWidget);
        expect(find.text('10 / 10'), findsOneWidget);
        expect(find.text('100.0%'), findsOneWidget);
        expect(find.text('0.0010'), findsOneWidget);
        expect(find.text('Bukti statistik kuat (p < 0,01)'), findsOneWidget);

        await _ensureVisibleInAbx(
          tester,
          find.textContaining('secret_master.flac'),
        );
        expect(find.textContaining('secret_master.flac'), findsOneWidget);
        expect(find.textContaining('0.85 LU'), findsOneWidget);
        await _ensureVisibleInAbx(
          tester,
          find.text('Rincian Per Ronde (10 ronde)'),
        );
        expect(find.text('Rincian Per Ronde (10 ronde)'), findsOneWidget);

        await _scrollAndTap(tester, find.text('Salin Laporan'));
        expect(copiedText, contains('Skor: 10 / 10 (100.0%)'));
        expect(copiedText, contains('secret_master.flac'));
        expect(find.text('Laporan ABX disalin ke clipboard.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('abort discards partial score and cleans up temp media', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final player = FakeAbxAudioPlayer();
    final prep = _FakeAbxPrepService();
    final controller = AbxSessionController(random: Random(9));
    addTearDown(() async {
      await player.dispose();
      await controller.dispose();
    });

    picker.queue.add(
      FilePickerResult([
        PlatformFile(name: 'a.flac', size: 100, path: 'C:/music/a.flac'),
      ]),
    );
    picker.queue.add(
      FilePickerResult([
        PlatformFile(name: 'b.mp3', size: 100, path: 'C:/music/b.mp3'),
      ]),
    );

    await tester.pumpWidget(
      _buildTestApp(player: player, prep: prep, controller: controller),
    );
    await tester.tap(find.text('ABX Test'));
    await tester.pumpAndSettle();

    await _scrollAndTap(tester, find.text('Pilih File A'));
    await _scrollAndTap(tester, find.text('Pilih File B'));
    await _scrollAndTap(tester, find.text('Mulai Tes ABX'));

    // Play X and answer 2 rounds.
    await tester.tap(find.text('Putar'));
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const Key('abx_slot_x')));
      await tester.pump();
      await tester.tap(find.text('X adalah A'));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Hentikan Tes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hentikan'));
    await tester.pumpAndSettle();

    expect(find.text('Dihentikan'), findsOneWidget);
    expect(find.text('Hasil Sesi'), findsNothing);
    expect(find.textContaining('p-value'), findsNothing);
    expect(player.unloadCount, greaterThanOrEqualTo(1));
    expect(prep.cleanedDirs, contains('/tmp/audiophile_toolkit_abx_fake'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('auto-pauses active playback when switching away from ABX Test', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final player = FakeAbxAudioPlayer();
    final prep = _FakeAbxPrepService();
    final controller = AbxSessionController(random: Random(11));
    addTearDown(() async {
      await player.dispose();
      await controller.dispose();
    });

    picker.queue.add(
      FilePickerResult([
        PlatformFile(name: 'a.flac', size: 100, path: 'C:/music/a.flac'),
      ]),
    );

    await tester.pumpWidget(
      _buildTestApp(player: player, prep: prep, controller: controller),
    );
    await tester.tap(find.text('ABX Test'));
    await tester.pumpAndSettle();

    await _scrollAndTap(tester, find.text('Uji Cepat dari 1 File'));
    await _scrollAndTap(tester, find.text('Pilih File Sumber'));
    await _scrollAndTap(tester, find.text('Mulai Tes ABX'));

    await tester.tap(find.text('Putar'));
    await tester.pump();
    expect(player.currentState.isPlaying, isTrue);

    await tester.tap(find.text('Inspector'));
    await tester.pumpAndSettle();
    expect(player.currentState.isPlaying, isFalse);
    expect(player.pauseCount, greaterThanOrEqualTo(1));

    await tester.tap(find.text('ABX Test'));
    await tester.pumpAndSettle();
    expect(find.text('Ronde 1 / 16'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
