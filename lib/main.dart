import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/models/audio_file_info.dart';
import 'core/services/audio_engine_service.dart';
import 'core/services/output_file_service.dart';
import 'core/theme/studio_theme.dart';
import 'features/abx/abx_providers.dart';
import 'features/abx/abx_screen.dart';
import 'features/converter/converter_screen.dart';
import 'features/inspector/inspector_screen.dart';
import 'features/peq/peq_screen.dart';
import 'features/rig/rig_screen.dart';

void main() {
  runApp(const ProviderScope(child: AudiophileToolkitApp()));
}

class AudiophileToolkitApp extends StatelessWidget {
  const AudiophileToolkitApp({super.key, this.engine, this.outputFiles});

  final AudioEngineService? engine;
  final OutputFileService? outputFiles;

  @override
  Widget build(BuildContext context) {
    final overrides = <Override>[
      if (engine != null) audioEngineProvider.overrideWithValue(engine!),
      if (outputFiles != null)
        outputFileServiceProvider.overrideWithValue(outputFiles!),
    ];
    final hasScope =
        context.findAncestorWidgetOfExactType<ProviderScope>() != null ||
        context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
            null;

    final app = MaterialApp(
      title: 'Audiophile Toolkit',
      debugShowCheckedModeBanner: false,
      theme: buildStudioTheme(),
      home: const HomeShell(),
    );

    if (!hasScope || overrides.isNotEmpty) {
      return ProviderScope(overrides: overrides, child: app);
    }
    return app;
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;
  AudioFileInfo? _converterSource;
  int _converterSourceToken = 0;

  void _openInConverter(AudioFileInfo info) {
    setState(() {
      _converterSource = info;
      _converterSourceToken++;
      _index = 1;
    });
  }

  void _openPeqInConverter() {
    setState(() => _index = 1);
  }

  void _openPeqTab() {
    setState(() => _index = 3);
  }

  void _openAbxTab() {
    setState(() => _index = 2);
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(audioEngineProvider);
    final outputFiles = ref.watch(outputFileServiceProvider);

    final screens = [
      InspectorScreen(
        engine: engine,
        outputFiles: outputFiles,
        onOpenInConverter: _openInConverter,
      ),
      ConverterScreen(
        engine: engine,
        outputFiles: outputFiles,
        externalSource: _converterSource,
        externalSourceToken: _converterSourceToken,
      ),
      AbxScreen(isActiveTab: _index == 2),
      PeqScreen(
        isActiveTab: _index == 3,
        onBakeInConverter: _openPeqInConverter,
      ),
      RigScreen(
        isActiveTab: _index == 4,
        onOpenPeqTab: _openPeqTab,
        onOpenAbxTab: _openAbxTab,
      ),
    ];

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: NavigationRailLabelType.all,
            minWidth: 80,
            leading: Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 16),
              child: Tooltip(
                message: 'Audiophile Toolkit v0.4',
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: StudioColors.accentTint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: StudioColors.accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Icon(
                    Icons.equalizer,
                    color: StudioColors.accent,
                    size: 20,
                  ),
                ),
              ),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.graphic_eq),
                selectedIcon: Icon(Icons.graphic_eq),
                label: Text('Inspector'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.swap_horiz),
                selectedIcon: Icon(Icons.swap_horiz),
                label: Text('Converter'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.headphones),
                selectedIcon: Icon(Icons.headphones),
                label: Text('ABX Test'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.tune),
                selectedIcon: Icon(Icons.tune),
                label: Text('PEQ'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.settings_input_component),
                selectedIcon: Icon(Icons.settings_input_component),
                label: Text('Rig'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: IndexedStack(index: _index, children: screens),
          ),
        ],
      ),
    );
  }
}
