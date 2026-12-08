import 'package:flutter/material.dart';
import 'core/models/audio_file_info.dart';
import 'core/services/audio_engine_service.dart';
import 'core/services/output_file_service.dart';
import 'core/services/desktop_audio_engine_service.dart';
import 'core/theme/studio_theme.dart';
import 'features/converter/converter_screen.dart';
import 'features/inspector/inspector_screen.dart';

void main() {
  runApp(const AudiophileToolkitApp());
}

class AudiophileToolkitApp extends StatelessWidget {
  const AudiophileToolkitApp({
    super.key,
    this.engine,
    this.outputFiles = const OutputFileService(),
  });

  final AudioEngineService? engine;
  final OutputFileService outputFiles;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Audiophile Toolkit',
      debugShowCheckedModeBanner: false,
      theme: buildStudioTheme(),
      home: HomeShell(engine: engine, outputFiles: outputFiles),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.engine,
    this.outputFiles = const OutputFileService(),
  });

  final AudioEngineService? engine;
  final OutputFileService outputFiles;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  late final _engine = widget.engine ?? DesktopAudioEngineService();
  AudioFileInfo? _converterSource;
  int _converterSourceToken = 0;

  void _openInConverter(AudioFileInfo info) {
    setState(() {
      _converterSource = info;
      _converterSourceToken++;
      _index = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      InspectorScreen(
        engine: _engine,
        outputFiles: widget.outputFiles,
        onOpenInConverter: _openInConverter,
      ),
      ConverterScreen(
        engine: _engine,
        outputFiles: widget.outputFiles,
        externalSource: _converterSource,
        externalSourceToken: _converterSourceToken,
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
                message: 'Audiophile Toolkit v0.1',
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
