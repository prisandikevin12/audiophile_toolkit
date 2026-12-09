import 'dart:async';
import 'dart:io';
import 'package:audiophile_toolkit/core/models/cutoff_estimate.dart';

import 'package:audiophile_toolkit/core/models/audio_file_info.dart';
import 'package:audiophile_toolkit/core/services/audio_engine_service.dart';
import 'package:audiophile_toolkit/core/services/output_file_service.dart';
import 'package:audiophile_toolkit/features/inspector/inspector_screen.dart';
import 'package:audiophile_toolkit/main.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late _RecordingFilePicker picker;

  setUp(() {
    picker = _RecordingFilePicker();
    FilePicker.platform = picker;
  });
  tearDown(FilePickerIO.registerWith);

  testWidgets(
    'Inspector header stays visible after results scroll and resize',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      picker.result = FilePickerResult([
        PlatformFile(
          name: 'source.flac',
          size: 12,
          path: 'C:/music/source.flac',
        ),
      ]);
      final engine = _TestAudioEngine()
        ..cutoff = CutoffEstimate(
          estimatedCutoffHz: 16000,
          reason: List.filled(
            20,
            'Bukti spektral untuk cuplikan aktif.',
          ).join(' '),
        );
      await tester.pumpWidget(AudiophileToolkitApp(engine: engine));
      await tester.tap(find.text('Pilih File Audio'));
      await tester.pumpAndSettle();
      final initialTop = tester.getTopLeft(find.text('Audio Inspector')).dy;
      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('Pilih File Audio').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.text('Audio Inspector')).dy, initialTop);
      await tester.binding.setSurfaceSize(const Size(420, 500));
      await tester.pumpAndSettle();
      expect(find.text('Pilih File Audio').hitTestable(), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Audio Inspector')).dy,
        greaterThanOrEqualTo(0),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final known in [true, false]) {
    testWidgets(
      'Inspector displays cutoff evidence (known: $known) and retains it across tabs',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        picker.result = FilePickerResult([
          PlatformFile(
            name: 'source.flac',
            size: 12,
            path: 'C:/music/source.flac',
          ),
        ]);
        final engine = _TestAudioEngine()
          ..cutoff = CutoffEstimate(
            estimatedCutoffHz: known ? 16000 : null,
            reason: 'Alasan bukti uji',
          );
        await tester.pumpWidget(AudiophileToolkitApp(engine: engine));
        await tester.tap(find.text('Pilih File Audio'));
        await tester.pumpAndSettle();
        expect(
          find.text(known ? 'Perkiraan cutoff: 16000 Hz' : 'Inconclusive'),
          findsOneWidget,
        );
        expect(find.text('Alasan bukti uji'), findsOneWidget);
        expect(find.text('96000 Hz'), findsOneWidget);
        await tester.tap(find.text('Converter'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Inspector'));
        await tester.pumpAndSettle();
        expect(find.text('Alasan bukti uji'), findsOneWidget);
        expect(engine.inspections, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('opens the Audio Inspector', (tester) async {
    await tester.pumpWidget(const AudiophileToolkitApp());

    expect(find.text('Audio Inspector'), findsOneWidget);
    expect(find.text('Pilih File Audio'), findsOneWidget);
  });

  testWidgets('shows the Inspector title and file button in a narrow window', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(500, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const AudiophileToolkitApp());

    expect(find.text('Audio Inspector'), findsOneWidget);
    expect(find.text('Pilih File Audio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inspector picker includes FLAC and selects one file', (
    tester,
  ) async {
    await tester.pumpWidget(const AudiophileToolkitApp());
    await tester.tap(find.text('Pilih File Audio'));
    await tester.pump();

    _expectAudioPickerOptions(picker);
  });

  testWidgets('Converter picker includes FLAC and selects one file', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const AudiophileToolkitApp());
    await tester.tap(find.text('Converter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih Sumber'));
    await tester.pump();

    _expectAudioPickerOptions(picker);
  });

  testWidgets('tabs preserve inspection, edited tags and conversion status', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    picker.result = FilePickerResult([
      PlatformFile(name: 'source.flac', size: 12, path: 'C:/music/source.flac'),
    ]);
    final engine = _TestAudioEngine();
    await tester.pumpWidget(
      AudiophileToolkitApp(engine: engine, outputFiles: _TestOutputFiles()),
    );
    await tester.tap(find.text('Pilih File Audio'));
    await tester.pumpAndSettle();
    expect(find.text('96000 Hz'), findsOneWidget);
    await tester.tap(find.text('Converter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih Sumber'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).at(0), 'Edited title');
    await tester.enterText(find.byType(EditableText).at(2), 'Edited album');
    await tester.tap(find.text('Inspector'));
    await tester.pumpAndSettle();
    expect(find.text('96000 Hz'), findsOneWidget);
    expect(engine.inspections, 2);
    await tester.tap(find.text('Converter'));
    await tester.pumpAndSettle();
    expect(find.text('Edited title'), findsOneWidget);
    expect(find.text('Edited album'), findsOneWidget);
    await tester.tap(find.text('Simpan Sebagai…'));
    await tester.pump();
    await tester.tap(find.text('Inspector'));
    await tester.pump();
    await tester.tap(find.text('Converter'));
    await tester.pump();
    expect(find.text('Mengonversi...'), findsOneWidget);
    await tester.tap(find.text('Inspector'));
    await tester.pump();
    engine.conversion.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Converter'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Selesai:'), findsOneWidget);
    expect(find.text('Edited title'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('canceling Save As does not start conversion', (tester) async {
    final engine = _TestAudioEngine();
    await _openConverter(tester, picker, engine, _TestOutputFiles());
    picker.savePath = null;
    await tester.tap(find.text('Simpan Sebagai…'));
    await tester.pumpAndSettle();
    expect(picker.saveCalls, 1);
    expect(engine.conversions, 0);
    expect(find.text('Buka Lokasi File'), findsNothing);
    expect(find.text('花になって'), findsOneWidget);
  });

  testWidgets(
    'existing output requires confirmation and cancel keeps it safe',
    (tester) async {
      final engine = _TestAudioEngine();
      await _openConverter(
        tester,
        picker,
        engine,
        _TestOutputFiles()..existing = true,
      );
      await tester.tap(find.text('Simpan Sebagai…'));
      await tester.pumpAndSettle();
      expect(find.text('Ganti file yang sudah ada?'), findsOneWidget);
      expect(engine.conversions, 0);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(engine.conversions, 0);
    },
  );

  testWidgets('explicit replace confirmation permits overwriting', (
    tester,
  ) async {
    final engine = _TestAudioEngine()..conversion.complete();
    await _openConverter(
      tester,
      picker,
      engine,
      _TestOutputFiles()..existing = true,
    );
    await tester.tap(find.text('Simpan Sebagai…'));
    await tester.pumpAndSettle();
    expect(engine.conversions, 0);
    await tester.tap(find.text('Ganti File'));
    await tester.pumpAndSettle();
    expect(engine.conversions, 1);
    expect(engine.overwrite, isTrue);
    expect(find.textContaining('Selesai:'), findsOneWidget);
  });

  testWidgets(
    'selected output and edited tags are used and location opens after success',
    (tester) async {
      final engine = _TestAudioEngine()..conversion.complete();
      final files = _TestOutputFiles();
      await _openConverter(tester, picker, engine, files);
      picker.savePath = 'C:/exports/花になって';
      await tester.enterText(find.byType(EditableText).at(0), '新しいタイトル');
      await tester.enterText(find.byType(EditableText).at(2), '新しいアルバム');
      expect(find.text('Buka Lokasi File'), findsNothing);
      await tester.tap(find.text('Simpan Sebagai…'));
      await tester.pumpAndSettle();
      expect(engine.outputPath, p.normalize('C:/exports/花になって.flac'));
      expect(engine.tags?.title, '新しいタイトル');
      expect(engine.tags?.album, '新しいアルバム');
      expect(engine.overwrite, isFalse);
      expect(picker.saveType, FileType.custom);
      expect(picker.saveExtensions, ['flac']);
      expect(picker.suggestedName, 'source_converted.flac');
      await tester.tap(find.text('Buka Lokasi File'));
      await tester.pumpAndSettle();
      expect(files.revealed, engine.outputPath);
    },
  );

  testWidgets('source file cannot be selected as output', (tester) async {
    final engine = _TestAudioEngine();
    await _openConverter(tester, picker, engine, _TestOutputFiles());
    picker.savePath = 'C:/music/source.flac';
    await tester.tap(find.text('Simpan Sebagai…'));
    await tester.pumpAndSettle();
    expect(engine.conversions, 0);
    expect(find.textContaining('file sumber tetap aman'), findsOneWidget);
  });

  testWidgets('failed conversion shows error without output location action', (
    tester,
  ) async {
    final engine = _TestAudioEngine()..failConversion = true;
    await _openConverter(tester, picker, engine, _TestOutputFiles());
    await tester.tap(find.text('Simpan Sebagai…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gagal konversi:'), findsOneWidget);
    expect(find.text('Buka Lokasi File'), findsNothing);
    expect(find.text('Simpan Sebagai…'), findsOneWidget);
  });

  testWidgets('Inspector shows populated Metadata Tags card on narrow window', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    picker.result = FilePickerResult([
      PlatformFile(name: 'tagged.flac', size: 12, path: 'C:/music/tagged.flac'),
    ]);
    final engine = _TestAudioEngine()
      ..inspectedTags = const AudioMetadataTags(
        title: '花になって',
        artist: '緑黄色社会',
        album: 'ピンクブルー',
        albumArtist: 'Ryokuoushoku Shakai',
        track: '3/12',
        year: '2023',
        genre: 'J-Pop',
      );
    await tester.pumpWidget(AudiophileToolkitApp(engine: engine));
    await tester.tap(find.text('Pilih File Audio'));
    await tester.pumpAndSettle();

    final inspectorScrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('J-Pop'),
      200,
      scrollable: inspectorScrollable,
    );

    expect(find.text('Metadata Tags'), findsOneWidget);
    expect(find.text('花になって'), findsOneWidget);
    expect(find.text('緑黄色社会'), findsOneWidget);
    expect(find.text('ピンクブルー'), findsOneWidget);
    expect(find.text('Ryokuoushoku Shakai'), findsOneWidget);
    expect(find.text('3/12'), findsOneWidget);
    expect(find.text('2023'), findsOneWidget);
    expect(find.text('J-Pop'), findsOneWidget);
    expect(find.text('Tidak ada metadata tag pada file ini.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inspector shows empty state when no metadata tags exist', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    picker.result = FilePickerResult([
      PlatformFile(name: 'raw.wav', size: 12, path: 'C:/music/raw.wav'),
    ]);
    final engine = _TestAudioEngine()
      ..inspectedTags = const AudioMetadataTags();
    await tester.pumpWidget(AudiophileToolkitApp(engine: engine));
    await tester.tap(find.text('Pilih File Audio'));
    await tester.pumpAndSettle();

    final inspectorScrollable = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Tidak ada metadata tag pada file ini.'),
      200,
      scrollable: inspectorScrollable,
    );

    expect(find.text('Metadata Tags'), findsOneWidget);
    expect(find.text('Tidak ada metadata tag pada file ini.'), findsOneWidget);
    expect(find.text('Title'), findsNothing);
    expect(find.text('Genre'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Converter pre-fills all metadata fields and submits edits', (
    tester,
  ) async {
    final engine = _TestAudioEngine()
      ..inspectedTags = const AudioMetadataTags(
        title: '花になって',
        artist: '緑黄色社会',
        album: 'ピンクブルー',
        albumArtist: 'Original Album Artist',
        track: '3',
        year: '2023',
        genre: 'J-Pop',
      )
      ..conversion.complete();
    await _openConverter(tester, picker, engine, _TestOutputFiles());

    expect(find.text('花になって'), findsOneWidget);
    expect(find.text('緑黄色社会'), findsOneWidget);
    expect(find.text('ピンクブルー'), findsOneWidget);
    expect(find.text('Original Album Artist'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('2023'), findsOneWidget);
    expect(find.text('J-Pop'), findsOneWidget);

    await tester.enterText(
      find.byType(EditableText).at(3),
      'Edited Album Artist',
    );
    await tester.enterText(find.byType(EditableText).at(4), '04/12');
    await tester.enterText(find.byType(EditableText).at(5), '2024');
    await tester.enterText(find.byType(EditableText).at(6), 'City Pop');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Simpan Sebagai…'));
    await tester.tap(find.text('Simpan Sebagai…'));
    await tester.pumpAndSettle();

    expect(engine.conversions, 1);
    expect(engine.tags?.title, '花になって');
    expect(engine.tags?.artist, '緑黄色社会');
    expect(engine.tags?.album, 'ピンクブルー');
    expect(engine.tags?.albumArtist, 'Edited Album Artist');
    expect(engine.tags?.track, '04/12');
    expect(engine.tags?.year, '2024');
    expect(engine.tags?.genre, 'City Pop');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Batch Queue adds multiple files, warns on lossy-to-lossless, shows Done/Skipped/Failed and opens output folder',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = _TestAudioEngine()
        ..conversion.complete()
        ..codecsByPath = {
          'C:/music/good.flac': 'flac',
          'C:/music/existing.mp3': 'mp3',
          'C:/music/broken.wav': 'pcm_s16le',
        }
        ..failingPaths = {'C:/music/broken.wav'};
      final files = _TestOutputFiles()
        ..existingPaths = {p.normalize(p.absolute('C:/exports/existing.flac'))};
      picker
        ..directoryPath = 'C:/exports'
        ..result = FilePickerResult([
          PlatformFile(name: 'good.flac', size: 10, path: 'C:/music/good.flac'),
          PlatformFile(
            name: 'existing.mp3',
            size: 10,
            path: 'C:/music/existing.mp3',
          ),
          PlatformFile(
            name: 'broken.wav',
            size: 10,
            path: 'C:/music/broken.wav',
          ),
          PlatformFile(name: 'good.flac', size: 10, path: 'C:/music/good.flac'),
        ]);

      await tester.pumpWidget(
        AudiophileToolkitApp(engine: engine, outputFiles: files),
      );
      await tester.tap(find.text('Converter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batch Queue'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tambah File'));
      await tester.pumpAndSettle();
      expect(picker.allowMultiple, isTrue);
      expect(find.text('good.flac'), findsOneWidget);
      expect(find.text('existing.mp3'), findsOneWidget);
      expect(find.text('broken.wav'), findsOneWidget);
      expect(
        find.textContaining('1 file dalam antrean berformat lossy'),
        findsOneWidget,
      );
      expect(find.text('Lossy'), findsOneWidget);

      await tester.tap(find.text('Pilih Folder Output'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mulai Batch'));
      await tester.pumpAndSettle();

      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(find.textContaining('Progres: 3 / 3'), findsOneWidget);
      expect(engine.conversions, 2);
      expect(engine.overwrite, isFalse);

      await tester.tap(find.text('Buka Folder Output'));
      await tester.pumpAndSettle();
      expect(files.openedDirectory, p.normalize(p.absolute('C:/exports')));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Batch Queue preserves state across tabs, supports remove/clear, and works on narrow windows',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = _TestAudioEngine()..conversion.complete();
      picker.result = FilePickerResult([
        PlatformFile(
          name: 'single.flac',
          size: 10,
          path: 'C:/music/single.flac',
        ),
      ]);

      await tester.pumpWidget(
        AudiophileToolkitApp(engine: engine, outputFiles: _TestOutputFiles()),
      );
      await tester.tap(find.text('Converter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih Sumber'));
      await tester.pumpAndSettle();
      expect(find.textContaining('single.flac'), findsOneWidget);
      expect(tester.takeException(), isNull);

      picker.result = FilePickerResult([
        PlatformFile(name: 'a.flac', size: 10, path: 'C:/music/a.flac'),
        PlatformFile(name: 'b.flac', size: 10, path: 'C:/music/b.flac'),
      ]);
      await tester.tap(find.text('Batch Queue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tambah File'));
      await tester.pumpAndSettle();
      final batchScrollable = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text('b.flac'),
        200,
        scrollable: batchScrollable,
      );
      expect(find.text('a.flac'), findsOneWidget);
      expect(find.text('b.flac'), findsOneWidget);

      // Switch to Inspector and back: batch queue must persist via IndexedStack.
      await tester.tap(find.text('Inspector'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Converter'));
      await tester.pumpAndSettle();
      expect(find.text('a.flac'), findsOneWidget);
      expect(find.text('b.flac'), findsOneWidget);

      // Remove one item, then clear queue.
      await tester.ensureVisible(find.byTooltip('Hapus dari antrean').first);
      await tester.tap(find.byTooltip('Hapus dari antrean').first);
      await tester.pumpAndSettle();
      expect(find.text('a.flac'), findsNothing);
      expect(find.text('b.flac'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Kosongkan Antrean'),
        -200,
        scrollable: batchScrollable,
      );
      await tester.tap(find.text('Kosongkan Antrean'));
      await tester.pumpAndSettle();
      expect(find.text('b.flac'), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('Belum ada file dalam antrean'),
        200,
        scrollable: batchScrollable,
      );
      expect(
        find.textContaining('Belum ada file dalam antrean'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Inspector shows file stats, opens spectrogram zoom lightbox, saves spectrogram, copies summary, and opens in Converter',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = Directory.systemTemp.createTempSync('inspector-polish-');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final specPng = File(p.join(tempDir.path, 'spec.png'))
        ..writeAsBytesSync(_tinyPngBytes);
      final savedSpecPath = p.join(tempDir.path, 'exported_spec.png');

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
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      picker
        ..result = FilePickerResult([
          PlatformFile(
            name: 'master_track.flac',
            size: 5242880,
            path: 'C:/music/master_track.flac',
          ),
        ])
        ..savePath = savedSpecPath;

      final engine = _TestAudioEngine()
        ..bitrateBps = 2850000
        ..fileSizeBytes = 5242880
        ..durationMs = 245500
        ..spectrogramFixturePath = specPng.path
        ..cutoff = const CutoffEstimate(
          estimatedCutoffHz: 16750,
          reason: 'Penurunan energi teramati.',
        )
        ..inspectedTags = const AudioMetadataTags(
          title: '花になって',
          artist: '緑黄色社会',
          album: 'ピンクブルー',
          year: '2023',
        );

      await tester.pumpWidget(
        AudiophileToolkitApp(engine: engine, outputFiles: _TestOutputFiles()),
      );
      await tester.tap(find.text('Pilih File Audio'));
      await tester.pumpAndSettle();

      expect(find.text('master_track.flac'), findsOneWidget);
      expect(find.text('04:05'), findsOneWidget);
      expect(find.text('2850 kbps'), findsOneWidget);
      expect(find.text('5.00 MB'), findsOneWidget);
      expect(find.text('Durasi'), findsOneWidget);
      expect(find.text('Ukuran File'), findsOneWidget);
      expect(
        find.byTooltip('Total panjang waktu pemutaran audio.'),
        findsOneWidget,
      );

      // Copy summary to clipboard.
      await tester.tap(find.text('Salin Ringkasan'));
      await tester.pumpAndSettle();
      expect(copiedClipboardText, contains('Ringkasan Cepat'));
      expect(copiedClipboardText, contains('File: master_track.flac'));
      expect(copiedClipboardText, contains('2850 kbps'));
      expect(copiedClipboardText, contains('04:05'));
      expect(copiedClipboardText, contains('5.00 MB'));
      expect(copiedClipboardText, contains('Perkiraan Cutoff: 16750 Hz'));
      expect(copiedClipboardText, contains('Title: 花になって'));
      expect(
        find.text('Ringkasan teknis disalin ke clipboard.'),
        findsOneWidget,
      );

      // Save spectrogram PNG copy safely.
      await tester.tap(find.text('Simpan Spektrogram'));
      await tester.pumpAndSettle();
      expect(File(savedSpecPath).existsSync(), isTrue);

      // Open and close zoomable spectrogram lightbox dialog.
      final inspectorScrollable = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Klik spektrogram untuk memperbesar (zoom).'),
        250,
        scrollable: inspectorScrollable,
      );
      final spectrogramImage = find
          .descendant(
            of: find.byType(InspectorScreen),
            matching: find.byType(Image),
          )
          .first;
      await tester.ensureVisible(spectrogramImage);
      await tester.pumpAndSettle();
      await tester.tap(spectrogramImage);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('Spektrogram — master_track.flac'), findsOneWidget);
      await tester.tap(find.byTooltip('Perbesar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);

      // Jump directly to Converter with pre-loaded file and metadata.
      await tester.drag(find.byType(ListView).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Buka di Converter'));
      await tester.tap(find.text('Buka di Converter'));
      await tester.pumpAndSettle();
      expect(find.textContaining('C:/music/master_track.flac'), findsOneWidget);
      expect(find.text('Simpan Sebagai…'), findsOneWidget);
      expect(engine.inspections, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Converter shows bitrate options only for MP3/Opus and fits 420x600 window without overflow',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final engine = _TestAudioEngine()..conversion.complete();
      picker.result = FilePickerResult([
        PlatformFile(
          name: 'source.flac',
          size: 12,
          path: 'C:/music/source.flac',
        ),
      ]);

      await tester.pumpWidget(
        AudiophileToolkitApp(engine: engine, outputFiles: _TestOutputFiles()),
      );
      await tester.tap(find.text('Converter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih Sumber'));
      await tester.pumpAndSettle();

      // Hidden for default lossless FLAC.
      expect(find.byKey(const ValueKey('single_bitrate_mp3')), findsNothing);
      expect(find.text('Bitrate / Kualitas'), findsNothing);

      // Switch to MP3 -> bitrate selector appears with 320 kbps default.
      await tester.tap(find.byKey(const ValueKey('single_format_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MP3').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('single_bitrate_mp3')), findsOneWidget);
      expect(find.text('320 kbps'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('single_bitrate_mp3')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('192 kbps').last);
      await tester.pumpAndSettle();

      final converterScrollable = find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Simpan Sebagai…'),
        200,
        scrollable: converterScrollable,
      );
      await tester.tap(find.text('Simpan Sebagai…'));
      await tester.pumpAndSettle();
      expect(engine.bitrateKbps, 192);

      // Switch back to WAV (lossless) -> bitrate selector disappears.
      await tester.drag(find.byType(ListView).last, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('single_format_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WAV (PCM)').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('single_bitrate_mp3')), findsNothing);
      expect(find.text('Bitrate / Kualitas'), findsNothing);

      // Switch to Batch Queue and verify Opus bitrate selector fits narrow window.
      await tester.tap(find.text('Batch Queue'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('batch_bitrate_opus')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('batch_format_flac')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Opus').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('batch_bitrate_opus')), findsOneWidget);
      expect(find.text('192 kbps'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty states render cleanly on narrow 420x600 and standard 1280x800 windows with working CTAs',
    (tester) async {
      for (final size in const [Size(420, 600), Size(1280, 800)]) {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        picker.calls = 0;
        await tester.pumpWidget(
          AudiophileToolkitApp(
            key: ValueKey(size),
            engine: _TestAudioEngine(),
            outputFiles: _TestOutputFiles(),
          ),
        );
        await tester.pumpAndSettle();

        // Inspector empty state + working CTA.
        expect(
          find.text('Belum ada file audio yang diperiksa'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Buka File untuk Diperiksa'));
        await tester.tap(find.text('Buka File untuk Diperiksa'));
        await tester.pump();
        expect(picker.calls, 1);

        // Converter Single File empty state + working CTA.
        await tester.tap(find.text('Converter'));
        await tester.pumpAndSettle();
        expect(find.text('Pilih file audio untuk dikonversi'), findsOneWidget);
        await tester.ensureVisible(find.text('Pilih File Audio Sumber'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pilih File Audio Sumber'));
        await tester.pump();
        expect(picker.calls, 2);

        // Converter Batch Queue empty state + working CTA.
        await tester.tap(find.text('Batch Queue'));
        await tester.pumpAndSettle();
        final batchScrollable = find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Pilih Beberapa File Audio'),
          200,
          scrollable: batchScrollable,
        );
        await tester.ensureVisible(find.text('Pilih Beberapa File Audio'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pilih Beberapa File Audio'));
        await tester.pump();
        expect(picker.calls, 3);
        expect(picker.allowMultiple, isTrue);
        expect(tester.takeException(), isNull);
      }
    },
  );
}

Future<void> _openConverter(
  WidgetTester tester,
  _RecordingFilePicker picker,
  _TestAudioEngine engine,
  _TestOutputFiles files,
) async {
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  picker.result = FilePickerResult([
    PlatformFile(name: 'source.flac', size: 12, path: 'C:/music/source.flac'),
  ]);
  await tester.pumpWidget(
    AudiophileToolkitApp(engine: engine, outputFiles: files),
  );
  await tester.tap(find.text('Converter'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pilih Sumber'));
  await tester.pumpAndSettle();
}

void _expectAudioPickerOptions(_RecordingFilePicker picker) {
  expect(picker.calls, 1);
  expect(picker.type, FileType.custom);
  expect(picker.allowMultiple, isFalse);
  expect(picker.allowedExtensions, [
    'flac',
    'wav',
    'm4a',
    'alac',
    'aac',
    'mp3',
    'ogg',
    'opus',
    'aif',
    'aiff',
  ]);
}

class _RecordingFilePicker extends FilePicker {
  String? savePath = 'C:/exports/result.flac';
  String? directoryPath;
  int saveCalls = 0;
  FileType? saveType;
  List<String>? saveExtensions;
  String? suggestedName;
  FilePickerResult? result;
  int calls = 0;
  FileType? type;
  List<String>? allowedExtensions;
  bool? allowMultiple;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async => directoryPath;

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
    saveCalls++;
    saveType = type;
    saveExtensions = allowedExtensions;
    suggestedName = fileName;
    return savePath;
  }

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
    calls++;
    this.type = type;
    this.allowedExtensions = allowedExtensions;
    this.allowMultiple = allowMultiple;
    return result;
  }
}

class _TestAudioEngine implements AudioEngineService {
  CutoffEstimate cutoff = const CutoffEstimate(reason: 'Audio terlalu pendek.');
  AudioMetadataTags inspectedTags = const AudioMetadataTags(
    title: '花になって',
    album: '緑黄色社会',
  );
  @override
  Future<CutoffEstimate> estimateCutoff(
    AudioFileInfo info, {
    void Function(double)? onProgress,
  }) async => cutoff;
  final conversion = Completer<void>();
  int inspections = 0;
  int conversions = 0;
  String? outputPath;
  AudioMetadataTags? tags;
  bool? overwrite;
  int? bitrateKbps;
  int? bitrateBps;
  int? fileSizeBytes;
  int durationMs = 1000;
  String? spectrogramFixturePath;
  bool failConversion = false;
  Map<String, String> codecsByPath = const {};
  Set<String> failingPaths = const {};

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AudioFileInfo> inspectFile(String filePath) async {
    inspections++;
    return AudioFileInfo(
      path: filePath,
      codec: codecsByPath[filePath] ?? 'flac',
      sampleRateHz: 96000,
      bitDepth: 24,
      bitrateBps: bitrateBps,
      fileSizeBytes: fileSizeBytes,
      channels: 2,
      durationMs: durationMs,
      tags: inspectedTags,
    );
  }

  @override
  Future<String> generateSpectrogram(
    String inputPath,
    String outputImagePath,
  ) async => spectrogramFixturePath ?? outputImagePath;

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
    conversions++;
    this.outputPath = outputPath;
    tags = overrideTags;
    this.overwrite = overwrite;
    this.bitrateKbps = bitrateKbps;
    if (failConversion || failingPaths.contains(inputPath)) {
      throw StateError('Test conversion failed');
    }
    await conversion.future;
  }
}

// Valid 1x1 transparent PNG for rendering real Image.file widgets in tests.
const _tinyPngBytes = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];

class _TestOutputFiles extends OutputFileService {
  bool existing = false;
  Set<String> existingPaths = const {};
  String? revealed;
  String? openedDirectory;

  @override
  Future<bool> exists(String path) async =>
      existing ||
      existingPaths.any((e) => p.equals(e, p.normalize(p.absolute(path))));

  @override
  Future<bool> isSameFile(String source, String output) async =>
      p.equals(source, output);

  @override
  Future<void> reveal(String path) async {
    revealed = path;
  }

  @override
  Future<void> openDirectory(String directoryPath) async {
    openedDirectory = directoryPath;
  }
}
