import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/audio_file_info.dart';
import '../../core/models/peq_models.dart';
import '../../core/services/peq_apo_codec.dart';
import '../../core/services/peq_dsp.dart';
import '../../core/services/peq_preview_service.dart';
import '../../core/services/peq_profile_store.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/theme/studio_widgets.dart';
import '../../core/utils/audio_formatters.dart';
import '../abx/abx_providers.dart';
import 'peq_curve_painter.dart';
import 'peq_providers.dart';

class PeqScreen extends ConsumerStatefulWidget {
  const PeqScreen({super.key, this.isActiveTab = true, this.onBakeInConverter});

  final bool isActiveTab;
  final VoidCallback? onBakeInConverter;

  @override
  ConsumerState<PeqScreen> createState() => _PeqScreenState();
}

class _PeqScreenState extends ConsumerState<PeqScreen> {
  static const double _wideLayoutBreakpoint = 960.0;

  late final PeqProfileStore _store;
  late final PeqPreviewService _previewService;
  late final PeqPreviewPlayer _player;

  final _leftScrollCtrl = ScrollController();
  final _rightScrollCtrl = ScrollController();
  final _singleScrollCtrl = ScrollController();

  StreamSubscription<PeqPreviewPlaybackState>? _playerSub;
  PeqPreviewPlaybackState _playbackState = const PeqPreviewPlaybackState.idle();

  List<PeqProfile> _profiles = PeqProfileStore.starterProfiles();
  late String _activeProfileId;
  Future<void>? _initialLoadFuture;
  bool _didMutateBeforeLoad = false;
  bool _didRunStaleCleanup = false;
  int _idCounter = 1;

  List<String> _importWarnings = const [];
  String? _errorMessage;

  // Live preview state.
  String? _previewSourcePath;
  AudioFileInfo? _previewSourceInfo;
  bool _useSegment = false;
  bool _loudnessMatch = true;
  final _segmentStartCtrl = TextEditingController(text: '0');
  final _segmentEndCtrl = TextEditingController(text: '25');
  bool _preparingPreview = false;
  String _prepStage = '';
  double _prepProgress = 0.0;
  int _prepGeneration = 0;
  PeqPreparedPreview? _preparedPreview;
  bool _previewDirty = false;
  bool _scrubbing = false;
  double _scrubSeconds = 0.0;

  @override
  void initState() {
    super.initState();
    _store = ref.read(peqProfileStoreProvider);
    _previewService = ref.read(peqPreviewServiceProvider);
    _player = ref.read(peqPreviewPlayerProvider);
    _activeProfileId = _profiles.first.id;
    _playbackState = _player.currentState;

    _playerSub = _player.stateStream.listen((state) {
      if (mounted) {
        setState(() {
          _playbackState = state;
          if (!_scrubbing) {
            _scrubSeconds = state.position.inMilliseconds / 1000.0;
          }
        });
      }
    });

    _initialLoadFuture = _loadProfilesFromDisk();
    if (widget.isActiveTab) {
      _scheduleStaleCleanupOnce();
      unawaited(_consumePendingHandoff());
    }
  }

