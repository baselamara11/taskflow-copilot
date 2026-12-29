import 'package:flutter/material.dart';

import 'main_screen.dart';
import 'settings_screen.dart';
import 'sources_screen.dart';
import 'week_screen.dart';

/// Bottom navigation shell (PRD 10: Tasks, Week, Sources, Settings).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const int _sourcesTab = 2;

  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      MainScreen(onOpenSources: () => setState(() => _index = _sourcesTab)),
      const WeekScreen(),
      const SourcesScreen(),
      const SettingsScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.checklist), label: 'משימות'),
          NavigationDestination(icon: Icon(Icons.date_range), label: 'שבוע'),
          NavigationDestination(icon: Icon(Icons.sync_alt), label: 'מקורות'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'הגדרות'),
        ],
      ),
    );
  }
}
