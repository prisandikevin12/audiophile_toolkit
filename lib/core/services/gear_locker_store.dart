import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/gear_models.dart';

class GearLockerData {
  const GearLockerData({
    this.customItems = const [],
    this.savedRigs = const [],
  });

  final List<GearItem> customItems;
  final List<RigSetup> savedRigs;

  GearLockerData copyWith({
    List<GearItem>? customItems,
    List<RigSetup>? savedRigs,
  }) {
    return GearLockerData(
      customItems: customItems ?? this.customItems,
      savedRigs: savedRigs ?? this.savedRigs,
    );
  }
}

class GearLockerLoadResult {
  const GearLockerLoadResult({
    required this.data,
    this.recoveredFromCorruption = false,
    this.warning,
  });

  final GearLockerData data;
  final bool recoveredFromCorruption;
  final String? warning;
}

class GearPackImportResult {
  const GearPackImportResult({
    required this.addedItems,
    required this.skippedItems,
    required this.addedRigs,
    required this.skippedRigs,
    required this.warnings,
    required this.mergedData,
  });

  final int addedItems;
  final int skippedItems;
  final int addedRigs;
  final int skippedRigs;
  final List<String> warnings;
  final GearLockerData mergedData;
}

class GearLockerStore {
  static const int currentSchemaVersion = 1;
  static const String packType = 'audiophile_toolkit_rig_pack';

  GearLockerStore({
    File? storageFile,
    Map<String, String>? environment,
    bool? isWindows,
  }) : storageFile =
           storageFile ??
           resolveDefaultStorageFile(
             environment: environment,
             isWindows: isWindows,
           );

  final File storageFile;

  static File resolveDefaultStorageFile({
    Map<String, String>? environment,
    bool? isWindows,
  }) {
    final env = environment ?? Platform.environment;
    final windows = isWindows ?? Platform.isWindows;

    if (windows) {
      final appData = env['APPDATA']?.trim();
      if (appData != null && appData.isNotEmpty) {
        return File(p.join(appData, 'AudiophileToolkit', 'gear_locker.json'));
      }
      final userProfile = env['USERPROFILE']?.trim();
      if (userProfile != null && userProfile.isNotEmpty) {
        return File(
          p.join(userProfile, '.audiophile_toolkit', 'gear_locker.json'),
        );
      }
      return File(p.join(Directory.current.path, 'gear_locker.json'));
    }

    final xdgConfig = env['XDG_CONFIG_HOME']?.trim();
    if (xdgConfig != null && xdgConfig.isNotEmpty) {
      return File(p.join(xdgConfig, 'audiophile_toolkit', 'gear_locker.json'));
    }
    final home = env['HOME']?.trim();
    if (home != null && home.isNotEmpty) {
      return File(
        p.join(home, '.config', 'audiophile_toolkit', 'gear_locker.json'),
      );
    }
    return File(p.join(Directory.current.path, 'gear_locker.json'));
  }

