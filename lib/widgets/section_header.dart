import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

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
          if (actionLabel != null)
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: Text(
                actionLabel!,
                style: context.appTextTheme.labelLarge?.copyWith(
                  color: context.appOnSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
