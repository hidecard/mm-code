import 'package:flutter/material.dart';

import '../app.dart';
import 'learn_screen.dart';
import 'playground_screen.dart';
import 'projects_screen.dart';
import 'settings_screen.dart';
import 'wrong_book_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const List<Widget> _screens = [
    LearnScreen(),
    PlaygroundScreen(),
    ProjectsScreen(),
    WrongBookScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final destinations = <({IconData icon, IconData selectedIcon, String label})>[
      (
        icon: Icons.school_outlined,
        selectedIcon: Icons.school,
        label: s.learn,
      ),
      (
        icon: Icons.code_outlined,
        selectedIcon: Icons.code,
        label: s.playground,
      ),
      (
        icon: Icons.folder_outlined,
        selectedIcon: Icons.folder,
        label: s.projects,
      ),
      (
        icon: Icons.menu_book_outlined,
        selectedIcon: Icons.menu_book,
        label: s.wrongBook,
      ),
      (
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
        label: s.settings,
      ),
    ];

    final body = IndexedStack(index: _index, children: _screens);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Scaffold(
            // Inner screens handle the keyboard inset themselves;
            // applying it here too squeezed the editor (typing bug).
            resizeToAvoidBottomInset: false,
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (i) =>
                      setState(() => _index = i),
                  extended: constraints.maxWidth >= 1200,
                  labelType: constraints.maxWidth >= 1200
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color:
                                Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.code,
                            color:
                                Theme.of(context).colorScheme.onPrimary,
                          ),
                        ),
                        if (constraints.maxWidth >= 1200) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Mm Code',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  destinations: [
                    for (final d in destinations)
                      NavigationRailDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selectedIcon),
                        label: Text(d.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          );
        }
        return Scaffold(
          resizeToAvoidBottomInset: false,
          body: body,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final d in destinations)
                NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
            ],
          ),
        );
      },
    );
  }
}
