import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/constants/audio_file_extensions.dart';
import '../../core/models/abx_models.dart';
import '../../core/models/audio_file_info.dart';
import '../../core/services/abx_audio_player.dart';
import '../../core/services/abx_prep_service.dart';
import '../../core/services/abx_session_controller.dart';
import '../../core/services/abx_statistics.dart';
import '../../core/theme/studio_theme.dart';
import '../../core/theme/studio_widgets.dart';
import '../../core/utils/audio_formatters.dart';
import 'abx_providers.dart';

class AbxScreen extends ConsumerStatefulWidget {
  const AbxScreen({super.key, this.isActiveTab = true});

  final bool isActiveTab;

  @override
  ConsumerState<AbxScreen> createState() => _AbxScreenState();
}

class _AbxScreenState extends ConsumerState<AbxScreen> {
  late final AbxAudioPlayer _player;
  late final AbxPrepService _prepService;
  late final AbxSessionController _controller;

  StreamSubscription<AbxPlaybackState>? _playerSub;
  StreamSubscription<AbxPublicSessionState>? _sessionSub;

  AbxPlaybackState _playbackState = const AbxPlaybackState.idle();
  AbxPublicSessionState _sessionState = const AbxPublicSessionState.initial();

  AbxSetupMode _mode = AbxSetupMode.twoFiles;
  String? _sourceAPath;
  String? _sourceBPath;
  AbxQuickComparePreset _quickPreset = AbxQuickComparePreset.defaultPreset;
  int _trialCount = AbxConfig.defaultTrialCount;
  bool _loudnessMatch = true;
  bool _useLoopSegment = false;
  final _startSecCtrl = TextEditingController(text: '0');
  final _endSecCtrl = TextEditingController(text: '10');

  AbxPreparedPair? _preparedPair;
  List<String> _prepWarnings = const [];
  String _prepStage = '';
  double _prepProgress = 0.0;
  int _prepGeneration = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _player = ref.read(abxAudioPlayerProvider);
    _prepService = ref.read(abxPrepServiceProvider);
    _controller = ref.read(abxSessionControllerProvider);
    _playbackState = _player.currentState;
    _sessionState = _controller.state;

    _playerSub = _player.stateStream.listen((state) {
      if (mounted) {
        setState(() => _playbackState = state);
      }
    });
    _sessionSub = _controller.stateStream.listen((state) {
      if (mounted) {
        setState(() => _sessionState = state);
      }
    });

