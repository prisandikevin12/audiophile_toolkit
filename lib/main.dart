import 'package:flutter/material.dart';
import 'core/services/audio_engine_service.dart';
import 'core/services/output_file_service.dart';
import 'core/services/desktop_audio_engine_service.dart';
import 'features/converter/converter_screen.dart';
import 'features/inspector/inspector_screen.dart';

void main() {
  runApp(const AudiophileToolkitApp());
}

class AudiophileToolkitApp extends StatelessWidget {
  const AudiophileToolkitApp(
      {super.key, this.engine, this.outputFiles = const OutputFileService()});

  final AudioEngineService? engine;
  final OutputFileService outputFiles;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Audiophile Toolkit',
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF00BFA5),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: HomeShell(engine: engine, outputFiles: outputFiles),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell(
      {super.key, this.engine, this.outputFiles = const OutputFileService()});

  final AudioEngineService? engine;
  final OutputFileService outputFiles;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  late final _engine = widget.engine ?? DesktopAudioEngineService();

  @override
  Widget build(BuildContext context) {
    final screens = [
      InspectorScreen(engine: _engine),
      ConverterScreen(engine: _engine, outputFiles: widget.outputFiles),
    ];

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.graphic_eq),
                label: Text('Inspector'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.swap_horiz),
                label: Text('Converter'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: IndexedStack(index: _index, children: screens)),
        ],
      ),
    );
  }
}
