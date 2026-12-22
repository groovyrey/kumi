import 'package:flutter/material.dart';

import '../config.dart';
import '../theme/app_theme.dart';
import 'focus_ring.dart';

/// Section title with an optional quiet action on the right ("See all").
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(20, 24, 20, 8),
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  Widget _action(BuildContext context) {
    final label = Text(
      actionLabel!,
      style: context.appTextTheme.labelLarge?.copyWith(
        color: context.appOnSurfaceVariant,
      ),
    );
    // TV builds need a focus target; phones keep the original plain tap area.
    return kTvMode
        ? FocusRing(radius: 999, onTap: onAction, child: label)
        : GestureDetector(
            onTap: onAction,
            behavior: HitTestBehavior.opaque,
            child: label,
          );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: context.appTextTheme.headlineSmall?.copyWith(
                color: context.appOnSurface,
              ),
            ),
          ),
          if (actionLabel != null) _action(context),
        ],
      ),
    );
  }
}