  @override
  void didUpdateWidget(covariant PeqScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActiveTab &&
        !widget.isActiveTab &&
        _playbackState.isPlaying) {
      unawaited(_player.pause());
    }
    if (!oldWidget.isActiveTab && widget.isActiveTab) {
      _scheduleStaleCleanupOnce();
      unawaited(_consumePendingHandoff());
    }
  }

  Future<void> _consumePendingHandoff() async {
    final req = ref.read(pendingPeqHandoffProvider);
    if (req == null) return;

    unawaited(
      Future<void>.microtask(() {
        if (mounted) {
          ref.read(pendingPeqHandoffProvider.notifier).state = null;
        }
      }),
    );

    await (_initialLoadFuture ?? Future<void>.value());
    if (!mounted) return;

    if (req.profileId != null) {
      final loaded = await _store.loadProfiles();
      if (!mounted) return;
      final sourceList = loaded.profiles.isNotEmpty
          ? loaded.profiles
          : _profiles;
      final matchExists = sourceList.any((p) => p.id == req.profileId);
      if (matchExists) {
        setState(() {
          _didMutateBeforeLoad = true;
          _profiles = sourceList;
          _activeProfileId = req.profileId!;
          if (_preparedPreview != null) {
            _previewDirty = true;
          }
        });
      }
      return;
    }

    final newProfile = req.newProfile;
    if (newProfile != null) {
      final currentList = List<PeqProfile>.of(_profiles);
      final idx = currentList.indexWhere((p) => p.id == newProfile.id);
      if (idx >= 0) {
        currentList[idx] = newProfile;
      } else {
        currentList.add(newProfile);
      }
      await _persistProfiles(
        currentList,
        selectId: newProfile.id,
        markPreviewDirty: true,
      );
    }
  }

  @override
  void dispose() {
    _prepGeneration++;
    _playerSub?.cancel();
    _leftScrollCtrl.dispose();
    _rightScrollCtrl.dispose();
    _singleScrollCtrl.dispose();
    _segmentStartCtrl.dispose();
    _segmentEndCtrl.dispose();
    final preview = _preparedPreview;
    _preparedPreview = null;
    if (preview != null) {
      unawaited(_previewService.cleanup(preview.tempDirPath));
    }
    super.dispose();
  }

  void _scheduleStaleCleanupOnce() {
    if (_didRunStaleCleanup) return;
    _didRunStaleCleanup = true;
    unawaited(
      _previewService.cleanupStaleTempDirs().then<void>(
        (_) {},
        onError: (_) {},
      ),
    );
  }

  Future<void> _loadProfilesFromDisk() async {
    try {
      final loaded = await _store.loadProfiles();
      if (!mounted || _didMutateBeforeLoad) return;
      setState(() {
        if (loaded.profiles.isNotEmpty) {
          _profiles = loaded.profiles;
          _activeProfileId = _profiles.first.id;
        }
        if (loaded.warning != null) {
          _importWarnings = [loaded.warning!];
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal membaca profil PEQ: $e');
      }
    }
  }

  PeqProfile get _activeProfile {
    return _profiles.firstWhere(
      (p) => p.id == _activeProfileId,
      orElse: () => _profiles.first,
    );
  }

  String _nextId(String prefix) {
    final micros = DateTime.now().microsecondsSinceEpoch;
    final seq = _idCounter++;
    return '${prefix}_${micros}_$seq';
  }

  Future<void> _persistProfiles(
    List<PeqProfile> nextProfiles, {
    String? selectId,
    bool markPreviewDirty = false,
  }) async {
    _didMutateBeforeLoad = true;
    final targetId =
        selectId ??
        (nextProfiles.any((p) => p.id == _activeProfileId)
            ? _activeProfileId
            : nextProfiles.first.id);

    setState(() {
      _profiles = nextProfiles;
      _activeProfileId = targetId;
      _errorMessage = null;
      if (markPreviewDirty && _preparedPreview != null) {
        _previewDirty = true;
      }
    });

    final bakeProfile = ref.read(activeBakePeqProfileProvider);
    if (bakeProfile != null) {
      for (final p in nextProfiles) {
        if (p.id == bakeProfile.id) {
          ref.read(activeBakePeqProfileProvider.notifier).state = p;
          break;
        }
      }
    }

    try {
      await _store.saveProfiles(nextProfiles);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal menyimpan profil PEQ: $e');
      }
    }
  }

  Future<void> _updateActiveProfile(
    PeqProfile updated, {
    bool persist = true,
    bool markPreviewDirty = true,
  }) async {
    _didMutateBeforeLoad = true;
    final withTimestamp = updated.copyWith(updatedAt: DateTime.now().toUtc());
    final nextProfiles = [
      for (final p in _profiles)
        if (p.id == withTimestamp.id) withTimestamp else p,
    ];
    if (persist) {
      await _persistProfiles(
        nextProfiles,
        selectId: withTimestamp.id,
        markPreviewDirty: markPreviewDirty,
      );
      return;
    }

    setState(() {
      _profiles = nextProfiles;
      if (markPreviewDirty && _preparedPreview != null) {
        _previewDirty = true;
      }
    });
  }

  Future<void> _createNewProfile() async {
    final createdName = await showDialog<String>(
      context: context,
      builder: (context) =>
          _NewProfileDialog(initialName: 'Profil Baru ${_profiles.length + 1}'),
    );
    if (!mounted || createdName == null || createdName.isEmpty) return;

    final now = DateTime.now().toUtc();
    final profile = PeqProfile(
      id: _nextId('peq'),
      name: createdName,
      preampDb: 0.0,
      bands: const [],
      source: 'Manual',
      createdAt: now,
      updatedAt: now,
    );
    await _persistProfiles(
      [..._profiles, profile],
      selectId: profile.id,
      markPreviewDirty: true,
    );
  }

  Future<void> _duplicateActiveProfile() async {
    final active = _activeProfile;
    final now = DateTime.now().toUtc();
    final copy = active.copyWith(
      id: _nextId('peq'),
      name: '${active.name} (Salinan)',
      createdAt: now,
      updatedAt: now,
    );
    await _persistProfiles(
      [..._profiles, copy],
      selectId: copy.id,
      markPreviewDirty: true,
    );
  }

  Future<void> _editActiveProfileDetails() async {
    final active = _activeProfile;
    final details =
        await showDialog<
          ({String name, String gearName, String targetCurve, String notes})
        >(
          context: context,
          builder: (context) => _ProfileDetailsDialog(profile: active),
        );

    if (!mounted || details == null || details.name.isEmpty) return;

    await _updateActiveProfile(
      active.copyWith(
        name: details.name,
        gearName: details.gearName.isEmpty ? null : details.gearName,
        clearGearName: details.gearName.isEmpty,
        targetCurve: details.targetCurve.isEmpty ? null : details.targetCurve,
        clearTargetCurve: details.targetCurve.isEmpty,
        notes: details.notes.isEmpty ? null : details.notes,
        clearNotes: details.notes.isEmpty,
      ),
      markPreviewDirty: false,
    );
  }

  Future<void> _deleteActiveProfile() async {
    final active = _activeProfile;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Profil?'),
        content: Text(
          'Profil "${active.name}" akan dihapus permanen dari daftar lokal.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('peq_delete_confirm_btn'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    final remaining = _profiles
        .where((p) => p.id != active.id)
        .toList(growable: false);
    final nextList = remaining.isNotEmpty
        ? remaining
        : [PeqProfileStore.starterProfiles().first];
    if (ref.read(activeBakePeqProfileProvider)?.id == active.id) {
      ref.read(activeBakePeqProfileProvider.notifier).state = null;
    }
    await _persistProfiles(
      nextList,
      selectId: nextList.first.id,
      markPreviewDirty: true,
    );
  }

  Future<void> _importApoFromFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['txt'],
        allowMultiple: false,
      );
      final path = picked?.files.single.path;
      if (path == null || !mounted) return;
      final rawText = await File(path).readAsString();
      if (!mounted) return;
      final defaultName = p.basenameWithoutExtension(path).trim();
      await _applyImportedApoText(
        rawText,
        profileName: defaultName.isEmpty ? 'Impor Equalizer APO' : defaultName,
        source: 'Equalizer APO (.txt)',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal mengimpor file .txt: $e');
      }
    }
  }

  Future<void> _importApoFromPasteDialog() async {
    final pasted = await showDialog<({String name, String rawText})>(
      context: context,
      builder: (context) => const _PasteApoDialog(),
    );
    if (!mounted || pasted == null) return;
    if (pasted.rawText.trim().isEmpty) {
      setState(() => _errorMessage = 'Teks Equalizer APO masih kosong.');
      return;
    }

    await _applyImportedApoText(
      pasted.rawText,
      profileName: pasted.name.isEmpty ? 'Impor Equalizer APO' : pasted.name,
      source: 'Equalizer APO (Tempel)',
    );
  }

  Future<void> _applyImportedApoText(
    String rawText, {
    required String profileName,
    required String source,
  }) async {
    final parsed = PeqApoCodec.parse(rawText);
    if (parsed.bands.isEmpty && parsed.preampDb == 0.0) {
      setState(() {
        _importWarnings = parsed.warnings;
        _errorMessage =
            'Tidak ditemukan Preamp atau Filter PEQ yang didukung pada teks impor.';
      });
      return;
    }

    final now = DateTime.now().toUtc();
    final importedProfile = PeqProfile(
      id: _nextId('peq'),
      name: profileName,
      preampDb: parsed.preampDb.clamp(-18.0, 6.0),
      bands: parsed.bands,
      source: source,
      createdAt: now,
      updatedAt: now,
    );

    setState(() {
      _importWarnings = parsed.warnings;
    });
    await _persistProfiles(
      [..._profiles, importedProfile],
      selectId: importedProfile.id,
      markPreviewDirty: true,
    );
  }

  Future<void> _exportApoToFile() async {
    final active = _activeProfile;
    final sanitized = active.name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    final suggestedName =
        '${sanitized.isEmpty ? 'peq_profile' : sanitized}.txt';

    try {
      final outPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Simpan Profil Equalizer APO (.txt)',
        fileName: suggestedName,
        type: FileType.custom,
        allowedExtensions: const ['txt'],
      );
      if (outPath == null || !mounted) return;

      final outFile = File(outPath);
      if (await outFile.exists()) {
        if (!mounted) return;
        final replace = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Timpa File?'),
            content: Text(
              'File "${p.basename(outPath)}" sudah ada. Ganti isinya dengan profil "${active.name}"?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Timpa'),
              ),
            ],
          ),
        );
        if (!mounted || replace != true) return;
      }

      await outFile.writeAsString(PeqApoCodec.serialize(active));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Profil diekspor ke ${p.basename(outPath)}.')),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal mengekspor file .txt: $e');
      }
    }
  }

  Future<void> _copyApoToClipboard() async {
    final serialized = PeqApoCodec.serialize(_activeProfile);
    await Clipboard.setData(ClipboardData(text: serialized));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Format Equalizer APO disalin ke clipboard.'),
      ),
    );
  }

  Future<void> _addBand() async {
    final active = _activeProfile;
    final nextBand = PeqBand(
      id: _nextId('band'),
      enabled: true,
      type: PeqFilterType.pk,
      frequencyHz: 1000.0,
      gainDb: 0.0,
      q: 1.41,
    );
    await _updateActiveProfile(
      active.copyWith(bands: [...active.bands, nextBand]),
    );
  }

  Future<void> _toggleBand(int index, bool enabled) async {
    final active = _activeProfile;
    final updatedBands = [
      for (var i = 0; i < active.bands.length; i++)
        if (i == index)
          active.bands[i].copyWith(enabled: enabled)
        else
          active.bands[i],
    ];
    await _updateActiveProfile(active.copyWith(bands: updatedBands));
  }

  Future<void> _changeBandType(int index, PeqFilterType type) async {
    final active = _activeProfile;
    final updatedBands = [
      for (var i = 0; i < active.bands.length; i++)
        if (i == index)
          active.bands[i].copyWith(type: type)
        else
          active.bands[i],
    ];
    await _updateActiveProfile(active.copyWith(bands: updatedBands));
  }

  Future<void> _deleteBand(int index) async {
    final active = _activeProfile;
    final updatedBands = [
      for (var i = 0; i < active.bands.length; i++)
        if (i != index) active.bands[i],
    ];
    await _updateActiveProfile(active.copyWith(bands: updatedBands));
  }

  Future<void> _editBandDialog(int index) async {
    final active = _activeProfile;
    final band = active.bands[index];
    final updatedBand = await showDialog<PeqBand>(
      context: context,
      builder: (context) => _EditBandDialog(index: index, band: band),
    );
    if (!mounted || updatedBand == null) return;

    final updatedBands = [
      for (var i = 0; i < active.bands.length; i++)
        if (i == index) updatedBand else active.bands[i],
    ];
    await _updateActiveProfile(active.copyWith(bands: updatedBands));
  }

  Future<void> _pickPreviewAudioFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: audioFileExtensions,
        allowMultiple: false,
      );
      final path = picked?.files.single.path;
      if (path == null || !mounted) return;

      final info = await ref.read(audioEngineProvider).inspectFile(path);
      if (!mounted) return;
      final suggested = PeqPreviewSegment.suggestDefaultSegment(
        info.durationMs,
      );
      setState(() {
        _errorMessage = null;
        _previewSourcePath = path;
        _previewSourceInfo = info;
        if (suggested != null) {
          _useSegment = true;
          _segmentStartCtrl.text = _formatSecField(suggested.startMs);
          _segmentEndCtrl.text = _formatSecField(suggested.endMs);
        } else {
          _useSegment = false;
          _segmentStartCtrl.text = '0';
          _segmentEndCtrl.text = _formatSecField(info.durationMs);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal membaca file audio preview: $e');
      }
    }
  }

  String _formatSecField(int ms) {
    final sec = ms / 1000.0;
    return sec % 1 == 0 ? sec.round().toString() : sec.toStringAsFixed(1);
  }

  PeqPreviewSegment? _parseSegmentOrSetError() {
    if (!_useSegment) return null;
    final startSec = double.tryParse(
      _segmentStartCtrl.text.trim().replaceAll(',', '.'),
    );
    final endSec = double.tryParse(
      _segmentEndCtrl.text.trim().replaceAll(',', '.'),
    );
    if (startSec == null ||
        endSec == null ||
        startSec < 0 ||
        endSec <= startSec) {
      setState(() {
        _errorMessage =
            'Rentang segmen preview tidak valid (mulai >= 0 dan selesai > mulai).';
      });
      return null;
    }
    final seg = PeqPreviewSegment(
      startMs: (startSec * 1000).round(),
      endMs: (endSec * 1000).round(),
    );
    if (!seg.isValid) {
      setState(() {
        _errorMessage = 'Durasi segmen preview minimal 2 detik.';
      });
      return null;
    }
    return seg;
  }

  Future<void> _preparePreview() async {
    final sourcePath = _previewSourcePath;
    if (sourcePath == null) {
      setState(
        () => _errorMessage = 'Pilih file audio terlebih dahulu untuk preview.',
      );
      return;
    }
    final segment = _useSegment ? _parseSegmentOrSetError() : null;
    if (_useSegment && segment == null) return;

    final gen = ++_prepGeneration;
    final oldPreview = _preparedPreview;
    setState(() {
      _preparingPreview = true;
      _errorMessage = null;
      _prepStage = 'Memulai persiapan preview EQ...';
      _prepProgress = 0.05;
    });

    try {
      if (_playbackState.isLoaded) {
        await _player.unload();
      }
      if (oldPreview != null) {
        await _previewService.cleanup(oldPreview.tempDirPath);
      }

      final prepared = await _previewService.prepare(
        PeqPreviewRequest(
          sourcePath: sourcePath,
          profile: _activeProfile,
          loudnessMatch: _loudnessMatch,
          segment: segment,
        ),
        onProgress: (stage, progress) {
          if (mounted && gen == _prepGeneration) {
            setState(() {
              _prepStage = stage;
              _prepProgress = progress;
            });
          }
        },
      );

      if (!mounted || gen != _prepGeneration) {
        await _previewService.cleanup(prepared.tempDirPath);
        return;
      }

      await _player.loadPreview(
        prepared,
        initialEqEnabled: _playbackState.eqEnabled,
        loop: true,
      );

      if (!mounted || gen != _prepGeneration) {
        await _player.unload();
        await _previewService.cleanup(prepared.tempDirPath);
        return;
      }

      setState(() {
        _preparedPreview = prepared;
        _previewDirty = false;
        _preparingPreview = false;
      });
    } catch (e) {
      if (mounted && gen == _prepGeneration) {
        setState(() {
          _preparingPreview = false;
          _errorMessage = 'Gagal menyiapkan preview EQ: $e';
        });
      }
    }
  }

  void _bakeInConverter() {
    ref.read(activeBakePeqProfileProvider.notifier).state = _activeProfile;
    widget.onBakeInConverter?.call();
  }

  bool _isEditingText() {
    final primary = FocusManager.instance.primaryFocus;
    final widgetFocus = primary?.context?.widget;
    return widgetFocus is EditableText;
  }

  @override
  Widget build(BuildContext context) {
    final active = _activeProfile;
    final metrics = PeqDsp.analyzeResponse(active);
    final shortcutsActive = widget.isActiveTab && _playbackState.isLoaded;

    final body = Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Parametric EQ',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              StudioStatusPill(
                label: metrics.hasClippingRisk
                    ? 'Risiko Clipping +${metrics.peakCombinedDb.toStringAsFixed(1)} dB'
                    : '${active.activeBandCount} Band Aktif',
                icon: metrics.hasClippingRisk
                    ? Icons.warning_amber_rounded
                    : Icons.tune,
                foreground: metrics.hasClippingRisk
                    ? StudioColors.coralRed
                    : (active.activeBandCount > 0
                          ? StudioColors.accent
                          : StudioColors.textSecondary),
                background: metrics.hasClippingRisk
                    ? StudioColors.coralRedBg
                    : (active.activeBandCount > 0
                          ? StudioColors.accentTint
                          : StudioColors.neutralPillBg),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= _wideLayoutBreakpoint;
                if (isWide) {
                  return Row(
                    key: const Key('peq_wide_layout'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 11,
                        child: SingleChildScrollView(
                          key: const Key('peq_left_pane'),
                          controller: _leftScrollCtrl,
                          primary: false,
                          padding: const EdgeInsets.only(right: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              PeqCurveCard(profile: active, metrics: metrics),
                              const SizedBox(height: 12),
                              _buildPreampCard(context, active, metrics),
                              const SizedBox(height: 12),
                              _buildPreviewCard(context, active),
                              const SizedBox(height: 12),
                              _buildBakeCard(context, active),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 10,
                        child: SingleChildScrollView(
                          key: const Key('peq_right_pane'),
                          controller: _rightScrollCtrl,
                          primary: false,
                          padding: const EdgeInsets.only(right: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ..._buildFeedbackBanners(context),
                              _buildProfileLibraryCard(context, active),
                              const SizedBox(height: 12),
                              _buildBandsCard(context, active),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                }
                return SingleChildScrollView(
                  key: const Key('peq_narrow_layout'),
                  controller: _singleScrollCtrl,
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ..._buildFeedbackBanners(context),
                      _buildProfileLibraryCard(context, active),
                      const SizedBox(height: 12),
                      PeqCurveCard(profile: active, metrics: metrics),
                      const SizedBox(height: 12),
                      _buildPreampCard(context, active, metrics),
                      const SizedBox(height: 12),
                      _buildBandsCard(context, active),
                      const SizedBox(height: 12),
                      _buildPreviewCard(context, active),
                      const SizedBox(height: 12),
                      _buildBakeCard(context, active),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );

    return CallbackShortcuts(
      bindings: shortcutsActive
          ? <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.space): () {
                if (_isEditingText()) return;
                if (_playbackState.isPlaying) {
                  unawaited(_player.pause());
                } else {
                  unawaited(_player.play());
                }
              },
              const SingleActivator(LogicalKeyboardKey.keyB): () {
                if (_isEditingText()) return;
                unawaited(_player.setEqEnabled(false));
              },
              const SingleActivator(LogicalKeyboardKey.keyE): () {
                if (_isEditingText()) return;
                unawaited(_player.setEqEnabled(true));
              },
            }
          : const <ShortcutActivator, VoidCallback>{},
      child: Focus(autofocus: false, child: body),
    );
  }

  List<Widget> _buildFeedbackBanners(BuildContext context) {
    return [
      if (_errorMessage != null) ...[
        StudioErrorBanner(message: _errorMessage!),
        const SizedBox(height: 10),
      ],
      if (_importWarnings.isNotEmpty) ...[
        StudioWarningBanner(
          message:
              'Catatan Impor Equalizer APO:\n${_importWarnings.map((w) => '• $w').join('\n')}',
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => setState(() => _importWarnings = const []),
            child: const Text('Tutup Catatan'),
          ),
        ),
        const SizedBox(height: 6),
      ],
    ];
  }

  Widget _buildProfileLibraryCard(BuildContext context, PeqProfile active) {
    final hasMetadata =
        (active.gearName?.isNotEmpty ?? false) ||
        (active.targetCurve?.isNotEmpty ?? false) ||
        (active.notes?.isNotEmpty ?? false);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Pustaka Profil & Equalizer APO',
              icon: Icons.library_music_outlined,
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Profil Aktif'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  key: const Key('peq_profile_dropdown'),
                  value: active.id,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    for (final profile in _profiles)
                      DropdownMenuItem(
                        value: profile.id,
                        child: Text(
                          '${profile.name} (${profile.activeBandCount} band)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (selectedId) {
                    if (selectedId == null || selectedId == _activeProfileId) {
                      return;
                    }
                    setState(() {
                      _activeProfileId = selectedId;
                      if (_preparedPreview != null) {
                        _previewDirty = true;
                      }
                    });
                  },
                ),
              ),
            ),
            if (hasMetadata) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (active.gearName?.isNotEmpty ?? false)
                    StudioStatusPill(
                      label: 'Gear: ${active.gearName}',
                      foreground: StudioColors.sky,
                      background: StudioColors.skyBg,
                    ),
                  if (active.targetCurve?.isNotEmpty ?? false)
                    StudioStatusPill(
                      label: 'Target: ${active.targetCurve}',
                      foreground: StudioColors.accent,
                      background: StudioColors.accentTint,
                    ),
                  if (active.notes?.isNotEmpty ?? false)
                    Text(
                      active.notes!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('peq_new_profile_btn'),
                  onPressed: _createNewProfile,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Baru'),
                ),
                OutlinedButton.icon(
                  key: const Key('peq_duplicate_profile_btn'),
                  onPressed: _duplicateActiveProfile,
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Duplikat'),
                ),
                OutlinedButton.icon(
                  key: const Key('peq_rename_profile_btn'),
                  onPressed: _editActiveProfileDetails,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Ubah Detail'),
                ),
                OutlinedButton.icon(
                  key: const Key('peq_delete_profile_btn'),
                  onPressed: _deleteActiveProfile,
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Hapus'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('peq_import_file_btn'),
                  onPressed: _importApoFromFile,
                  icon: const Icon(Icons.file_open_outlined, size: 17),
                  label: const Text('Impor .txt'),
                ),
                OutlinedButton.icon(
                  key: const Key('peq_paste_apo_btn'),
                  onPressed: _importApoFromPasteDialog,
                  icon: const Icon(Icons.paste, size: 16),
                  label: const Text('Tempel .txt'),
                ),
                OutlinedButton.icon(
                  key: const Key('peq_export_file_btn'),
                  onPressed: _exportApoToFile,
                  icon: const Icon(Icons.save_alt, size: 16),
                  label: const Text('Ekspor .txt'),
                ),
                OutlinedButton.icon(
                  key: const Key('peq_copy_apo_btn'),
                  onPressed: _copyApoToClipboard,
                  icon: const Icon(Icons.content_copy, size: 16),
                  label: const Text('Salin .txt'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreampCard(
    BuildContext context,
    PeqProfile active,
    PeqResponseMetrics metrics,
  ) {
    final preampText = active.preampDb > 0
        ? '+${active.preampDb.toStringAsFixed(1)} dB'
        : '${active.preampDb.toStringAsFixed(1)} dB';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text(
                      'Preamp: $preampText',
                      style: tabularTextStyle(
                        Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const Tooltip(
                      message:
                          'Preamp menurunkan volume keseluruhan sebelum EQ agar puncak suara tidak pecah (clipping).',
                      child: Icon(
                        Icons.help_outline,
                        size: 15,
                        color: StudioColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                FilledButton.tonalIcon(
                  key: const Key('peq_auto_preamp_btn'),
                  onPressed: () => _updateActiveProfile(
                    active.copyWith(preampDb: metrics.recommendedPreampDb),
                  ),
                  icon: const Icon(Icons.auto_fix_high, size: 16),
                  label: Text(
                    'Auto Preamp (${metrics.recommendedPreampDb.toStringAsFixed(1)} dB)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Penahan volume agar puncak EQ tidak pecah (clipping).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Slider(
              key: const Key('peq_preamp_slider'),
              value: active.preampDb.clamp(-18.0, 6.0),
              min: -18.0,
              max: 6.0,
              divisions: 240,
              label: preampText,
              onChanged: (value) {
                final rounded = (value * 10).round() / 10.0;
                unawaited(
                  _updateActiveProfile(
                    active.copyWith(preampDb: rounded),
                    persist: false,
                  ),
                );
              },
              onChangeEnd: (value) {
                final rounded = (value * 10).round() / 10.0;
                unawaited(
                  _updateActiveProfile(
                    active.copyWith(preampDb: rounded),
                    persist: true,
                  ),
                );
              },
            ),
            if (metrics.hasClippingRisk) ...[
              const SizedBox(height: 8),
              StudioWarningBanner(
                key: const Key('peq_clipping_banner'),
                message:
                    'Risiko clipping digital: puncak gabungan +${metrics.peakCombinedDb.toStringAsFixed(1)} dB melebihi 0 dBFS. Klik Auto Preamp untuk menjaga headroom.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBandsCard(BuildContext context, PeqProfile active) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Text(
                  'Band Filter (${active.bands.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                FilledButton.tonalIcon(
                  key: const Key('peq_add_band_btn'),
                  onPressed: _addBand,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('Tambah Band'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Fc = titik frekuensi • Gain = kuat/lemah (dB) • Q = lebar/sempitnya lengkungan (kecil = lebar, besar = tajam).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (active.bands.isEmpty)
              Text(
                'Belum ada band filter. Klik Tambah Band atau impor preset Equalizer APO (.txt).',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (var i = 0; i < active.bands.length; i++) ...[
                _buildBandTile(context, i, active.bands[i]),
                if (i < active.bands.length - 1) const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildBandTile(BuildContext context, int index, PeqBand band) {
    final gainPrefix = band.gainDb > 0 ? '+' : '';
    final summary =
        'Fc ${band.frequencyHz.toStringAsFixed(band.frequencyHz % 1 == 0 ? 0 : 1)} Hz • '
        'Gain $gainPrefix${band.gainDb.toStringAsFixed(1)} dB • '
        'Q ${band.q.toStringAsFixed(2)}';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: StudioColors.surfaceInset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: band.isActive
              ? StudioColors.borderInput
              : StudioColors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '#${index + 1}',
                    style: tabularTextStyle(
                      Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    key: Key('peq_band_toggle_$index'),
                    value: band.enabled,
                    onChanged: (val) => _toggleBand(index, val),
                  ),
                ],
              ),
              DropdownButton<PeqFilterType>(
                key: Key('peq_band_type_$index'),
                value: band.type,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final t in PeqFilterType.values)
                    DropdownMenuItem(value: t, child: Text(t.apoCode)),
                ],
                onChanged: (val) {
                  if (val != null) _changeBandType(index, val);
                },
              ),
              Wrap(
                spacing: 4,
                children: [
                  IconButton(
                    key: Key('peq_band_edit_$index'),
                    tooltip: 'Edit parameter band',
                    icon: const Icon(Icons.tune, size: 18),
                    onPressed: () => _editBandDialog(index),
                  ),
                  IconButton(
                    key: Key('peq_band_delete_$index'),
                    tooltip: 'Hapus band',
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () => _deleteBand(index),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            summary,
            style: tabularTextStyle(
              Theme.of(context).textTheme.bodySmall?.copyWith(
                color: band.enabled
                    ? StudioColors.textPrimary
                    : StudioColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard(BuildContext context, PeqProfile active) {
    final sourcePath = _previewSourcePath;
    final info = _previewSourceInfo;
    final hasLongTrack =
        info != null &&
        info.durationMs > PeqPreviewSegment.autoSuggestThresholdMs;
    final totalMs = _playbackState.duration.inMilliseconds;
    final maxSec = totalMs > 0 ? totalMs / 1000.0 : 1.0;
    final posSec =
        (_scrubbing
                ? _scrubSeconds
                : (_playbackState.position.inMilliseconds / 1000.0))
            .clamp(0.0, maxSec);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Preview Audio (Bypass vs EQ ON)',
              icon: Icons.headphones_outlined,
            ),
            const SizedBox(height: 12),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('peq_pick_audio_btn'),
                  onPressed: _preparingPreview ? null : _pickPreviewAudioFile,
                  icon: const Icon(Icons.folder_open, size: 17),
                  label: const Text('Pilih File Preview'),
                ),
                if (sourcePath != null)
                  Text(
                    info == null
                        ? p.basename(sourcePath)
                        : '${p.basename(sourcePath)} • ${info.sampleRateHz} Hz • ${formatDuration(info.durationMs)}',
                    style: tabularTextStyle(
                      Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                else
                  Text(
                    'Belum ada file preview dipilih.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    hasLongTrack
                        ? 'Gunakan segmen loop pendek (25 dtk disarankan agar render ulang cepat)'
                        : 'Gunakan segmen loop pendek (opsional)',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Switch(
                  key: const Key('peq_segment_toggle'),
                  value: _useSegment,
                  onChanged: _preparingPreview
                      ? null
                      : (v) => setState(() => _useSegment = v),
                ),
              ],
            ),
            if (_useSegment) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: 125,
                    child: TextField(
                      key: const Key('peq_segment_start_field'),
                      controller: _segmentStartCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Mulai (detik)',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 125,
                    child: TextField(
                      key: const Key('peq_segment_end_field'),
                      controller: _segmentEndCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Akhir (detik)',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Samakan Volume Bypass & EQ (EBU R128, redam saja)',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Switch(
                  key: const Key('peq_loudness_toggle'),
                  value: _loudnessMatch,
                  onChanged: _preparingPreview
                      ? null
                      : (v) => setState(() {
                          _loudnessMatch = v;
                          if (_preparedPreview != null) {
                            _previewDirty = true;
                          }
                        }),
                ),
              ],
            ),
            if (_previewDirty && _preparedPreview != null) ...[
              const SizedBox(height: 8),
              const StudioWarningBanner(
                message:
                    'Profil EQ berubah sejak preview terakhir. Klik Perbarui Preview untuk mendengar perubahan.',
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  key: const Key('peq_prepare_preview_btn'),
                  onPressed: (_preparingPreview || sourcePath == null)
                      ? null
                      : _preparePreview,
                  icon: Icon(
                    _preparedPreview == null ? Icons.graphic_eq : Icons.refresh,
                    size: 18,
                  ),
                  label: Text(
                    _preparedPreview == null
                        ? 'Siapkan Preview'
                        : 'Perbarui Preview',
                  ),
                ),
              ],
            ),
            if (_preparingPreview) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: _prepProgress),
              const SizedBox(height: 4),
              Text(_prepStage, style: Theme.of(context).textTheme.bodySmall),
            ],
            if (_preparedPreview != null && _playbackState.isLoaded) ...[
              const SizedBox(height: 14),
              const Divider(),
              const SizedBox(height: 12),
              if (_preparedPreview!.loudnessReport.note != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _preparedPreview!.loudnessReport.note!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              else if (_preparedPreview!.loudnessReport.applied)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Loudness disamakan (${_preparedPreview!.loudnessReport.initialDeltaLu?.toStringAsFixed(1) ?? '0.0'} LU): '
                    'Bypass ${_preparedPreview!.loudnessReport.gainADb.toStringAsFixed(1)} dB • '
                    'EQ ${_preparedPreview!.loudnessReport.gainBDb.toStringAsFixed(1)} dB',
                    style: tabularTextStyle(
                      Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildModeToggleButton(
                    key: const Key('peq_preview_bypass'),
                    label: 'Bypass',
                    selected: !_playbackState.eqEnabled,
                    onPressed: () => unawaited(_player.setEqEnabled(false)),
                  ),
                  _buildModeToggleButton(
                    key: const Key('peq_preview_eq'),
                    label: 'EQ ON',
                    selected: _playbackState.eqEnabled,
                    onPressed: () => unawaited(_player.setEqEnabled(true)),
                  ),
                  FilledButton.tonalIcon(
                    key: const Key('peq_preview_play_pause'),
                    onPressed: () {
                      if (_playbackState.isPlaying) {
                        unawaited(_player.pause());
                      } else {
                        unawaited(_player.play());
                      }
                    },
                    icon: Icon(
                      _playbackState.isPlaying ? Icons.pause : Icons.play_arrow,
                      size: 18,
                    ),
                    label: Text(_playbackState.isPlaying ? 'Jeda' : 'Putar'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Slider(
                key: const Key('peq_preview_scrubber'),
                value: posSec,
                min: 0.0,
                max: maxSec,
                onChangeStart: (_) => setState(() => _scrubbing = true),
                onChanged: (v) => setState(() => _scrubSeconds = v),
                onChangeEnd: (v) {
                  setState(() => _scrubbing = false);
                  unawaited(
                    _player.seek(Duration(milliseconds: (v * 1000).round())),
                  );
                },
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(
                    '${formatDuration((posSec * 1000).round())} / ${formatDuration(totalMs)}',
                    style: tabularTextStyle(
                      Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                  Text(
                    'Pintasan: Spasi • B Bypass • E EQ ON',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModeToggleButton({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: selected
            ? StudioColors.accentTint
            : StudioColors.surfaceInset,
        foregroundColor: selected
            ? StudioColors.accent
            : StudioColors.textPrimary,
        side: BorderSide(
          color: selected ? StudioColors.accent : StudioColors.borderInput,
          width: selected ? 1.5 : 1.0,
        ),
      ),
      child: Text(label),
    );
  }

  Widget _buildBakeCard(BuildContext context, PeqProfile active) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Terapkan ke Converter (Bake EQ)',
              icon: Icons.transform,
            ),
            const SizedBox(height: 8),
            Text(
              'Converter tetap bit-transparent secara default. Klik tombol di bawah untuk menempelkan profil "${active.name}" sebagai banner Bake PEQ yang dapat dilepas kapan saja.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const Key('peq_bake_converter_btn'),
                onPressed: _bakeInConverter,
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: const Text('Terapkan ke Converter (Bake EQ)'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewProfileDialog extends StatefulWidget {
  const _NewProfileDialog({required this.initialName});

  final String initialName;

  @override
  State<_NewProfileDialog> createState() => _NewProfileDialogState();
}

class _NewProfileDialogState extends State<_NewProfileDialog> {
  late final TextEditingController _nameCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Profil PEQ Baru'),
      content: TextField(
        key: const Key('peq_new_profile_name_field'),
        controller: _nameCtrl,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Nama Profil'),
        onSubmitted: (value) => Navigator.pop(context, value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('peq_new_profile_confirm'),
          onPressed: () => Navigator.pop(context, _nameCtrl.text.trim()),
          child: const Text('Buat'),
        ),
      ],
    );
  }
}

class _ProfileDetailsDialog extends StatefulWidget {
  const _ProfileDetailsDialog({required this.profile});

  final PeqProfile profile;

  @override
  State<_ProfileDetailsDialog> createState() => _ProfileDetailsDialogState();
}

class _ProfileDetailsDialogState extends State<_ProfileDetailsDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _gearCtrl;
  late final TextEditingController _targetCtrl;
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.profile.name);
    _gearCtrl = TextEditingController(text: widget.profile.gearName ?? '');
    _targetCtrl = TextEditingController(text: widget.profile.targetCurve ?? '');
    _notesCtrl = TextEditingController(text: widget.profile.notes ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _gearCtrl.dispose();
    _targetCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Detail Profil PEQ'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('peq_detail_name_field'),
                controller: _nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nama Profil'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('peq_detail_gear_field'),
                controller: _gearCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Gear (opsional, mis. HD 600)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('peq_detail_target_field'),
                controller: _targetCtrl,
                decoration: const InputDecoration(
                  labelText: 'Target Kurva (opsional, mis. Harman 2018)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('peq_detail_notes_field'),
                controller: _notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('peq_detail_save_btn'),
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(context, (
              name: name,
              gearName: _gearCtrl.text.trim(),
              targetCurve: _targetCtrl.text.trim(),
              notes: _notesCtrl.text.trim(),
            ));
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

class _PasteApoDialog extends StatefulWidget {
  const _PasteApoDialog();

  @override
  State<_PasteApoDialog> createState() => _PasteApoDialogState();
}

class _PasteApoDialogState extends State<_PasteApoDialog> {
  final _nameCtrl = TextEditingController(text: 'Impor Equalizer APO');
  final _textCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tempel Format Equalizer APO (.txt)'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('peq_paste_name_field'),
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Profil Baru',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('peq_paste_apo_field'),
                controller: _textCtrl,
                maxLines: 8,
                style: tabularTextStyle(Theme.of(context).textTheme.bodySmall),
                decoration: const InputDecoration(
                  labelText: 'Teks Equalizer APO / AutoEQ / Squiglink',
                  hintText:
                      'Preamp: -4.5 dB\nFilter 1: ON PK Fc 105 Hz Gain 3.5 dB Q 0.71',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('peq_paste_import_submit'),
          onPressed: () => Navigator.pop(context, (
            name: _nameCtrl.text.trim(),
            rawText: _textCtrl.text,
          )),
          child: const Text('Impor'),
        ),
      ],
    );
  }
}

class _EditBandDialog extends StatefulWidget {
  const _EditBandDialog({required this.index, required this.band});

  final int index;
  final PeqBand band;

  @override
  State<_EditBandDialog> createState() => _EditBandDialogState();
}

class _EditBandDialogState extends State<_EditBandDialog> {
  late final TextEditingController _fcCtrl;
  late final TextEditingController _gainCtrl;
  late final TextEditingController _qCtrl;
  late PeqFilterType _selectedType;
  late bool _enabled;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final band = widget.band;
    _fcCtrl = TextEditingController(
      text: band.frequencyHz.toStringAsFixed(band.frequencyHz % 1 == 0 ? 0 : 1),
    );
    _gainCtrl = TextEditingController(text: band.gainDb.toStringAsFixed(1));
    _qCtrl = TextEditingController(text: band.q.toStringAsFixed(2));
    _selectedType = band.type;
    _enabled = band.enabled;
  }

  @override
  void dispose() {
    _fcCtrl.dispose();
    _gainCtrl.dispose();
    _qCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit Band #${widget.index + 1}'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Aktifkan Band'),
                  Switch(
                    key: const Key('peq_band_dialog_enabled'),
                    value: _enabled,
                    onChanged: (v) => setState(() => _enabled = v),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              InputDecorator(
                decoration: const InputDecoration(labelText: 'Tipe Filter'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<PeqFilterType>(
                    key: const Key('peq_band_dialog_type'),
                    value: _selectedType,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      for (final t in PeqFilterType.values)
                        DropdownMenuItem(value: t, child: Text(t.label)),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedType = val);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('peq_band_dialog_fc'),
                controller: _fcCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Frekuensi Fc (20 - 20000 Hz)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('peq_band_dialog_gain'),
                controller: _gainCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Gain (-24.0 s/d +24.0 dB)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('peq_band_dialog_q'),
                controller: _qCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Q Factor (0.1 - 20.0)',
                  helperText:
                      'Lebar/sempitnya lengkungan (kecil = lebar, besar = tajam).',
                ),
              ),
              if (_validationError != null) ...[
                const SizedBox(height: 10),
                StudioErrorBanner(message: _validationError!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('peq_band_dialog_save'),
          onPressed: () {
            final fc = double.tryParse(
              _fcCtrl.text.trim().replaceAll(',', '.'),
            );
            final gain = double.tryParse(
              _gainCtrl.text.trim().replaceAll(',', '.'),
            );
            final q = double.tryParse(_qCtrl.text.trim().replaceAll(',', '.'));
            if (fc == null ||
                fc < PeqBand.minFrequencyHz ||
                fc > PeqBand.maxFrequencyHz) {
              setState(
                () => _validationError =
                    'Fc harus berada di antara 20 dan 20000 Hz.',
              );
              return;
            }
            if (gain == null ||
                gain < PeqBand.minGainDb ||
                gain > PeqBand.maxGainDb) {
              setState(
                () => _validationError =
                    'Gain harus berada di antara -24 dan +24 dB.',
              );
              return;
            }
            if (q == null || q < PeqBand.minQ || q > PeqBand.maxQ) {
              setState(
                () =>
                    _validationError = 'Q harus berada di antara 0.1 dan 20.0.',
              );
              return;
            }
            Navigator.pop(
              context,
              widget.band.copyWith(
                enabled: _enabled,
                type: _selectedType,
                frequencyHz: fc,
                gainDb: gain,
                q: q,
              ),
            );
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
