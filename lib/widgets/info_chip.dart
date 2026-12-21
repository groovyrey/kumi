import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme/app_theme.dart';

/// Small pill used under titles for genre, media type and rating. Filled with
/// the theme's chip color, fully rounded, no border.
class InfoChip extends StatelessWidget {
  const InfoChip({
    super.key,
    required this.label,
    this.icon,
    this.iconColor,
    this.textColor,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: context.appSurfaceVariant,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: iconColor ?? AppColors.star),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: context.appTextTheme.labelMedium?.copyWith(
              color: textColor ?? context.appOnSurface,
              fontWeight: FontWeight.w500,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Rating pill: a yellow star followed by the score.
class RatingChip extends StatelessWidget {
  const RatingChip({super.key, required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    return InfoChip(
      label: rating.toStringAsFixed(1),
      icon: PhosphorIcons.star(PhosphorIconsStyle.fill),
    );
  }
}
