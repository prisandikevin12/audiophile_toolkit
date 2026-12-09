import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/models/gear_models.dart';
import '../../core/services/gear_catalog_service.dart';
import '../../core/services/gear_locker_store.dart';
import '../../core/services/peq_profile_store.dart';
import '../../core/services/rig_pairing_advisor.dart';
import '../../core/services/rig_peq_suggester.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/theme/studio_widgets.dart';
import '../peq/peq_providers.dart';
import 'rig_providers.dart';

extension _IterableFirstOrNull<T> on Iterable<T> {
  T? get maybeFirst => isEmpty ? null : first;
}

enum _RigMode { buildAndAudit, whatIf }

class RigScreen extends ConsumerStatefulWidget {
  const RigScreen({
    super.key,
    this.isActiveTab = true,
    this.onOpenPeqTab,
    this.onOpenAbxTab,
  });

  final bool isActiveTab;
  final VoidCallback? onOpenPeqTab;
  final VoidCallback? onOpenAbxTab;

  @override
  ConsumerState<RigScreen> createState() => _RigScreenState();
}

class _RigScreenState extends ConsumerState<RigScreen> {
  static const double _wideLayoutBreakpoint = 960.0;

  late final GearLockerStore _lockerStore;
  late final GearCatalogService _catalogService;
  late final RigPairingAdvisor _advisor;
  late final RigPeqSuggester _peqSuggester;

  final _leftScrollCtrl = ScrollController();
  final _rightScrollCtrl = ScrollController();
  final _singleScrollCtrl = ScrollController();
  final _whatIfScrollCtrl = ScrollController();

  _RigMode _mode = _RigMode.buildAndAudit;

  bool _didStartInitialLoad = false;
  bool _loading = false;
  String? _errorMessage;
  String? _warningMessage;

  List<GearItem> _builtInCatalog = const [];
  List<GearItem> _customItems = const [];
  List<RigSetup> _savedRigs = const [];
  String? _activeRigId;

  GearItem? _dacAmp;
  GearItem? _cable;
  GearItem? _transducer;
  GearItem? _eartipFilter;
  SourceTermination? _preferredTermination;
  SoundPreference _soundPreference = SoundPreference.neutralHarman;
  double _targetPeakSplDb = RigSetup.defaultTargetPeakSplDb;

  // What-if swap simulation state.
  RigSlot _whatIfSlot = RigSlot.dacAmp;
  GearItem? _whatIfCandidate;

  int _idCounter = 1;

  @override
  void initState() {
    super.initState();
    _lockerStore = ref.read(gearLockerStoreProvider);
    _catalogService = ref.read(gearCatalogServiceProvider);
    _advisor = ref.read(rigPairingAdvisorProvider);
    _peqSuggester = ref.read(rigPeqSuggesterProvider);

    if (widget.isActiveTab) {
      _didStartInitialLoad = true;
      unawaited(_loadCatalogAndLocker());
    }
  }

