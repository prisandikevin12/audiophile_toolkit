import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/peq_models.dart';

class PeqStoreLoadResult {
  const PeqStoreLoadResult({
    required this.profiles,
    this.recoveredFromCorruption = false,
    this.warning,
  });

  final List<PeqProfile> profiles;
  final bool recoveredFromCorruption;
  final String? warning;
}

class PeqProfileStore {
  static const int currentSchemaVersion = 1;

  PeqProfileStore({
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
        return File(p.join(appData, 'AudiophileToolkit', 'peq_profiles.json'));
      }
      final userProfile = env['USERPROFILE']?.trim();
      if (userProfile != null && userProfile.isNotEmpty) {
        return File(
          p.join(userProfile, '.audiophile_toolkit', 'peq_profiles.json'),
        );
      }
      return File(p.join(Directory.current.path, 'peq_profiles.json'));
    }

    final xdgConfig = env['XDG_CONFIG_HOME']?.trim();
    if (xdgConfig != null && xdgConfig.isNotEmpty) {
      return File(p.join(xdgConfig, 'audiophile_toolkit', 'peq_profiles.json'));
    }
    final home = env['HOME']?.trim();
    if (home != null && home.isNotEmpty) {
      return File(
        p.join(home, '.config', 'audiophile_toolkit', 'peq_profiles.json'),
      );
    }
    return File(p.join(Directory.current.path, 'peq_profiles.json'));
  }

  static List<PeqProfile> starterProfiles({DateTime? now}) {
    final ts = (now ?? DateTime.now()).toUtc();
    return [
      PeqProfile(
        id: 'starter_flat',
        name: 'Flat (Referensi)',
        preampDb: 0.0,
        bands: const [],
        source: 'Manual',
        notes: 'Profil netral tanpa perubahan EQ.',
        createdAt: ts,
        updatedAt: ts,
      ),
      PeqProfile(
        id: 'starter_warm_shelf',
        name: 'Bass Shelf Halus (+3 dB)',
        preampDb: -3.0,
        bands: const [
          PeqBand(
            id: 'band_1',
            enabled: true,
            type: PeqFilterType.lsc,
            frequencyHz: 105.0,
            gainDb: 3.0,
            q: 0.71,
          ),
        ],
        source: 'Manual',
        notes: 'Contoh low-shelf sub-bass ringan dengan preamp aman.',
        createdAt: ts,
        updatedAt: ts,
      ),
    ];
  }

  Future<PeqStoreLoadResult> loadProfiles() async {
    if (!await storageFile.exists()) {
      return const PeqStoreLoadResult(profiles: []);
    }

    try {
      final raw = await storageFile.readAsString();
      if (raw.trim().isEmpty) {
        return const PeqStoreLoadResult(profiles: []);
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Root JSON bukan objek.');
      }
      final version = decoded['schemaVersion'] as int?;
      if (version == null || version > currentSchemaVersion) {
        throw FormatException('Versi skema PEQ tidak didukung: $version');
      }
      final rawList = decoded['profiles'];
      if (rawList is! List<dynamic>) {
        throw const FormatException('Field profiles bukan array.');
      }
      final profiles = rawList
          .map((item) => PeqProfile.fromJson(item as Map<String, dynamic>))
          .toList(growable: false);
      return PeqStoreLoadResult(profiles: profiles);
    } catch (e) {
      await _backupCorruptedFile();
      return PeqStoreLoadResult(
        profiles: const [],
        recoveredFromCorruption: true,
        warning:
            'File profil PEQ rusak dan dicadangkan ke ${storageFile.path}.corrupt ($e).',
      );
    }
  }

  Future<void> saveProfiles(List<PeqProfile> profiles) async {
    await storageFile.parent.create(recursive: true);
    final payload = {
      'schemaVersion': currentSchemaVersion,
      'profiles': [for (final profile in profiles) profile.toJson()],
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

  Future<List<PeqProfile>> upsertProfile(PeqProfile profile) async {
    final loaded = await loadProfiles();
    final updated = List<PeqProfile>.of(loaded.profiles);
    final existingIdx = updated.indexWhere((p) => p.id == profile.id);
    if (existingIdx >= 0) {
      updated[existingIdx] = profile;
    } else {
      updated.add(profile);
    }
    await saveProfiles(updated);
    return List<PeqProfile>.unmodifiable(updated);
  }

  Future<List<PeqProfile>> deleteProfile(String profileId) async {
    final loaded = await loadProfiles();
    final updated = loaded.profiles
        .where((p) => p.id != profileId)
        .toList(growable: false);
    await saveProfiles(updated);
    return updated;
  }

  Future<List<PeqProfile>> duplicateProfile(
    String sourceId, {
    required String newId,
    String? newName,
    DateTime? now,
  }) async {
    final loaded = await loadProfiles();
    final source = loaded.profiles.firstWhere(
      (p) => p.id == sourceId,
      orElse: () => throw StateError('Profil PEQ tidak ditemukan: $sourceId'),
    );
    final ts = (now ?? DateTime.now()).toUtc();
    final copy = source.copyWith(
      id: newId,
      name: newName ?? '${source.name} (Salinan)',
      createdAt: ts,
      updatedAt: ts,
    );
    final updated = [...loaded.profiles, copy];
    await saveProfiles(updated);
    return List<PeqProfile>.unmodifiable(updated);
  }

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
