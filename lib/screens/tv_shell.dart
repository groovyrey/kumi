import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme/app_theme.dart';
import 'browse_screen.dart';
import 'home_screen.dart';
import 'my_list_screen.dart';
import 'schedule_screen.dart';
import 'settings_screen.dart';

/// Remote-first shell for Android TV: a focusable left rail instead of the
/// floating bottom bar, no blur or backdrop effects, and plain flat panels.
/// Destinations are built on first visit and kept alive afterwards.
class TvShell extends StatefulWidget {
  const TvShell({super.key});

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  static const _railWidth = 148.0;

  int _index = 0;
  final List<Widget?> _screens = List<Widget?>.filled(5, null);

  static final _items = <(IconData, String)>[
    (PhosphorIcons.house(), 'Home'),
    (PhosphorIcons.compass(), 'Browse'),
    (PhosphorIcons.bookmarks(), 'My List'),
    (PhosphorIcons.calendar(), 'Schedule'),
    (PhosphorIcons.gearSix(), 'Settings'),
  ];

  @override
  void initState() {
    super.initState();
    _screens[0] = const HomeScreen();
  }

  void _select(int index) {
    if (_screens[index] == null) {
      _screens[index] = switch (index) {
        0 => const HomeScreen(),
        1 => BrowseScreen(),
        2 => const MyListScreen(),
        3 => const ScheduleScreen(),
        _ => const SettingsScreen(),
      };
    }
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appBackground,
      body: SafeArea(
        child: Row(
          children: [
            SizedBox(
              width: _railWidth,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 10, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _items.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _RailItem(
                          icon: _items[i].$1,
                          label: _items[i].$2,
                          selected: i == _index,
                          autofocus: i == 0,
                          onTap: () => _select(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: [
                  for (final screen in _screens)
                    screen ?? const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = widget.selected || _focused;
    return FocusableActionDetector(
      autofocus: widget.autofocus,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: highlighted ? context.appSurfaceVariant : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _focused ? context.appOnSurface : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 22,
                color: highlighted
                    ? context.appOnSurface
                    : context.appOnSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.appTextTheme.titleMedium?.copyWith(
                    fontSize: 14,
                    color: highlighted
                        ? context.appOnSurface
                        : context.appOnSurfaceVariant,
                    fontWeight: highlighted ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