    unawaited(_prepService.cleanupStaleTempDirs());
  }

  @override
  void didUpdateWidget(covariant AbxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActiveTab &&
        !widget.isActiveTab &&
        _playbackState.isPlaying) {
      unawaited(_player.pause());
    }
  }

  @override
  void dispose() {
    _prepGeneration++;
    _playerSub?.cancel();
    _sessionSub?.cancel();
    _startSecCtrl.dispose();
    _endSecCtrl.dispose();
    final pair = _preparedPair;
    _preparedPair = null;
    if (pair != null) {
      unawaited(_prepService.cleanup(pair.tempDirPath));
    }
    super.dispose();
  }

  Future<void> _cleanupPreparedPair() async {
    final pair = _preparedPair;
    _preparedPair = null;
    _prepWarnings = const [];
    if (pair != null) {
      await _prepService.cleanup(pair.tempDirPath);
    }
  }

  Future<void> _pickFile({required bool isFileA}) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: audioFileExtensions,
      allowMultiple: false,
    );
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;
    setState(() {
      _error = null;
      if (isFileA) {
        _sourceAPath = path;
      } else {
        _sourceBPath = path;
      }
    });
  }

  AbxLoopSegment? _parseLoopSegmentOrSetError() {
    if (!_useLoopSegment) return null;
    final startSec = double.tryParse(
      _startSecCtrl.text.trim().replaceAll(',', '.'),
    );
    final endSec = double.tryParse(
      _endSecCtrl.text.trim().replaceAll(',', '.'),
    );
    if (startSec == null ||
        endSec == null ||
        !startSec.isFinite ||
        !endSec.isFinite) {
      setState(() {
        _error = 'Masukkan waktu mulai dan akhir segmen dalam detik.';
      });
      return null;
    }
    final segment = AbxLoopSegment(
      startMs: (startSec * 1000).round(),
      endMs: (endSec * 1000).round(),
    );
    if (!segment.isValid) {
      setState(() {
        _error =
            'Segmen loop harus memiliki waktu mulai >= 0 dan durasi minimal 2 detik.';
      });
      return null;
    }
    return segment;
  }

  bool get _canStart {
    if (_sourceAPath == null) return false;
    if (_mode == AbxSetupMode.twoFiles && _sourceBPath == null) return false;
    return true;
  }

  Future<void> _startSession() async {
    if (!_canStart || _sessionState.status == AbxSessionStatus.preparing) {
      return;
    }
    setState(() => _error = null);
    final segment = _parseLoopSegmentOrSetError();
    if (_useLoopSegment && segment == null) return;

    final generation = ++_prepGeneration;
    await _player.unload();
    await _cleanupPreparedPair();
    if (!mounted || generation != _prepGeneration) return;

    setState(() {
      _prepStage = 'Mempersiapkan sesi ABX…';
      _prepProgress = 0.0;
    });
    _controller.markPreparing();

    final config = AbxConfig(
      mode: _mode,
      sourceAPath: _sourceAPath!,
      sourceBPath: _mode == AbxSetupMode.twoFiles ? _sourceBPath : null,
      quickComparePreset: _mode == AbxSetupMode.quickCompare
          ? _quickPreset
          : null,
      trialCount: _trialCount,
      loudnessMatch: _loudnessMatch,
      loopSegment: segment,
    );

    try {
      final prepared = await _prepService.prepare(
        config,
        onProgress: (stage, progress) {
          if (mounted && generation == _prepGeneration) {
            setState(() {
              _prepStage = stage;
              _prepProgress = progress;
            });
          }
        },
      );

      if (!mounted || generation != _prepGeneration) {
        await _prepService.cleanup(prepared.tempDirPath);
        return;
      }

      _preparedPair = prepared;
      _prepWarnings = prepared.warnings;

      final firstXSource = _controller.startSession(
        preparedPair: prepared,
        trialCount: _trialCount,
      );
      await _player.loadPair(
        wavAPath: prepared.wavAPath,
        wavBPath: prepared.wavBPath,
        sampleRateHz: prepared.sampleRateHz,
        initialXSource: firstXSource,
        loop: true,
      );
    } catch (e) {
      await _player.unload();
      await _cleanupPreparedPair();
      if (mounted && generation == _prepGeneration) {
        _controller.resetToSetup();
        setState(() => _error = 'Gagal menyiapkan tes ABX: $e');
      }
    }
  }

  void _cancelPreparation() {
    _prepGeneration++;
    _controller.resetToSetup();
  }

  Future<void> _togglePlayPause() async {
    if (_playbackState.isPlaying) {
      await _player.pause();
      return;
    }
    await _player.play();
    if (_player.currentState.activeSlot == AbxSlot.x) {
      _controller.recordSlotPlayed(AbxSlot.x);
    }
  }

  Future<void> _switchSlot(AbxSlot slot) async {
    await _player.switchSlot(slot);
    if (slot == AbxSlot.x && _player.currentState.isPlaying) {
      _controller.recordSlotPlayed(AbxSlot.x);
    }
  }

  Future<void> _submitGuess(AbxSource guess) async {
    if (!_sessionState.canSubmitGuess) return;
    final nextX = _controller.submitGuess(guess);
    if (nextX != null) {
      await _player.setHiddenXSource(nextX);
    } else {
      await _player.pause();
    }
  }

  Future<void> _confirmAbort() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hentikan Tes ABX?'),
        content: const Text(
          'Progres ronde saat ini akan dibatalkan dan skor parsial tidak '
          'ditampilkan agar validitas uji tetap terjaga.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Lanjutkan Tes'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hentikan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _player.unload();
    await _cleanupPreparedPair();
    if (mounted) {
      _controller.abort();
    }
  }

  Future<void> _startNewTest() async {
    await _player.unload();
    await _cleanupPreparedPair();
    if (mounted) {
      setState(() => _error = null);
      _controller.resetToSetup();
    }
  }

  Future<void> _copyReport(AbxResult result) async {
    await Clipboard.setData(ClipboardData(text: formatAbxReport(result)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Laporan ABX disalin ke clipboard.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                'Blind ABX Test',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              _buildHeaderPill(),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: switch (_sessionState.status) {
              AbxSessionStatus.setup ||
              AbxSessionStatus.preparing ||
              AbxSessionStatus.aborted => _buildSetupView(),
              AbxSessionStatus.active => _buildActiveView(),
              AbxSessionStatus.finished => _buildResultsView(),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderPill() {
    return switch (_sessionState.status) {
      AbxSessionStatus.setup => const StudioStatusPill(
        label: 'Siap',
        foreground: StudioColors.textSecondary,
        background: StudioColors.neutralPillBg,
        icon: Icons.headphones,
      ),
      AbxSessionStatus.preparing => const StudioStatusPill(
        label: 'Menyiapkan…',
        foreground: StudioColors.sky,
        background: StudioColors.skyBg,
        icon: Icons.hourglass_top,
      ),
      AbxSessionStatus.active => StudioStatusPill(
        label:
            'Ronde ${_sessionState.currentRound} / ${_sessionState.totalRounds}',
        foreground: StudioColors.accent,
        background: StudioColors.accentTint,
        icon: Icons.hearing,
      ),
      AbxSessionStatus.finished => const StudioStatusPill(
        label: 'Selesai',
        foreground: StudioColors.emerald,
        background: StudioColors.emeraldBg,
        icon: Icons.check_circle_outline,
      ),
      AbxSessionStatus.aborted => const StudioStatusPill(
        label: 'Dihentikan',
        foreground: StudioColors.amber,
        background: StudioColors.amberBg,
        icon: Icons.stop_circle_outlined,
      ),
    };
  }

  Widget _buildSetupView() {
    final isPreparing = _sessionState.status == AbxSessionStatus.preparing;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (_error != null) ...[
          StudioErrorBanner(message: _error!),
          const SizedBox(height: 12),
        ],
        if (_sessionState.status == AbxSessionStatus.aborted) ...[
          const StudioWarningBanner(
            message:
                'Sesi dihentikan. Skor parsial dibuang agar validitas statistik tetap terjaga.',
          ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StudioSectionHeader(title: 'Mode Uji', icon: Icons.tune),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Bandingkan 2 File'),
                      selected: _mode == AbxSetupMode.twoFiles,
                      onSelected: isPreparing
                          ? null
                          : (_) => setState(() {
                              _mode = AbxSetupMode.twoFiles;
                              _error = null;
                            }),
                    ),
                    ChoiceChip(
                      label: const Text('Uji Cepat dari 1 File'),
                      selected: _mode == AbxSetupMode.quickCompare,
                      onSelected: isPreparing
                          ? null
                          : (_) => setState(() {
                              _mode = AbxSetupMode.quickCompare;
                              _error = null;
                            }),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StudioSectionHeader(
                  title: _mode == AbxSetupMode.twoFiles
                      ? 'Pilih Dua File Audio'
                      : 'Sumber Lossless & Target Pembanding',
                  icon: Icons.library_music_outlined,
                ),
                const SizedBox(height: 12),
                if (_mode == AbxSetupMode.twoFiles) ...[
                  _buildFilePickerRow(
                    label: 'File A',
                    buttonLabel: 'Pilih File A',
                    selectedPath: _sourceAPath,
                    onPick: isPreparing ? null : () => _pickFile(isFileA: true),
                  ),
                  const SizedBox(height: 10),
                  _buildFilePickerRow(
                    label: 'File B',
                    buttonLabel: 'Pilih File B',
                    selectedPath: _sourceBPath,
                    onPick: isPreparing
                        ? null
                        : () => _pickFile(isFileA: false),
                  ),
                ] else ...[
                  _buildFilePickerRow(
                    label: 'Sumber A',
                    buttonLabel: 'Pilih File Sumber',
                    selectedPath: _sourceAPath,
                    onPick: isPreparing ? null : () => _pickFile(isFileA: true),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Target Pembanding Lossy (B)',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in AbxQuickComparePreset.defaults)
                        ChoiceChip(
                          label: Text(preset.label),
                          selected: _quickPreset == preset,
                          onSelected: isPreparing
                              ? null
                              : (_) => setState(() => _quickPreset = preset),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StudioSectionHeader(
                  title: 'Pengaturan Sesi',
                  icon: Icons.settings_outlined,
                ),
                const SizedBox(height: 12),
                Text(
                  'Jumlah Ronde',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final count in AbxConfig.supportedTrialCounts)
                      ChoiceChip(
                        label: Text('$count Ronde'),
                        selected: _trialCount == count,
                        onSelected: isPreparing
                            ? null
                            : (_) => setState(() => _trialCount = count),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Samakan Volume (Loudness Matching)'),
                  subtitle: Text(
                    'Menyamakan kekerasan EBU R128 dengan pengurangan gain linier '
                    '(tanpa kompresi dinamis) agar perbedaan volume tidak memengaruhi uji.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  value: _loudnessMatch,
                  onChanged: isPreparing
                      ? null
                      : (v) => setState(() => _loudnessMatch = v),
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Segmen Loop (Opsional)'),
                  subtitle: Text(
                    'Ulangi bagian lagu tertentu secara terus-menerus selama tes.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  value: _useLoopSegment,
                  onChanged: isPreparing
                      ? null
                      : (v) => setState(() => _useLoopSegment = v),
                ),
                if (_useLoopSegment) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: 140,
                        child: TextField(
                          controller: _startSecCtrl,
                          enabled: !isPreparing,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Mulai (detik)',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 140,
                        child: TextField(
                          controller: _endSecCtrl,
                          enabled: !isPreparing,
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
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (isPreparing)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _prepStage,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        '${(_prepProgress * 100).round()}%',
                        style: tabularTextStyle(
                          Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: _prepProgress),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _cancelPreparation,
                    child: const Text('Batal'),
                  ),
                ],
              ),
            ),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _canStart ? _startSession : null,
              icon: const Icon(Icons.play_arrow, size: 18),
              label: const Text('Mulai Tes ABX'),
            ),
          ),
      ],
    );
  }

  Widget _buildFilePickerRow({
    required String label,
    required String buttonLabel,
    required String? selectedPath,
    required VoidCallback? onPick,
  }) {
    final fileName = selectedPath != null
        ? p.basename(selectedPath)
        : 'Belum dipilih';
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: onPick,
          icon: const Icon(Icons.folder_open, size: 18),
          label: Text(buttonLabel),
        ),
        Text(
          '$label: $fileName',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: selectedPath != null
                ? StudioColors.textPrimary
                : StudioColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveView() {
    final round = _sessionState.currentRound;
    final total = _sessionState.totalRounds;
    final durationMs = _playbackState.duration.inMilliseconds;
    final positionMs = _playbackState.position.inMilliseconds.clamp(
      0,
      durationMs > 0 ? durationMs : 0,
    );

    final bindings = widget.isActiveTab
        ? <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.space): () =>
                unawaited(_togglePlayPause()),
            const SingleActivator(LogicalKeyboardKey.keyA): () =>
                unawaited(_switchSlot(AbxSlot.a)),
            const SingleActivator(LogicalKeyboardKey.digit1): () =>
                unawaited(_switchSlot(AbxSlot.a)),
            const SingleActivator(LogicalKeyboardKey.keyB): () =>
                unawaited(_switchSlot(AbxSlot.b)),
            const SingleActivator(LogicalKeyboardKey.digit2): () =>
                unawaited(_switchSlot(AbxSlot.b)),
            const SingleActivator(LogicalKeyboardKey.keyX): () =>
                unawaited(_switchSlot(AbxSlot.x)),
            const SingleActivator(LogicalKeyboardKey.digit3): () =>
                unawaited(_switchSlot(AbxSlot.x)),
          }
        : const <ShortcutActivator, VoidCallback>{};

    return CallbackShortcuts(
      bindings: bindings,
      child: Focus(
        autofocus: widget.isActiveTab,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Ronde $round / $total',
                            style: tabularTextStyle(
                              Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                        Text(
                          '${((round - 1) / (total > 0 ? total : 1) * 100).round()}% selesai',
                          style: tabularTextStyle(
                            Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: total > 0 ? (round - 1) / total : 0,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Bandingkan A, B, dan X pada bagian audio yang sama, '
                      'lalu tentukan apakah X terdengar seperti A atau B.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const StudioSectionHeader(
                      title: 'Pemutaran & Pindah Sumber',
                      icon: Icons.graphic_eq,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _buildSlotButton(AbxSlot.a, 'Dengar A'),
                        _buildSlotButton(AbxSlot.b, 'Dengar B'),
                        _buildSlotButton(AbxSlot.x, 'Dengar X'),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _playbackState.isLoaded
                              ? _togglePlayPause
                              : null,
                          icon: Icon(
                            _playbackState.isPlaying
                                ? Icons.pause
                                : Icons.play_arrow,
                            size: 18,
                          ),
                          label: Text(
                            _playbackState.isPlaying ? 'Jeda' : 'Putar',
                          ),
                        ),
                        Text(
                          '${formatDuration(positionMs)} / ${formatDuration(durationMs)}',
                          style: tabularTextStyle(
                            Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Slider(
                      value: durationMs > 0 ? positionMs.toDouble() : 0.0,
                      min: 0.0,
                      max: durationMs > 0 ? durationMs.toDouble() : 1.0,
                      onChanged: durationMs > 0
                          ? (value) => unawaited(
                              _player.seek(
                                Duration(milliseconds: value.round()),
                              ),
                            )
                          : null,
                    ),
                    Text(
                      'Pintasan: Spasi (Putar/Jeda) • A/1, B/2, X/3',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const StudioSectionHeader(
                      title: 'Jawaban Ronde Ini',
                      icon: Icons.help_outline,
                    ),
                    const SizedBox(height: 10),
                    if (!_sessionState.canSubmitGuess) ...[
                      Text(
                        'Putar X minimal sekali pada ronde ini sebelum memilih jawaban.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: StudioColors.amber,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        FilledButton(
                          onPressed: _sessionState.canSubmitGuess
                              ? () => _submitGuess(AbxSource.a)
                              : null,
                          child: const Text('X adalah A'),
                        ),
                        FilledButton(
                          onPressed: _sessionState.canSubmitGuess
                              ? () => _submitGuess(AbxSource.b)
                              : null,
                          child: const Text('X adalah B'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _confirmAbort,
                          icon: const Icon(Icons.stop, size: 18),
                          label: const Text('Hentikan Tes'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlotButton(AbxSlot slot, String label) {
    final selected = _playbackState.activeSlot == slot;
    return OutlinedButton(
      key: Key('abx_slot_${slot.name}'),
      onPressed: _playbackState.isLoaded ? () => _switchSlot(slot) : null,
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
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
      child: Text(label),
    );
  }

  Widget _buildResultsView() {
    final result = _sessionState.result;
    if (result == null) return const SizedBox.shrink();
    final revealed = result.revealedInfo;

    final (pillFg, pillBg) = switch (result.interpretation.level) {
      AbxSignificanceLevel.strong => (
        StudioColors.emerald,
        StudioColors.emeraldBg,
      ),
      AbxSignificanceLevel.moderate => (
        StudioColors.accent,
        StudioColors.accentTint,
      ),
      AbxSignificanceLevel.suggestive => (
        StudioColors.amber,
        StudioColors.amberBg,
      ),
      AbxSignificanceLevel.none => (
        StudioColors.textSecondary,
        StudioColors.neutralPillBg,
      ),
    };

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Hasil Sesi',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    StudioStatusPill(
                      label: result.interpretation.headline,
                      foreground: pillFg,
                      background: pillBg,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    StudioMetricTile(
                      label: 'Skor',
                      value: '${result.correctCount} / ${result.totalCount}',
                    ),
                    StudioMetricTile(
                      label: 'Akurasi',
                      value: '${result.accuracyPercent.toStringAsFixed(1)}%',
                    ),
                    StudioMetricTile(
                      label: 'p-value (H0: p = 0,5)',
                      value: AbxStatistics.formatPValue(result.pValue),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  result.interpretation.detail,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  result.interpretation.disclaimer,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_prepWarnings.isNotEmpty) ...[
          for (final warning in _prepWarnings) ...[
            StudioWarningBanner(message: warning),
            const SizedBox(height: 10),
          ],
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StudioSectionHeader(
                  title: 'Identitas File & Pengaturan',
                  icon: Icons.info_outline,
                ),
                const SizedBox(height: 12),
                _buildTrackInfoRow('Track A', revealed.trackA),
                const SizedBox(height: 6),
                _buildTrackInfoRow('Track B', revealed.trackB),
                const SizedBox(height: 10),
                const Divider(),
                const SizedBox(height: 10),
                Text(
                  'Sample Rate Buffer: ${revealed.targetSampleRateHz} Hz • '
                  'Durasi Uji: ${formatDuration(revealed.effectiveDurationMs)}',
                  style: tabularTextStyle(
                    Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (revealed.loopSegment != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Segmen Loop: ${formatDuration(revealed.loopSegment!.startMs)} '
                    '- ${formatDuration(revealed.loopSegment!.endMs)}',
                    style: tabularTextStyle(
                      Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  _formatLoudnessDisclosure(revealed.loudnessReport),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ExpansionTile(
            title: Text('Rincian Per Ronde (${result.totalCount} ronde)'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              for (final trial in result.trials)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Ronde ${trial.roundNumber}: '
                          'X = ${trial.actualX.label} • '
                          'Jawaban = ${trial.guess.label}',
                          style: tabularTextStyle(
                            Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                      StudioStatusPill(
                        label: trial.isCorrect ? 'Benar' : 'Salah',
                        foreground: trial.isCorrect
                            ? StudioColors.emerald
                            : StudioColors.coralRed,
                        background: trial.isCorrect
                            ? StudioColors.emeraldBg
                            : StudioColors.coralRedBg,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: () => _copyReport(result),
              icon: const Icon(Icons.copy_all, size: 18),
              label: const Text('Salin Laporan'),
            ),
            OutlinedButton.icon(
              onPressed: _startNewTest,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Uji Baru'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTrackInfoRow(String label, AudioFileInfo info) {
    final parts = <String>[
      p.basename(info.path),
      '${info.codec.toUpperCase()} (${info.isLosslessCodec ? 'Lossless' : 'Lossy'})',
      '${info.sampleRateHz} Hz',
      if (info.bitDepth != null) '${info.bitDepth}-bit',
      if (info.bitrateBps != null && info.bitrateBps! > 0)
        formatBitrate(info.bitrateBps),
    ];
    return Text(
      '$label: ${parts.join(' • ')}',
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: StudioColors.textPrimary),
    );
  }

  String _formatLoudnessDisclosure(AbxLoudnessReport report) {
    if (!report.applied) {
      return 'Loudness Matching: Nonaktif (${report.note ?? 'tidak diterapkan'})';
    }
    final delta = report.initialDeltaLu != null
        ? '${report.initialDeltaLu!.toStringAsFixed(2)} LU'
        : '-';
    return 'Loudness Matching: Aktif (selisih awal $delta, '
        'gain A ${report.gainADb.toStringAsFixed(2)} dB, '
        'gain B ${report.gainBDb.toStringAsFixed(2)} dB)';
  }
}
