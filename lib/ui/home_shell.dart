import 'package:flutter/material.dart';

/// Bottom navigation shell (PRD 10: Tasks, Sources, Settings).
/// The week view (FR-22) is planned for a later sprint.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const _PlaceholderPage(title: 'המשימות שלי', icon: Icons.checklist),
      const _PlaceholderPage(title: 'מקורות', icon: Icons.sync_alt),
      const _PlaceholderPage(title: 'הגדרות', icon: Icons.settings_outlined),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.checklist), label: 'משימות'),
          NavigationDestination(icon: Icon(Icons.sync_alt), label: 'מקורות'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'הגדרות'),
        ],
      ),
    );
  }
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            const Text('המסך בבנייה'),
          ],
        ),
      ),
    );
  }
}