  @override
  void didUpdateWidget(covariant RigScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActiveTab && widget.isActiveTab && !_didStartInitialLoad) {
      _didStartInitialLoad = true;
      unawaited(_loadCatalogAndLocker());
    }
  }

  @override
  void dispose() {
    _leftScrollCtrl.dispose();
    _rightScrollCtrl.dispose();
    _singleScrollCtrl.dispose();
    _whatIfScrollCtrl.dispose();
    super.dispose();
  }

  String _nextId(String prefix) {
    final micros = DateTime.now().microsecondsSinceEpoch;
    final seq = _idCounter++;
    return '${prefix}_${micros}_$seq';
  }

  List<GearItem> get _mergedCatalog => _catalogService.mergeWithLocker(
    builtIn: _builtInCatalog,
    customItems: _customItems,
  );

  GearItem? _findById(List<GearItem> catalog, String? id) {
    if (id == null) return null;
    for (final item in catalog) {
      if (item.id == id || item.catalogOriginId == id) return item;
    }
    return null;
  }

  Future<void> _loadCatalogAndLocker() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }
    try {
      final builtIn = await _catalogService.loadBuiltInCatalog();
      final lockerResult = await _lockerStore.load();
      if (!mounted) return;
      setState(() {
        _builtInCatalog = builtIn;
        _customItems = lockerResult.data.customItems;
        _savedRigs = lockerResult.data.savedRigs;
        _warningMessage = lockerResult.warning;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMessage = 'Gagal memuat katalog & loker gear: $e';
        });
      }
    }
  }

  void _applySavedRig(RigSetup rig) {
    final merged = _mergedCatalog;
    setState(() {
      _activeRigId = rig.id;
      _dacAmp = _findById(merged, rig.dacAmpId);
      _cable = _findById(merged, rig.cableId);
      _transducer = _findById(merged, rig.transducerId);
      _eartipFilter = _findById(merged, rig.eartipFilterId);
      _preferredTermination = rig.preferredTermination;
      _soundPreference = rig.soundPreference;
      _targetPeakSplDb = rig.targetPeakSplDb;
      _whatIfCandidate = null;
    });
  }

  GearCategory _categoryForSlot(RigSlot slot) => switch (slot) {
    RigSlot.dacAmp => GearCategory.dacAmp,
    RigSlot.cable => GearCategory.cable,
    RigSlot.transducer => GearCategory.transducer,
    RigSlot.eartipFilter => GearCategory.eartipFilter,
  };

  GearItem? _itemForSlot(RigSlot slot) => switch (slot) {
    RigSlot.dacAmp => _dacAmp,
    RigSlot.cable => _cable,
    RigSlot.transducer => _transducer,
    RigSlot.eartipFilter => _eartipFilter,
  };

  void _setItemForSlot(RigSlot slot, GearItem? item) {
    setState(() {
      switch (slot) {
        case RigSlot.dacAmp:
          _dacAmp = item;
          final outputs = item?.dacAmpSpecs?.outputs ?? const [];
          if (outputs.isNotEmpty &&
              !outputs.any((o) => o.termination == _preferredTermination)) {
            _preferredTermination = null;
          }
        case RigSlot.cable:
          _cable = item;
        case RigSlot.transducer:
          _transducer = item;
        case RigSlot.eartipFilter:
          _eartipFilter = item;
      }
      if (_whatIfSlot == slot) {
        _whatIfCandidate = null;
      }
    });
  }

  Future<void> _pickItemForSlot(RigSlot slot, {bool forWhatIf = false}) async {
    final category = _categoryForSlot(slot);
    final result = await showDialog<_PickerResult>(
      context: context,
      builder: (context) => _GearPickerDialog(
        category: category,
        catalogService: _catalogService,
        items: _mergedCatalog,
        allowQuickAdd: true,
      ),
    );
    if (!mounted || result == null) return;

    switch (result) {
      case _PickerSelected(:final item):
        if (forWhatIf) {
          setState(() => _whatIfCandidate = item);
        } else {
          _setItemForSlot(slot, item);
        }
      case _PickerQuickAdd(:final initialQuery):
        final created = await _openQuickAddDialog(
          category: category,
          initialModel: initialQuery,
        );
        if (!mounted || created == null) return;
        if (forWhatIf) {
          setState(() => _whatIfCandidate = created);
        } else {
          _setItemForSlot(slot, created);
        }
      case _PickerDuplicate(:final source):
        try {
          final nextData = await _lockerStore.duplicateCatalogItem(
            source,
            newId: _nextId('custom'),
          );
          if (!mounted) return;
          final duplicated = nextData.customItems.last;
          setState(() => _customItems = nextData.customItems);
          final edited = await _openQuickAddDialog(
            category: category,
            initialItem: duplicated,
          );
          if (!mounted) return;
          final chosen = edited ?? duplicated;
          if (forWhatIf) {
            setState(() => _whatIfCandidate = chosen);
          } else {
            _setItemForSlot(slot, chosen);
          }
        } catch (e) {
          if (mounted) {
            setState(() => _errorMessage = 'Gagal menduplikat item: $e');
          }
        }
    }
  }

  Future<GearItem?> _openQuickAddDialog({
    required GearCategory category,
    String initialModel = '',
    GearItem? initialItem,
  }) async {
    final draft = await showDialog<GearItem>(
      context: context,
      builder: (context) => _QuickAddGearDialog(
        category: category,
        generatedId: initialItem?.id ?? _nextId('custom'),
        initialModel: initialModel,
        initialItem: initialItem,
      ),
    );
    if (!mounted || draft == null) return null;

    try {
      final updated = await _lockerStore.upsertCustomItem(draft);
      if (!mounted) return draft;
      setState(() {
        _customItems = updated.customItems;
        _errorMessage = null;
      });
      return draft;
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal menyimpan gear custom: $e');
      }
      return null;
    }
  }

  Future<void> _saveCurrentRig() async {
    final activeRig = _savedRigs.where((r) => r.id == _activeRigId).maybeFirst;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _SaveRigDialog(
        initialName: activeRig?.name ?? 'Setup Rig ${_savedRigs.length + 1}',
      ),
    );
    if (!mounted || name == null || name.trim().isEmpty) return;

    final now = DateTime.now().toUtc();
    final setup = RigSetup(
      id: activeRig?.id ?? _nextId('rig'),
      name: name.trim(),
      dacAmpId: _dacAmp?.id,
      cableId: _cable?.id,
      transducerId: _transducer?.id,
      eartipFilterId: _eartipFilter?.id,
      preferredTermination: _preferredTermination,
      soundPreference: _soundPreference,
      targetPeakSplDb: _targetPeakSplDb,
      linkedPeqProfileId: activeRig?.linkedPeqProfileId,
      createdAt: activeRig?.createdAt ?? now,
      updatedAt: now,
    );

    try {
      final data = await _lockerStore.upsertRig(setup);
      if (!mounted) return;
      setState(() {
        _savedRigs = data.savedRigs;
        _activeRigId = setup.id;
        _errorMessage = null;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Rig "${setup.name}" tersimpan.')));
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal menyimpan setup rig: $e');
      }
    }
  }

  Future<void> _deleteActiveRig() async {
    final active = _savedRigs.where((r) => r.id == _activeRigId).maybeFirst;
    if (active == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Setup Rig?'),
        content: Text('Setup "${active.name}" akan dihapus dari loker.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    try {
      final data = await _lockerStore.deleteRig(active.id);
      if (!mounted) return;
      setState(() {
        _savedRigs = data.savedRigs;
        _activeRigId = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal menghapus rig: $e');
      }
    }
  }

  Future<void> _openGearLockerManager() async {
    final action = await showDialog<_LockerAction>(
      context: context,
      builder: (context) =>
          _GearLockerDialog(customItems: _customItems, savedRigs: _savedRigs),
    );
    if (!mounted || action == null) return;

    switch (action) {
      case _LockerAddCustom(:final category):
        await _openQuickAddDialog(category: category);
      case _LockerEditCustom(:final item):
        final updated = await _openQuickAddDialog(
          category: item.category,
          initialItem: item,
        );
        if (!mounted || updated == null) return;
        for (final slot in RigSlot.values) {
          if (_itemForSlot(slot)?.id == updated.id) {
            _setItemForSlot(slot, updated);
          }
        }
      case _LockerDeleteCustom(:final item):
        final data = await _lockerStore.deleteCustomItem(item.id);
        if (!mounted) return;
        setState(() {
          _customItems = data.customItems;
          for (final slot in RigSlot.values) {
            if (_itemForSlot(slot)?.id == item.id) {
              _setItemForSlot(slot, null);
            }
          }
        });
      case _LockerExportPack():
        await _exportLockerPack();
      case _LockerImportPack():
        await _importLockerPack();
    }
  }

  Future<void> _exportLockerPack() async {
    try {
      final outPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Ekspor Gear Locker Pack (.json)',
        fileName: 'audiophile_rig_pack.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (outPath == null || !mounted) return;

      final payload = _lockerStore.exportPackJson(
        customItems: _customItems,
        savedRigs: _savedRigs,
      );
      await _lockerStore.writePackFile(outPath, payload);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Pack Gear Locker diekspor ke ${p.basename(outPath)}.'),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal mengekspor pack JSON: $e');
      }
    }
  }

  Future<void> _importLockerPack() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        allowMultiple: false,
      );
      final path = picked?.files.single.path;
      if (path == null || !mounted) return;
      final raw = await _lockerStore.readPackFile(path);
      final result = await _lockerStore.importPackJson(raw);
      if (!mounted) return;
      setState(() {
        _customItems = result.mergedData.customItems;
        _savedRigs = result.mergedData.savedRigs;
        if (result.warnings.isNotEmpty) {
          _warningMessage = result.warnings.join('\n');
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Impor selesai: +${result.addedItems} gear, +${result.addedRigs} rig '
            '(${result.skippedItems + result.skippedRigs} duplikat dilewati).',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal mengimpor pack JSON: $e');
      }
    }
  }

  Future<void> _handleOpenPeq() async {
    final transducer = _transducer;
    if (transducer == null) return;

    try {
      final peqStore = ref.read(peqProfileStoreProvider);
      final loaded = await peqStore.loadProfiles();
      if (!mounted) return;
      final existing = loaded.profiles.isNotEmpty
          ? loaded.profiles
          : PeqProfileStore.starterProfiles();
      final matches = _peqSuggester.findMatchingProfiles(existing, transducer);

      if (matches.isNotEmpty) {
        final chosenAction = await showDialog<_PeqMatchChoice>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Profil PEQ Cocok Ditemukan'),
            content: Text(
              'Sudah ada profil "${matches.first.name}" untuk ${transducer.displayName}. '
              'Buka profil yang ada atau buat saran awal baru?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal'),
              ),
              OutlinedButton(
                key: const Key('rig_peq_create_draft_btn'),
                onPressed: () =>
                    Navigator.pop(context, _PeqMatchChoice.createNewDraft),
                child: const Text('Buat Saran Baru'),
              ),
              FilledButton(
                key: const Key('rig_peq_open_existing_btn'),
                onPressed: () =>
                    Navigator.pop(context, _PeqMatchChoice.openExisting),
                child: const Text('Buka Profil Ada'),
              ),
            ],
          ),
        );
        if (!mounted || chosenAction == null) return;

        if (chosenAction == _PeqMatchChoice.openExisting) {
          ref.read(pendingPeqHandoffProvider.notifier).state =
              PeqHandoffRequest.openExisting(matches.first.id);
          widget.onOpenPeqTab?.call();
          return;
        }
      }

      final draft = _peqSuggester.suggestStarterProfile(
        transducer: transducer,
        eartipFilter: _eartipFilter,
        preference: _soundPreference,
        newProfileId: _nextId('peq_rig'),
      );
      ref.read(pendingPeqHandoffProvider.notifier).state =
          PeqHandoffRequest.upsertAndOpen(draft);
      widget.onOpenPeqTab?.call();
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Gagal menyiapkan handoff PEQ: $e');
      }
    }
  }

  Future<void> _copySummary(RigAuditReport report) async {
    final activeRig = _savedRigs.where((r) => r.id == _activeRigId).maybeFirst;
    final text = _advisor.formatRigSummary(report, rigName: activeRig?.name);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Ringkasan Rig disalin ke clipboard.')),
    );
  }

  (Color fg, Color bg) _severityColors(RigFindingSeverity severity) {
    return switch (severity) {
      RigFindingSeverity.pass => (StudioColors.emerald, StudioColors.emeraldBg),
      RigFindingSeverity.caution => (StudioColors.amber, StudioColors.amberBg),
      RigFindingSeverity.warning => (
        StudioColors.coralRed,
        StudioColors.coralRedBg,
      ),
      RigFindingSeverity.skipped => (
        StudioColors.textSecondary,
        StudioColors.neutralPillBg,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final report = _advisor.audit(
      dacAmp: _dacAmp,
      cable: _cable,
      transducer: _transducer,
      eartipFilter: _eartipFilter,
      preferredTermination: _preferredTermination,
      soundPreference: _soundPreference,
      targetPeakSplDb: _targetPeakSplDb,
    );

    final hasAnySelection =
        _dacAmp != null ||
        _cable != null ||
        _transducer != null ||
        _eartipFilter != null;

    final overallLabel = hasAnySelection
        ? switch (report.overallSeverity) {
            RigFindingSeverity.pass => 'Pairing Aman',
            RigFindingSeverity.caution => 'Perlu Perhatian',
            RigFindingSeverity.warning => 'Ada Peringatan',
            RigFindingSeverity.skipped => 'Data Terbatas',
          }
        : 'Pilih Komponen';
    final (overallFg, overallBg) = hasAnySelection
        ? _severityColors(report.overallSeverity)
        : (StudioColors.textSecondary, StudioColors.neutralPillBg);

    return Padding(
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
                'Rig & Pairing Advisor',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<_RigMode>(
                      key: const Key('rig_mode_segmented'),
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                      ),
                      segments: const [
                        ButtonSegment(
                          value: _RigMode.buildAndAudit,
                          label: Text('Rakit & Audit'),
                          icon: Icon(Icons.settings_input_component, size: 16),
                        ),
                        ButtonSegment(
                          value: _RigMode.whatIf,
                          label: Text('Simulasi What-If'),
                          icon: Icon(Icons.compare_arrows, size: 16),
                        ),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (selection) {
                        setState(() => _mode = selection.first);
                      },
                    ),
                  ),
                  StudioStatusPill(
                    label: overallLabel,
                    foreground: overallFg,
                    background: overallBg,
                    icon: report.hasWarnings
                        ? Icons.warning_amber_rounded
                        : Icons.settings_input_component,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= _wideLayoutBreakpoint;
                if (_mode == _RigMode.whatIf) {
                  return _buildWhatIfModeView(context, isWide);
                }
                if (isWide) {
                  return Row(
                    key: const Key('rig_wide_layout'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 10,
                        child: SingleChildScrollView(
                          key: const Key('rig_left_pane'),
                          controller: _leftScrollCtrl,
                          primary: false,
                          padding: const EdgeInsets.only(right: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ..._buildFeedbackBanners(context),
                              _buildSavedAndLockerCard(context),
                              const SizedBox(height: 12),
                              _buildSlotsCard(context),
                              const SizedBox(height: 12),
                              _buildPreferencesCard(context),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 11,
                        child: SingleChildScrollView(
                          key: const Key('rig_right_pane'),
                          controller: _rightScrollCtrl,
                          primary: false,
                          padding: const EdgeInsets.only(right: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildAuditCard(context, report),
                              const SizedBox(height: 12),
                              _buildEcosystemCard(context, report),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                }
                return SingleChildScrollView(
                  key: const Key('rig_narrow_layout'),
                  controller: _singleScrollCtrl,
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ..._buildFeedbackBanners(context),
                      _buildSavedAndLockerCard(context),
                      const SizedBox(height: 12),
                      _buildSlotsCard(context),
                      const SizedBox(height: 12),
                      _buildPreferencesCard(context),
                      const SizedBox(height: 12),
                      _buildAuditCard(context, report),
                      const SizedBox(height: 12),
                      _buildEcosystemCard(context, report),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildFeedbackBanners(BuildContext context) {
    return [
      if (_errorMessage != null) ...[
        StudioErrorBanner(message: _errorMessage!),
        const SizedBox(height: 10),
      ],
      if (_warningMessage != null) ...[
        StudioWarningBanner(message: _warningMessage!),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => setState(() => _warningMessage = null),
            child: const Text('Tutup'),
          ),
        ),
        const SizedBox(height: 6),
      ],
    ];
  }

  Widget _buildWhatIfModeView(BuildContext context, bool isWide) {
    if (isWide) {
      return Row(
        key: const Key('rig_whatif_view'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 9,
            child: SingleChildScrollView(
              controller: _leftScrollCtrl,
              primary: false,
              padding: const EdgeInsets.only(right: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._buildFeedbackBanners(context),
                  _buildActiveRigSummaryCard(context),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 12,
            child: SingleChildScrollView(
              controller: _whatIfScrollCtrl,
              primary: false,
              padding: const EdgeInsets.only(right: 4),
              child: _buildWhatIfCard(context),
            ),
          ),
        ],
      );
    }
    return SingleChildScrollView(
      key: const Key('rig_whatif_view'),
      controller: _whatIfScrollCtrl,
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._buildFeedbackBanners(context),
          _buildActiveRigSummaryCard(context),
          const SizedBox(height: 12),
          _buildWhatIfCard(context),
        ],
      ),
    );
  }

  Widget _buildActiveRigSummaryCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Rig Aktif Saat Ini',
              icon: Icons.layers_outlined,
            ),
            const SizedBox(height: 10),
            for (final slot in [
              RigSlot.transducer,
              RigSlot.dacAmp,
              RigSlot.cable,
              RigSlot.eartipFilter,
            ]) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: StudioColors.surfaceInset,
                  borderRadius: BorderRadius.circular(8),
                  border: const Border.fromBorderSide(
                    BorderSide(color: StudioColors.borderSubtle),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      slot.label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: StudioColors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _itemForSlot(slot)?.displayName ?? 'Kosong',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: _itemForSlot(slot) != null
                            ? StudioColors.textPrimary
                            : StudioColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (slot != RigSlot.eartipFilter) const SizedBox(height: 8),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _mode = _RigMode.buildAndAudit),
                icon: const Icon(Icons.arrow_back, size: 17),
                label: const Text('Kembali ke Rakit & Audit'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSavedAndLockerCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Rig Tersimpan & Gear Locker',
              icon: Icons.bookmarks_outlined,
            ),
            const SizedBox(height: 12),
            if (_savedRigs.isNotEmpty) ...[
              InputDecorator(
                decoration: const InputDecoration(labelText: 'Rig Tersimpan'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String?>(
                    key: const Key('rig_saved_dropdown'),
                    value: _savedRigs.any((r) => r.id == _activeRigId)
                        ? _activeRigId
                        : null,
                    isExpanded: true,
                    isDense: true,
                    hint: const Text('Pilih setup rig tersimpan...'),
                    items: [
                      for (final rig in _savedRigs)
                        DropdownMenuItem(
                          value: rig.id,
                          child: Text(
                            rig.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) {
                      if (id == null) return;
                      final rig = _savedRigs
                          .where((r) => r.id == id)
                          .maybeFirst;
                      if (rig != null) _applySavedRig(rig);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('rig_save_btn'),
                  onPressed: _saveCurrentRig,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                  label: const Text('Simpan Rig'),
                ),
                OutlinedButton.icon(
                  key: const Key('rig_delete_btn'),
                  onPressed: _activeRigId == null ? null : _deleteActiveRig,
                  icon: const Icon(Icons.delete_outline, size: 17),
                  label: const Text('Hapus Rig'),
                ),
                OutlinedButton.icon(
                  key: const Key('rig_reset_btn'),
                  onPressed: () {
                    setState(() {
                      _activeRigId = null;
                      _dacAmp = null;
                      _cable = null;
                      _transducer = null;
                      _eartipFilter = null;
                      _preferredTermination = null;
                      _whatIfCandidate = null;
                    });
                  },
                  icon: const Icon(Icons.restart_alt, size: 17),
                  label: const Text('Reset Slot'),
                ),
                OutlinedButton.icon(
                  key: const Key('rig_open_locker_btn'),
                  onPressed: _openGearLockerManager,
                  icon: const Icon(Icons.inventory_2_outlined, size: 17),
                  label: Text('Gear Locker (${_customItems.length})'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlotsCard(BuildContext context) {
    final dacOutputs = _dacAmp?.dacAmpSpecs?.outputs ?? const [];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Komponen Rig (4 Slot)',
              icon: Icons.settings_input_component,
            ),
            const SizedBox(height: 12),
            for (final slot in [
              RigSlot.transducer,
              RigSlot.dacAmp,
              RigSlot.cable,
              RigSlot.eartipFilter,
            ]) ...[
              _buildSlotRow(context, slot),
              if (slot == RigSlot.dacAmp && dacOutputs.length > 1) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Port DAC aktif:',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    for (final port in dacOutputs)
                      ChoiceChip(
                        key: Key('rig_term_${port.termination.jsonValue}'),
                        label: Text(port.termination.label),
                        selected:
                            (_preferredTermination ??
                                _advisor
                                    .resolveActiveDacPort(
                                      dacAmp: _dacAmp,
                                      cable: _cable,
                                      preferredTermination:
                                          _preferredTermination,
                                    )
                                    ?.termination) ==
                            port.termination,
                        onSelected: (_) {
                          setState(
                            () => _preferredTermination = port.termination,
                          );
                        },
                      ),
                  ],
                ),
              ],
              if (slot != RigSlot.eartipFilter) const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSlotRow(BuildContext context, RigSlot slot) {
    final selected = _itemForSlot(slot);
    final subtitle = selected == null
        ? 'Belum dipilih (klik Pilih untuk cari di katalog atau tambah cepat).'
        : _formatShortGearSummary(selected);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: StudioColors.surfaceInset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected != null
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
                    slot.label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: StudioColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (selected?.isCustom ?? false) ...[
                    const SizedBox(width: 8),
                    const StudioStatusPill(
                      label: 'Loker',
                      foreground: StudioColors.sky,
                      background: StudioColors.skyBg,
                    ),
                  ],
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OutlinedButton(
                    key: Key('rig_slot_${slot.name}'),
                    onPressed: () => _pickItemForSlot(slot),
                    child: Text(selected == null ? 'Pilih' : 'Ganti'),
                  ),
                  if (selected != null)
                    IconButton(
                      key: Key('rig_clear_${slot.name}'),
                      tooltip: 'Kosongkan slot',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => _setItemForSlot(slot, null),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            selected?.displayName ?? 'Kosong',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: selected != null
                  ? StudioColors.textPrimary
                  : StudioColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  String _formatShortGearSummary(GearItem item) {
    final parts = <String>[];
    final t = item.transducerSpecs;
    if (t != null) {
      if (t.impedanceOhm != null) {
        parts.add('${t.impedanceOhm!.toStringAsFixed(1)} Ω');
      }
      if (t.sensitivityDbPerMw != null) {
        parts.add('${t.sensitivityDbPerMw!.toStringAsFixed(1)} dB/mW');
      } else if (t.sensitivityDbPerVrms != null) {
        parts.add('${t.sensitivityDbPerVrms!.toStringAsFixed(1)} dB/Vrms');
      }
      parts.add(t.connector.label);
      if (t.tuningProfile != null) {
        parts.add(t.tuningProfile!.label);
      }
    }
    final d = item.dacAmpSpecs;
    if (d != null) {
      parts.add(d.formFactor.label);
      if (d.outputs.isNotEmpty) {
        parts.add(d.outputs.map((o) => o.termination.label).join(' / '));
      }
      if (d.hasHardwarePeq) parts.add('HW PEQ');
    }
    final c = item.cableSpecs;
    if (c != null) {
      parts.add(c.transducerConnector.label);
      parts.add(c.allSupportedPlugs.map((p) => p.label).join(' / '));
    }
    final e = item.eartipFilterSpecs;
    if (e != null) {
      parts.add(e.boreProfile.label);
      parts.add(e.acousticTendency.label);
    }
    if (item.archetype != null && !item.hasAnyNumericElectricalSpec) {
      parts.add('Arketipe: ${item.archetype!.label}');
    }
    return parts.isEmpty ? (item.notes ?? 'Custom gear') : parts.join(' • ');
  }

  Widget _buildPreferencesCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Preferensi Suara & Target Headroom',
              icon: Icons.tune,
            ),
            const SizedBox(height: 10),
            Text(
              'Karakter Suara yang Diinginkan:',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final pref in SoundPreference.values)
                  ChoiceChip(
                    key: Key('rig_pref_${pref.jsonValue}'),
                    label: Text(pref.label),
                    selected: _soundPreference == pref,
                    onSelected: (_) => setState(() => _soundPreference = pref),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  'Target Puncak Dinamis (SPL):',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Tooltip(
                  message:
                      'SPL (Sound Pressure Level) = tingkat kenyaringan suara (dB). Target 110 dB memberi cadangan ruang puncak musik dinamis tanpa distorsi.',
                  child: Icon(
                    Icons.help_outline,
                    size: 15,
                    color: StudioColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final spl in RigSetup.supportedPeakSplTargets)
                  ChoiceChip(
                    key: Key('rig_spl_${spl.round()}'),
                    label: Text('${spl.round()} dB SPL'),
                    selected: _targetPeakSplDb == spl,
                    onSelected: (_) => setState(() => _targetPeakSplDb = spl),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '110 dB cocok untuk mayoritas musik; pilih 115 dB untuk rekaman klasik/dinamis tinggi.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuditCard(BuildContext context, RigAuditReport report) {
    final hasMetrics =
        report.dampingRatio != null ||
        report.achievablePeakSplDb != null ||
        report.estimatedNoiseSplDb != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Audit Pairing Objektif',
              icon: Icons.verified_outlined,
            ),
            const SizedBox(height: 4),
            Text(
              'Aturan 1/8 menjaga akurasi karakter nada; SPL mengukur cadangan volume tanpa distorsi.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (hasMetrics) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (report.dampingRatio != null)
                    StudioMetricTile(
                      label: 'Rasio Damping',
                      value: report.dampingRatio == double.infinity
                          ? '~Ideal (0 Ω)'
                          : '${report.dampingRatio!.toStringAsFixed(1)}x',
                      tooltip:
                          'Aturan 1/8: impedansi IEM/headphone idealnya minimal 8x impedansi output DAC agar respon frekuensi tidak bergeser.',
                    ),
                  if (report.achievablePeakSplDb != null)
                    StudioMetricTile(
                      label: 'Puncak Maksimal',
                      value:
                          '${report.achievablePeakSplDb!.toStringAsFixed(1)} dB SPL',
                      tooltip:
                          'Estimasi volume puncak maksimal (SPL) yang dapat dicapai kombinasi DAC/Amp dan transducer ini tanpa distorsi.',
                    ),
                  if (report.estimatedNoiseSplDb != null)
                    StudioMetricTile(
                      label: 'Noise Latar',
                      value:
                          '${report.estimatedNoiseSplDb!.toStringAsFixed(1)} dB SPL',
                      tooltip:
                          'Estimasi tingkat desis (hiss) saat musik sunyi; makin rendah makin hening untuk IEM sensitif.',
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            for (var i = 0; i < report.findings.length; i++) ...[
              _buildFindingTile(context, report.findings[i]),
              if (i < report.findings.length - 1) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFindingTile(BuildContext context, RigAuditFinding finding) {
    final (fg, bg) = _severityColors(finding.severity);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: StudioColors.surfaceInset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: finding.severity == RigFindingSeverity.warning
              ? StudioColors.coralRed.withValues(alpha: 0.45)
              : StudioColors.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StudioStatusPill(
                label: finding.severity.label,
                foreground: fg,
                background: bg,
              ),
              if (finding.isQualitativeArchetypeFallback)
                const StudioStatusPill(
                  label: 'Panduan Arketipe',
                  foreground: StudioColors.sky,
                  background: StudioColors.skyBg,
                ),
              if (finding.metricSummary != null)
                Text(
                  finding.metricSummary!,
                  style: tabularTextStyle(
                    Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              if (finding.topic == RigAuditTopic.damping)
                const Tooltip(
                  message:
                      'Aturan 1/8: impedansi IEM/headphone sebaiknya >= 8x impedansi output DAC agar respon frekuensi tidak berubah.',
                  child: Icon(
                    Icons.info_outline,
                    size: 15,
                    color: StudioColors.textSecondary,
                  ),
                )
              else if (finding.topic == RigAuditTopic.headroom)
                const Tooltip(
                  message:
                      'SPL (Sound Pressure Level) mengukur tingkat kenyaringan puncak yang masih bersih tanpa distorsi clipping.',
                  child: Icon(
                    Icons.info_outline,
                    size: 15,
                    color: StudioColors.textSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(finding.title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            finding.explanation,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: StudioColors.textPrimary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWhatIfCard(BuildContext context) {
    final candidate = _whatIfCandidate;
    final currentRig = RigSetup(
      id: 'preview',
      name: 'Preview',
      dacAmpId: _dacAmp?.id,
      cableId: _cable?.id,
      transducerId: _transducer?.id,
      eartipFilterId: _eartipFilter?.id,
      preferredTermination: _preferredTermination,
      soundPreference: _soundPreference,
      targetPeakSplDb: _targetPeakSplDb,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    final diff = candidate == null
        ? null
        : _advisor.compareSwap(
            currentRig: currentRig,
            slot: _whatIfSlot,
            currentDacAmp: _dacAmp,
            currentCable: _cable,
            currentTransducer: _transducer,
            currentEartipFilter: _eartipFilter,
            replacement: candidate,
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Simulasi What-If (Ganti 1 Komponen)',
              icon: Icons.compare_arrows,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 175,
                  child: DropdownButton<RigSlot>(
                    key: const Key('rig_whatif_slot'),
                    value: _whatIfSlot,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      for (final s in RigSlot.values)
                        DropdownMenuItem(
                          value: s,
                          child: Text(s.label, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (next) {
                      if (next != null) {
                        setState(() {
                          _whatIfSlot = next;
                          _whatIfCandidate = null;
                        });
                      }
                    },
                  ),
                ),
                FilledButton.tonalIcon(
                  key: const Key('rig_whatif_pick_btn'),
                  onPressed: () =>
                      _pickItemForSlot(_whatIfSlot, forWhatIf: true),
                  icon: const Icon(Icons.swap_horiz, size: 17),
                  label: Text(
                    candidate == null
                        ? 'Pilih Kandidat ${_whatIfSlot.label}'
                        : 'Kandidat: ${candidate.displayName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (diff != null && candidate != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (diff.peakSplDeltaDb != null)
                    StudioMetricTile(
                      label: 'Delta Headroom SPL',
                      value:
                          '${diff.peakSplDeltaDb! >= 0 ? '+' : ''}${diff.peakSplDeltaDb!.toStringAsFixed(1)} dB',
                    ),
                  if (diff.dampingRatioDelta != null)
                    StudioMetricTile(
                      label: 'Delta Damping',
                      value:
                          '${diff.dampingRatioDelta! >= 0 ? '+' : ''}${diff.dampingRatioDelta!.toStringAsFixed(1)}x',
                    ),
                ],
              ),
              const SizedBox(height: 10),
              for (final bullet in diff.highlights)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• $bullet',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: StudioColors.textPrimary,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('rig_whatif_apply_btn'),
                    onPressed: () {
                      final chosen = candidate;
                      _setItemForSlot(_whatIfSlot, chosen);
                      setState(() => _mode = _RigMode.buildAndAudit);
                    },
                    icon: const Icon(Icons.check, size: 17),
                    label: const Text('Terapkan Penggantian'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _whatIfCandidate = null),
                    child: const Text('Reset Simulasi'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEcosystemCard(BuildContext context, RigAuditReport report) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StudioSectionHeader(
              title: 'Aksi & Integrasi Ekosistem',
              icon: Icons.hub_outlined,
            ),
            const SizedBox(height: 8),
            Text(
              'Ubah karakter tonal gratis lewat Parametric EQ atau validasi perbedaan nyata secara objektif lewat Blind ABX Test.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('rig_open_peq_btn'),
                  onPressed: _transducer == null ? null : _handleOpenPeq,
                  icon: const Icon(Icons.tune, size: 17),
                  label: const Text('Buat / Buka Preset PEQ'),
                ),
                OutlinedButton.icon(
                  key: const Key('rig_open_abx_btn'),
                  onPressed: widget.onOpenAbxTab,
                  icon: const Icon(Icons.headphones, size: 17),
                  label: const Text('Uji di ABX'),
                ),
                OutlinedButton.icon(
                  key: const Key('rig_copy_summary_btn'),
                  onPressed: () => _copySummary(report),
                  icon: const Icon(Icons.content_copy, size: 17),
                  label: const Text('Salin Ringkasan Rig'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

sealed class _PickerResult {}

class _PickerSelected extends _PickerResult {
  _PickerSelected(this.item);
  final GearItem item;
}

class _PickerQuickAdd extends _PickerResult {
  _PickerQuickAdd(this.initialQuery);
  final String initialQuery;
}

class _PickerDuplicate extends _PickerResult {
  _PickerDuplicate(this.source);
  final GearItem source;
}

class _GearPickerDialog extends StatefulWidget {
  const _GearPickerDialog({
    required this.category,
    required this.catalogService,
    required this.items,
    required this.allowQuickAdd,
  });

  final GearCategory category;
  final GearCatalogService catalogService;
  final List<GearItem> items;
  final bool allowQuickAdd;

  @override
  State<_GearPickerDialog> createState() => _GearPickerDialogState();
}

class _GearPickerDialogState extends State<_GearPickerDialog> {
  final _searchCtrl = TextEditingController();
  TransducerFormFactor? _formFilter;
  String? _selectedBrand;
  bool _customOnly = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brands = widget.catalogService.listBrands(
      widget.items,
      category: widget.category,
    );
    final query = _searchCtrl.text.trim();
    final filtered = widget.catalogService.filterItems(
      widget.items,
      GearSearchFilter(
        query: query,
        category: widget.category,
        formFactor: _formFilter,
        brand: _selectedBrand,
        customOnly: _customOnly,
      ),
    );

    return AlertDialog(
      title: Text('Pilih ${widget.category.label}'),
      content: SizedBox(
        width: 560,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('rig_picker_search'),
              controller: _searchCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Cari merek, model, driver, atau karakter...',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (widget.category == GearCategory.transducer) ...[
                    ChoiceChip(
                      label: const Text('Semua'),
                      selected: _formFilter == null,
                      onSelected: (_) => setState(() => _formFilter = null),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('IEM'),
                      selected: _formFilter == TransducerFormFactor.iem,
                      onSelected: (_) => setState(
                        () => _formFilter = TransducerFormFactor.iem,
                      ),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Open-Back'),
                      selected: _formFilter == TransducerFormFactor.overEarOpen,
                      onSelected: (_) => setState(
                        () => _formFilter = TransducerFormFactor.overEarOpen,
                      ),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Closed-Back'),
                      selected:
                          _formFilter == TransducerFormFactor.overEarClosed,
                      onSelected: (_) => setState(
                        () => _formFilter = TransducerFormFactor.overEarClosed,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  SizedBox(
                    width: 170,
                    child: DropdownButton<String?>(
                      value: _selectedBrand,
                      hint: const Text(
                        'Semua Merek',
                        overflow: TextOverflow.ellipsis,
                      ),
                      isExpanded: true,
                      isDense: true,
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            'Semua Merek',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        for (final b in brands)
                          DropdownMenuItem<String?>(
                            value: b,
                            child: Text(b, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (val) => setState(() => _selectedBrand = val),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('Loker Saya'),
                    selected: _customOnly,
                    onSelected: (v) => setState(() => _customOnly = v),
                  ),
                ],
              ),
            ),
            if (widget.allowQuickAdd) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('rig_picker_quick_add_btn'),
                onPressed: () => Navigator.pop(context, _PickerQuickAdd(query)),
                icon: const Icon(Icons.add, size: 17),
                label: Text(
                  query.isNotEmpty
                      ? '+ Tambah "$query" sebagai Gear Baru'
                      : '+ Tambah Gear Custom Baru',
                ),
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text(
                        'Tidak ada perangkat cocok di katalog. Gunakan tombol Tambah Gear Custom di atas.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        return ListTile(
                          key: Key('rig_picker_item_${item.id}'),
                          dense: true,
                          title: Text(item.displayName),
                          subtitle: Text(_pickerSubtitle(item)),
                          trailing: !item.isCustom
                              ? IconButton(
                                  tooltip: 'Duplikat & edit ke Loker',
                                  icon: const Icon(Icons.copy, size: 16),
                                  onPressed: () => Navigator.pop(
                                    context,
                                    _PickerDuplicate(item),
                                  ),
                                )
                              : const StudioStatusPill(
                                  label: 'Loker',
                                  foreground: StudioColors.sky,
                                  background: StudioColors.skyBg,
                                ),
                          onTap: () =>
                              Navigator.pop(context, _PickerSelected(item)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }

  String _pickerSubtitle(GearItem item) {
    final t = item.transducerSpecs;
    if (t != null) {
      final z = t.impedanceOhm != null
          ? '${t.impedanceOhm!.toStringAsFixed(1)} Ω'
          : '? Ω';
      final s = t.sensitivityDbPerMw != null
          ? '${t.sensitivityDbPerMw!.toStringAsFixed(1)} dB/mW'
          : (t.sensitivityDbPerVrms != null
                ? '${t.sensitivityDbPerVrms!.toStringAsFixed(1)} dB/Vrms'
                : 'Sensitivitas null');
      return '$z • $s • ${t.connector.label}';
    }
    final d = item.dacAmpSpecs;
    if (d != null) {
      return '${d.formFactor.label} • ${d.outputs.map((o) => o.termination.label).join(', ')}';
    }
    final c = item.cableSpecs;
    if (c != null) {
      return '${c.transducerConnector.label} -> ${c.allSupportedPlugs.map((p) => p.label).join('/')}';
    }
    final e = item.eartipFilterSpecs;
    if (e != null) {
      return '${e.boreProfile.label} • ${e.acousticTendency.label}';
    }
    return item.archetype?.label ?? 'Custom Gear';
  }
}

class _QuickAddGearDialog extends StatefulWidget {
  const _QuickAddGearDialog({
    required this.category,
    required this.generatedId,
    this.initialModel = '',
    this.initialItem,
  });

  final GearCategory category;
  final String generatedId;
  final String initialModel;
  final GearItem? initialItem;

  @override
  State<_QuickAddGearDialog> createState() => _QuickAddGearDialogState();
}

class _QuickAddGearDialogState extends State<_QuickAddGearDialog> {
  late final TextEditingController _brandCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _spec1Ctrl;
  late final TextEditingController _spec2Ctrl;
  late final TextEditingController _spec3Ctrl;

  GearArchetype? _archetype;
  TransducerFormFactor _formFactor = TransducerFormFactor.iem;
  TransducerConnector _connector = TransducerConnector.twoPin078;
  SourceTermination _termination = SourceTermination.se35;
  TuningProfile? _tuningProfile;
  EartipBoreProfile _boreProfile = EartipBoreProfile.medium;
  AcousticTendency _acousticTendency = AcousticTendency.neutralSeal;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final existing = widget.initialItem;
    _brandCtrl = TextEditingController(text: existing?.brand ?? 'Custom');
    _modelCtrl = TextEditingController(
      text: existing?.model ?? widget.initialModel,
    );
    _archetype = existing?.archetype;

    final t = existing?.transducerSpecs;
    final d = existing?.dacAmpSpecs;
    final c = existing?.cableSpecs;
    final e = existing?.eartipFilterSpecs;

    if (t != null) {
      _formFactor = t.formFactor;
      _connector = t.connector;
      _tuningProfile = t.tuningProfile;
    } else if (c != null) {
      _connector = c.transducerConnector;
      _termination = c.sourcePlug;
    } else if (d != null && d.outputs.isNotEmpty) {
      _termination = d.outputs.first.termination;
    } else if (e != null) {
      _boreProfile = e.boreProfile;
      _acousticTendency = e.acousticTendency;
    }

    _spec1Ctrl = TextEditingController(
      text: switch (widget.category) {
        GearCategory.transducer => t?.impedanceOhm?.toString() ?? '',
        GearCategory.dacAmp =>
          d?.outputs.maybeFirst?.outputImpedanceOhm?.toString() ?? '',
        _ => '',
      },
    );
    _spec2Ctrl = TextEditingController(
      text: switch (widget.category) {
        GearCategory.transducer => t?.sensitivityDbPerMw?.toString() ?? '',
        GearCategory.dacAmp =>
          d?.outputs.maybeFirst?.maxVoltageVrms?.toString() ?? '',
        _ => '',
      },
    );
    _spec3Ctrl = TextEditingController(
      text: widget.category == GearCategory.dacAmp
          ? (d?.outputs.maybeFirst?.maxPowerMwAt32Ohm?.toString() ?? '')
          : '',
    );
  }

  @override
  void dispose() {
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    _spec1Ctrl.dispose();
    _spec2Ctrl.dispose();
    _spec3Ctrl.dispose();
    super.dispose();
  }

  double? _parseOptionalDouble(String raw) {
    final trimmed = raw.trim().replaceAll(',', '.');
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed);
  }

  void _submit() {
    final brand = _brandCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    if (model.isEmpty) {
      setState(() => _validationError = 'Nama model tidak boleh kosong.');
      return;
    }

    final existing = widget.initialItem;
    GearItem built;

    switch (widget.category) {
      case GearCategory.transducer:
        final z = _parseOptionalDouble(_spec1Ctrl.text);
        final sensMw = _parseOptionalDouble(_spec2Ctrl.text);
        if (_spec1Ctrl.text.trim().isNotEmpty && (z == null || z <= 0)) {
          setState(() => _validationError = 'Impedansi harus angka > 0.');
          return;
        }
        if (_spec2Ctrl.text.trim().isNotEmpty &&
            (sensMw == null || sensMw <= 0)) {
          setState(() => _validationError = 'Sensitivitas harus angka > 0.');
          return;
        }
        built = GearItem(
          id: widget.generatedId,
          category: GearCategory.transducer,
          brand: brand.isEmpty ? 'Custom' : brand,
          model: model,
          archetype: _archetype,
          specSource: (z != null || sensMw != null) ? 'Input Pengguna' : null,
          isCustom: true,
          catalogOriginId: existing?.catalogOriginId,
          transducerSpecs: TransducerSpecs(
            formFactor: _formFactor,
            driverTopologyRisk: _archetype == GearArchetype.multiBaHybridIem,
            impedanceOhm: z,
            sensitivityDbPerMw: sensMw,
            connector: _connector,
            tuningProfile: _tuningProfile,
          ),
        );
      case GearCategory.dacAmp:
        final zOut = _parseOptionalDouble(_spec1Ctrl.text);
        final vMax = _parseOptionalDouble(_spec2Ctrl.text);
        final p32 = _parseOptionalDouble(_spec3Ctrl.text);
        built = GearItem(
          id: widget.generatedId,
          category: GearCategory.dacAmp,
          brand: brand.isEmpty ? 'Custom' : brand,
          model: model,
          archetype: _archetype,
          specSource: (zOut != null || vMax != null || p32 != null)
              ? 'Input Pengguna'
              : null,
          isCustom: true,
          catalogOriginId: existing?.catalogOriginId,
          dacAmpSpecs: DacAmpSpecs(
            formFactor:
                _archetype == GearArchetype.desktopAmp ||
                    _archetype == GearArchetype.tubeOtlAmp
                ? DacAmpFormFactor.desktop
                : DacAmpFormFactor.dongle,
            outputs: [
              DacOutputSpec(
                termination: _termination,
                outputImpedanceOhm: zOut,
                maxVoltageVrms: vMax,
                maxPowerMwAt32Ohm: p32,
              ),
            ],
          ),
        );
      case GearCategory.cable:
        built = GearItem(
          id: widget.generatedId,
          category: GearCategory.cable,
          brand: brand.isEmpty ? 'Custom' : brand,
          model: model,
          archetype: _archetype,
          isCustom: true,
          catalogOriginId: existing?.catalogOriginId,
          cableSpecs: CableSpecs(
            transducerConnector: _connector,
            sourcePlug: _termination,
            isBalanced: _termination.isBalanced,
            ergonomics: const ['Custom Gear'],
          ),
        );
      case GearCategory.eartipFilter:
        built = GearItem(
          id: widget.generatedId,
          category: GearCategory.eartipFilter,
          brand: brand.isEmpty ? 'Custom' : brand,
          model: model,
          archetype: _archetype,
          isCustom: true,
          catalogOriginId: existing?.catalogOriginId,
          eartipFilterSpecs: EartipFilterSpecs(
            kind: _archetype == GearArchetype.nozzleFilter
                ? EartipFilterKind.nozzleFilter
                : EartipFilterKind.eartip,
            boreProfile: _boreProfile,
            acousticTendency: _acousticTendency,
          ),
        );
    }

    Navigator.pop(context, built);
  }

  @override
  Widget build(BuildContext context) {
    final archetypes = GearArchetype.values
        .where((a) => a.category == widget.category)
        .toList();

    return AlertDialog(
      title: Text(
        widget.initialItem != null
            ? 'Edit Gear Custom'
            : 'Tambah ${widget.category.label} Custom',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('rig_custom_brand'),
                controller: _brandCtrl,
                decoration: const InputDecoration(labelText: 'Merek / Brand'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('rig_custom_model'),
                controller: _modelCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Nama Model'),
              ),
              const SizedBox(height: 10),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Arketipe (opsional, untuk panduan tanpa angka)',
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<GearArchetype?>(
                    key: const Key('rig_custom_archetype'),
                    value: _archetype,
                    isExpanded: true,
                    isDense: true,
                    items: [
                      const DropdownMenuItem<GearArchetype?>(
                        value: null,
                        child: Text('Tidak ditentukan'),
                      ),
                      for (final a in archetypes)
                        DropdownMenuItem<GearArchetype?>(
                          value: a,
                          child: Text(a.label),
                        ),
                    ],
                    onChanged: (v) => setState(() => _archetype = v),
                  ),
                ),
              ),
              if (widget.category == GearCategory.transducer) ...[
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Tipe Bentuk'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<TransducerFormFactor>(
                      value: _formFactor,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final f in TransducerFormFactor.values)
                          DropdownMenuItem(value: f, child: Text(f.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _formFactor = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Konektor'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<TransducerConnector>(
                      key: const Key('rig_custom_connector'),
                      value: _connector,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final c in TransducerConnector.values)
                          DropdownMenuItem(value: c, child: Text(c.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _connector = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Karakter Suara (opsional)',
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<TuningProfile?>(
                      key: const Key('rig_custom_tuning'),
                      value: _tuningProfile,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        const DropdownMenuItem<TuningProfile?>(
                          value: null,
                          child: Text('Tidak ditentukan'),
                        ),
                        for (final t in TuningProfile.values)
                          DropdownMenuItem<TuningProfile?>(
                            value: t,
                            child: Text(t.label),
                          ),
                      ],
                      onChanged: (v) => setState(() => _tuningProfile = v),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _spec1Ctrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Impedansi Ohm (kosongkan jika tidak tahu)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _spec2Ctrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Sensitivitas dB/mW (kosongkan jika tidak tahu)',
                  ),
                ),
              ],
              if (widget.category == GearCategory.dacAmp) ...[
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Port Output'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<SourceTermination>(
                      key: const Key('rig_custom_termination'),
                      value: _termination,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final t in SourceTermination.values)
                          DropdownMenuItem(value: t, child: Text(t.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _termination = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _spec1Ctrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Output Impedance Ohm (opsional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _spec2Ctrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Max Output Voltage Vrms (opsional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _spec3Ctrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Max Power mW @ 32 Ohm (opsional)',
                  ),
                ),
              ],
              if (widget.category == GearCategory.cable) ...[
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Konektor ke IEM / Headphone',
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<TransducerConnector>(
                      key: const Key('rig_custom_connector'),
                      value: _connector,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final c in TransducerConnector.values)
                          DropdownMenuItem(value: c, child: Text(c.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _connector = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Plug ke DAC'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<SourceTermination>(
                      key: const Key('rig_custom_termination'),
                      value: _termination,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final t in SourceTermination.values)
                          DropdownMenuItem(value: t, child: Text(t.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _termination = v);
                      },
                    ),
                  ),
                ),
              ],
              if (widget.category == GearCategory.eartipFilter) ...[
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Bentuk Bore'),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<EartipBoreProfile>(
                      value: _boreProfile,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final b in EartipBoreProfile.values)
                          DropdownMenuItem(value: b, child: Text(b.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _boreProfile = v);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Kecenderungan Akustik',
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<AcousticTendency>(
                      value: _acousticTendency,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final a in AcousticTendency.values)
                          DropdownMenuItem(value: a, child: Text(a.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _acousticTendency = v);
                      },
                    ),
                  ),
                ),
              ],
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
          key: const Key('rig_custom_save_btn'),
          onPressed: _submit,
          child: const Text('Simpan & Pilih'),
        ),
      ],
    );
  }
}

class _SaveRigDialog extends StatefulWidget {
  const _SaveRigDialog({required this.initialName});

  final String initialName;

  @override
  State<_SaveRigDialog> createState() => _SaveRigDialogState();
}

class _SaveRigDialogState extends State<_SaveRigDialog> {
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
      title: const Text('Simpan Setup Rig'),
      content: TextField(
        key: const Key('rig_save_name_field'),
        controller: _nameCtrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Nama Setup (mis. Setup Kerja)',
        ),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          key: const Key('rig_save_confirm_btn'),
          onPressed: () => Navigator.pop(context, _nameCtrl.text.trim()),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

sealed class _LockerAction {}

class _LockerAddCustom extends _LockerAction {
  _LockerAddCustom(this.category);
  final GearCategory category;
}

class _LockerEditCustom extends _LockerAction {
  _LockerEditCustom(this.item);
  final GearItem item;
}

class _LockerDeleteCustom extends _LockerAction {
  _LockerDeleteCustom(this.item);
  final GearItem item;
}

class _LockerExportPack extends _LockerAction {}

class _LockerImportPack extends _LockerAction {}

enum _PeqMatchChoice { openExisting, createNewDraft }

class _GearLockerDialog extends StatelessWidget {
  const _GearLockerDialog({required this.customItems, required this.savedRigs});

  final List<GearItem> customItems;
  final List<RigSetup> savedRigs;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        'Gear Locker (${customItems.length} item, ${savedRigs.length} rig)',
      ),
      content: SizedBox(
        width: 520,
        height: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.pop(
                    context,
                    _LockerAddCustom(GearCategory.transducer),
                  ),
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('+ IEM / Headphone'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(
                    context,
                    _LockerAddCustom(GearCategory.dacAmp),
                  ),
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('+ DAC / Amp'),
                ),
                OutlinedButton.icon(
                  key: const Key('rig_locker_export_btn'),
                  onPressed: () => Navigator.pop(context, _LockerExportPack()),
                  icon: const Icon(Icons.save_alt, size: 17),
                  label: const Text('Ekspor Pack .json'),
                ),
                OutlinedButton.icon(
                  key: const Key('rig_locker_import_btn'),
                  onPressed: () => Navigator.pop(context, _LockerImportPack()),
                  icon: const Icon(Icons.file_open_outlined, size: 17),
                  label: const Text('Impor Pack .json'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            Expanded(
              child: customItems.isEmpty
                  ? const Center(
                      child: Text(
                        'Belum ada gear custom di loker Anda.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.separated(
                      itemCount: customItems.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = customItems[index];
                        return ListTile(
                          dense: true,
                          title: Text(item.displayName),
                          subtitle: Text(
                            '${item.category.label}'
                            '${item.archetype != null ? ' • ${item.archetype!.label}' : ''}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edit',
                                icon: const Icon(Icons.edit_outlined, size: 17),
                                onPressed: () => Navigator.pop(
                                  context,
                                  _LockerEditCustom(item),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Hapus',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 17,
                                ),
                                onPressed: () => Navigator.pop(
                                  context,
                                  _LockerDeleteCustom(item),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}