  Future<GearLockerLoadResult> load() async {
    if (!await storageFile.exists()) {
      return const GearLockerLoadResult(data: GearLockerData());
    }

    try {
      final raw = await storageFile.readAsString();
      if (raw.trim().isEmpty) {
        return const GearLockerLoadResult(data: GearLockerData());
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Root JSON bukan objek.');
      }
      final version = decoded['schemaVersion'] as int?;
      if (version == null || version > currentSchemaVersion) {
        throw FormatException('Versi skema Locker tidak didukung: $version');
      }

      final rawItems = decoded['customItems'];
      final rawRigs = decoded['savedRigs'];
      if (rawItems is! List<dynamic> || rawRigs is! List<dynamic>) {
        throw const FormatException('Field customItems/savedRigs bukan array.');
      }

      final items = rawItems
          .map((e) => GearItem.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      final rigs = rawRigs
          .map((e) => RigSetup.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);

      return GearLockerLoadResult(
        data: GearLockerData(customItems: items, savedRigs: rigs),
      );
    } catch (e) {
      await _backupCorruptedFile();
      return GearLockerLoadResult(
        data: const GearLockerData(),
        recoveredFromCorruption: true,
        warning:
            'File Gear Locker rusak dan dicadangkan ke ${storageFile.path}.corrupt ($e).',
      );
    }
  }

  Future<void> save(GearLockerData data) async {
    await storageFile.parent.create(recursive: true);
    final payload = {
      'schemaVersion': currentSchemaVersion,
      'customItems': [for (final item in data.customItems) item.toJson()],
      'savedRigs': [for (final rig in data.savedRigs) rig.toJson()],
    };
    const encoder = JsonEncoder.withIndent('  ');
    final encoded = '${encoder.convert(payload)}\n';

    final tmpFile = File('${storageFile.path}.tmp');
    try {
      await tmpFile.writeAsString(encoded, flush: true);
      if (await storageFile.exists()) {
        await storageFile.delete();
      }
      await tmpFile.rename(storageFile.path);
    } catch (_) {
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<GearLockerData> upsertCustomItem(GearItem item) async {
    final loaded = await load();
    final enforced = item.copyWith(isCustom: true);
    final items = List<GearItem>.of(loaded.data.customItems);
    final idx = items.indexWhere((e) => e.id == enforced.id);
    if (idx >= 0) {
      items[idx] = enforced;
    } else {
      items.add(enforced);
    }
    final next = loaded.data.copyWith(
      customItems: List<GearItem>.unmodifiable(items),
    );
    await save(next);
    return next;
  }

  Future<GearLockerData> duplicateCatalogItem(
    GearItem source, {
    required String newId,
    String? newModel,
  }) async {
    final copy = source.copyWith(
      id: newId,
      model: newModel ?? '${source.model} (Loker)',
      isCustom: true,
      catalogOriginId: source.catalogOriginId ?? source.id,
    );
    return upsertCustomItem(copy);
  }

  Future<GearLockerData> deleteCustomItem(String itemId) async {
    final loaded = await load();
    final remaining = loaded.data.customItems
        .where((e) => e.id != itemId)
        .toList(growable: false);
    final next = loaded.data.copyWith(customItems: remaining);
    await save(next);
    return next;
  }

  Future<GearLockerData> upsertRig(RigSetup rig) async {
    final loaded = await load();
    final rigs = List<RigSetup>.of(loaded.data.savedRigs);
    final idx = rigs.indexWhere((r) => r.id == rig.id);
    if (idx >= 0) {
      rigs[idx] = rig;
    } else {
      rigs.add(rig);
    }
    final next = loaded.data.copyWith(
      savedRigs: List<RigSetup>.unmodifiable(rigs),
    );
    await save(next);
    return next;
  }

  Future<GearLockerData> deleteRig(String rigId) async {
    final loaded = await load();
    final remaining = loaded.data.savedRigs
        .where((r) => r.id != rigId)
        .toList(growable: false);
    final next = loaded.data.copyWith(savedRigs: remaining);
    await save(next);
    return next;
  }

  String exportPackJson({
    List<GearItem> customItems = const [],
    List<RigSetup> savedRigs = const [],
    DateTime? exportedAt,
  }) {
    final payload = {
      'schemaVersion': currentSchemaVersion,
      'packType': packType,
      'exportedAt': (exportedAt ?? DateTime.now()).toUtc().toIso8601String(),
      'customItems': [
        for (final item in customItems) item.copyWith(isCustom: true).toJson(),
      ],
      'savedRigs': [for (final rig in savedRigs) rig.toJson()],
    };
    const encoder = JsonEncoder.withIndent('  ');
    return '${encoder.convert(payload)}\n';
  }

  Future<GearPackImportResult> importPackJson(
    String rawJson, {
    bool keepDuplicatesAsCopy = false,
  }) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Pack JSON tidak valid (root bukan objek).');
    }
    final version = decoded['schemaVersion'] as int?;
    if (version == null || version > currentSchemaVersion) {
      throw FormatException('Versi skema pack tidak didukung: $version');
    }
    final rawPackType = decoded['packType'] as String?;
    if (rawPackType != null && rawPackType != packType) {
      throw FormatException('Tipe pack tidak dikenal: $rawPackType');
    }

    final rawItems = decoded['customItems'] as List<dynamic>? ?? const [];
    final rawRigs = decoded['savedRigs'] as List<dynamic>? ?? const [];

    final loaded = await load();
    final nextItems = List<GearItem>.of(loaded.data.customItems);
    final nextRigs = List<RigSetup>.of(loaded.data.savedRigs);
    final existingItemIds = {for (final item in nextItems) item.id};
    final existingRigIds = {for (final rig in nextRigs) rig.id};
    final remappedItemIds = <String, String>{};
    final warnings = <String>[];

    var addedItems = 0;
    var skippedItems = 0;
    var addedRigs = 0;
    var skippedRigs = 0;
    var copySeq = 1;

    for (var i = 0; i < rawItems.length; i++) {
      try {
        final item = GearItem.fromJson(
          rawItems[i] as Map<String, dynamic>,
        ).copyWith(isCustom: true);
        if (item.id.trim().isEmpty || item.model.trim().isEmpty) {
          warnings.add('Item #${i + 1}: ID atau nama model kosong, dilewati.');
          skippedItems++;
          continue;
        }
        if (existingItemIds.contains(item.id)) {
          if (!keepDuplicatesAsCopy) {
            skippedItems++;
            continue;
          }
          var candidateId = '${item.id}_impor_$copySeq';
          while (existingItemIds.contains(candidateId)) {
            copySeq++;
            candidateId = '${item.id}_impor_$copySeq';
          }
          copySeq++;
          remappedItemIds[item.id] = candidateId;
          nextItems.add(
            item.copyWith(id: candidateId, model: '${item.model} (Impor)'),
          );
          existingItemIds.add(candidateId);
          addedItems++;
        } else {
          nextItems.add(item);
          existingItemIds.add(item.id);
          addedItems++;
        }
      } catch (e) {
        warnings.add('Item #${i + 1} rusak dan dilewati ($e).');
        skippedItems++;
      }
    }

    for (var i = 0; i < rawRigs.length; i++) {
      try {
        var rig = RigSetup.fromJson(rawRigs[i] as Map<String, dynamic>);
        if (rig.id.trim().isEmpty || rig.name.trim().isEmpty) {
          warnings.add('Rig #${i + 1}: ID atau nama rig kosong, dilewati.');
          skippedRigs++;
          continue;
        }
        rig = rig.copyWith(
          dacAmpId: remappedItemIds[rig.dacAmpId] ?? rig.dacAmpId,
          cableId: remappedItemIds[rig.cableId] ?? rig.cableId,
          transducerId: remappedItemIds[rig.transducerId] ?? rig.transducerId,
          eartipFilterId:
              remappedItemIds[rig.eartipFilterId] ?? rig.eartipFilterId,
        );
        if (existingRigIds.contains(rig.id)) {
          if (!keepDuplicatesAsCopy) {
            skippedRigs++;
            continue;
          }
          var candidateId = '${rig.id}_impor_$copySeq';
          while (existingRigIds.contains(candidateId)) {
            copySeq++;
            candidateId = '${rig.id}_impor_$copySeq';
          }
          copySeq++;
          nextRigs.add(
            rig.copyWith(id: candidateId, name: '${rig.name} (Impor)'),
          );
          existingRigIds.add(candidateId);
          addedRigs++;
        } else {
          nextRigs.add(rig);
          existingRigIds.add(rig.id);
          addedRigs++;
        }
      } catch (e) {
        warnings.add('Rig #${i + 1} rusak dan dilewati ($e).');
        skippedRigs++;
      }
    }

    final merged = GearLockerData(
      customItems: List<GearItem>.unmodifiable(nextItems),
      savedRigs: List<RigSetup>.unmodifiable(nextRigs),
    );
    await save(merged);

    return GearPackImportResult(
      addedItems: addedItems,
      skippedItems: skippedItems,
      addedRigs: addedRigs,
      skippedRigs: skippedRigs,
      warnings: List<String>.unmodifiable(warnings),
      mergedData: merged,
    );
  }

  Future<void> writePackFile(String path, String payload) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(payload, flush: true);
  }

  Future<String> readPackFile(String path) => File(path).readAsString();

  Future<void> _backupCorruptedFile() async {
    try {
      if (!await storageFile.exists()) return;
      final backup = File('${storageFile.path}.corrupt');
      if (await backup.exists()) {
        await backup.delete();
      }
      await storageFile.rename(backup.path);
    } catch (_) {
      // Best-effort backup; never crash during recovery.
    }
  }
}
